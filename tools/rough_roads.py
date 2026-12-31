"""Draw the roads you've ridden by how rough they are, as a page for the browser.

Usage:
    python tools/rough_roads.py RIDES MAP.sqlite PAGE.html [--end RIDE.sqlite TIME]...

RIDES is the folder the PC receives rides in, and the map comes from make_map.py. Keep the page
out of the repo, because it shows where you ride. `--end` is for a ride that wasn't stopped: give
the time it really ended, such as 2027-01-05T18:15:02Z, and nothing after it is used.

How it measures:

1. Each GPS fix at riding speed goes to the street it's on: the nearest line within 15 m that
   runs the way you ride. Without the direction, a fix at a corner could go to the cross street.
2. Its shaking is the up-and-down acceleration in the second around it. Gravity says which way is
   up, so the angle of the phone doesn't matter.
3. The shaking is divided by the speed, since the same road shakes you about twice as much at
   twice the speed.
4. Streets are cut into stretches of about 50 m. A ride gives each stretch one number, and the
   stretch gets the average of its rides.

The numbers are in m/s² at 12 mph. To see if they hold up, `agreement` compares each ride with
the other rides on the same stretches.

Map data is © OpenStreetMap contributors, under the Open Database License.
"""

from __future__ import annotations

import argparse
import json
import math
import sqlite3
import struct
import sys
from contextlib import closing
from pathlib import Path

import numpy as np
import pandas as pd

from read_motion import read_motion

SQUARE = 500
PER_METER = 4

RIDING = 2.5  # m/s
SHOWN_AT = 12 / 2.23694  # 12 mph in m/s
FARTHEST = 15  # m from a fix to its street
WORST_ACCURACY = 20  # m
MOST_TURNED = 35  # degrees between the way you ride and the street
STRETCH = 50  # m
FEWEST_READINGS = 80  # in the second around a fix, of 100
FEWEST_FIXES = 2  # for a ride to count on a stretch

# Where each level begins, in m/s² at 12 mph. They're fixed, so a street doesn't change color
# because you rode another one.
LEVELS = {"Smooth": 0.0, "Fair": 2.0, "Rough": 3.5, "Very rough": 5.5}
WORST_SHOWN = 10
WORST_APART = 150  # m
MARGIN = 300  # m of streets around your rides


class StreetMap:
    """The map from make_map.py, read one square at a time. Its layout is described there."""

    def __init__(self, path: Path) -> None:
        with closing(sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)) as database:
            self.south, self.west, self.x_per_degree, self.y_per_degree = database.execute(
                "SELECT south, west, x_per_degree, y_per_degree FROM map"
            ).fetchone()
            self.squares = {row[0]: row[1:] for row in database.execute("SELECT id, lines, water, parks FROM square")}

    def meters(self, lat: pd.Series, lon: pd.Series) -> np.ndarray:
        return np.column_stack([(lon - self.west) * self.x_per_degree, (lat - self.south) * self.y_per_degree])

    def lines(self, column: int, row: int) -> list[tuple[int, np.ndarray]]:
        """Each line's width, 1 for a street and 0 for a path, and its points in meters."""
        data = self.squares.get(1000 * row + column, (b"",))[0]
        found, at = [], 0
        while at < len(data):
            width, count = struct.unpack_from("<BH", data, at)
            found.append((width, self.points(data, "<u2", count, at + 3, column, row)))
            at += 3 + 4 * count
        return found

    def outlines(self, kind: int, column: int, row: int) -> list[np.ndarray]:
        """The outlines of the water (1) or the parks (2)."""
        data = self.squares.get(1000 * row + column, (b"",) * 3)[kind]
        found, at = [], 0
        while at < len(data):
            (count,) = struct.unpack_from("<H", data, at)
            found.append(self.points(data, "<i2", count, at + 2, column, row))
            at += 2 + 4 * count
        return found

    @staticmethod
    def points(data: bytes, kind: str, count: int, at: int, column: int, row: int) -> np.ndarray:
        inside = np.frombuffer(data, kind, 2 * count, at).reshape(-1, 2) / PER_METER
        return inside + [column * SQUARE, row * SQUARE]


def distances_along(line: np.ndarray) -> np.ndarray:
    """How far along the line each of its points is."""
    return np.concatenate([[0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])


def read_ride(path: Path, end: pd.Timestamp | None = None) -> pd.DataFrame:
    """The fixes at riding speed, each with `rough`: its mean square shaking over its speed squared."""
    with closing(sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)) as database:
        fixes = pd.read_sql("SELECT t_ms, lat, lon, accuracy_m, speed_mps, course_deg FROM gps_point ORDER BY t_ms", database)
    fixes = fixes[(fixes["speed_mps"] > RIDING) & (fixes["accuracy_m"] <= WORST_ACCURACY) & fixes["course_deg"].notna()]
    if end is not None:
        fixes = fixes[fixes["t_ms"] <= end.timestamp() * 1000]
    motion = read_motion(path)
    acceleration, gravity = (motion[[f"{kind}_{axis}" for axis in "xyz"]].to_numpy() for kind in ("accel", "gravity"))
    up = (acceleration * gravity).sum(axis=1) / np.linalg.norm(gravity, axis=1)
    # With running totals, the sum over any second is one subtraction.
    total = np.concatenate([[0], np.cumsum(up**2)])
    first, last = (np.searchsorted(motion["t_ms"], fixes["t_ms"] + half) for half in (-500, 500))
    readings = last - first
    shaking = (total[last] - total[first]) / np.maximum(readings, 1)
    return fixes.assign(rough=shaking / fixes["speed_mps"] ** 2)[readings >= FEWEST_READINGS]


def snap(fixes: pd.DataFrame, streets: StreetMap) -> pd.DataFrame:
    """Adds the stretch each fix is on, and leaves out the fixes that are on no street."""
    points = streets.meters(fixes["lat"], fixes["lon"])
    ways = np.radians(fixes["course_deg"].to_numpy())
    squares = np.floor(points / SQUARE).astype(int)
    stretches = np.full((len(fixes), 4), -1)
    for column, row in np.unique(squares, axis=0).tolist():
        here = np.flatnonzero((squares == [column, row]).all(axis=1))
        # A fix near the edge can be on a street in the next square.
        pieces = [
            (x, y, index, start, length, *a, *b)
            for x in range(column - 1, column + 2) for y in range(row - 1, row + 2)
            for index, (_, line) in enumerate(streets.lines(x, y))
            for along in [distances_along(line)]
            for start, length, a, b in zip(along, [along[-1]] * len(along), line, line[1:])
            if (a != b).any()
        ]
        if not pieces:
            continue
        table = np.array(pieces)
        a, step = table[:, 5:7], table[:, 7:9] - table[:, 5:7]
        size = np.hypot(*step.T)
        from_a = points[here, None] - a
        part = np.clip((from_a * step).sum(axis=2) / size**2, 0, 1)
        away = np.hypot(*np.moveaxis(from_a - part[..., None] * step, 2, 0))
        # You ride a street both ways, so only the angle between the two lines counts.
        aligned = abs(np.sin(ways[here])[:, None] * step[:, 0] + np.cos(ways[here])[:, None] * step[:, 1]) / size
        away[aligned < math.cos(math.radians(MOST_TURNED))] = np.inf
        nearest = away.argmin(axis=1)
        chosen = np.arange(len(here)), nearest
        start, length = table[nearest, 3], table[nearest, 4]
        count = stretch_count(length)
        stretch = np.minimum((start + part[chosen] * size[nearest]) / length * count, count - 1)
        found = away[chosen] <= FARTHEST
        stretches[here[found]] = np.column_stack([table[nearest, :3], stretch])[found].astype(int)
    fixes = fixes.assign(**dict(zip(("column", "row", "line", "stretch"), stretches.T)))
    return fixes[fixes["line"] >= 0]


def stretch_count(length: np.ndarray) -> np.ndarray:
    return np.maximum(np.round(length / STRETCH), 1)


PLACE = ["column", "row", "line", "stretch"]


def measure(rides: dict[str, pd.DataFrame]) -> pd.DataFrame:
    """One row for each stretch and ride, with `shaking` in m/s² at 12 mph."""
    fixes = pd.concat(rides, names=["ride"]).reset_index("ride")
    rows = fixes.groupby([*PLACE, "ride"], as_index=False).agg(
        rough=("rough", "mean"), fixes=("rough", "size"), t_ms=("t_ms", "first"),
    )
    rows["shaking"] = np.sqrt(rows["rough"]) * SHOWN_AT
    return rows[rows["fixes"] >= FEWEST_FIXES].drop(columns=["rough", "fixes"])


def agreement(rows: pd.DataFrame) -> tuple[int, float, float]:
    """Compares each ride on a stretch with the average of the other rides there.

    Gives how many comparisons there were, how well the order matches (Spearman: 0 is chance, 1 is
    perfect), and how much of the roughest fifth by the other rides was in this ride's roughest
    fifth too. By chance that would be 20%.
    """
    shaking = rows.groupby(PLACE)["shaking"]
    count = shaking.transform("size")
    others = (shaking.transform("sum") - rows["shaking"]) / (count - 1)
    this, others = rows["shaking"][count > 1], others[count > 1]
    # Spearman's is the ordinary correlation, between ranks.
    match = this.rank().corr(others.rank())
    again = (this >= this.quantile(0.8))[others >= others.quantile(0.8)].mean()
    return len(this), match, again


def between(line: np.ndarray, start: float, end: float) -> np.ndarray:
    """The part of a line from `start` to `end`, in meters along it."""
    along = distances_along(line)
    ends = np.column_stack([np.interp([start, end], along, line[:, axis]) for axis in (0, 1)])
    return np.vstack([ends[:1], line[(along > start) & (along < end)], ends[1:]])


def svg_path(points: np.ndarray, closed: bool = False) -> str:
    """In a picture y grows downward, so north is minus."""
    return "M" + "L".join(f"{x:.1f} {-y:.1f}" for x, y in points) + ("Z" if closed else "")


def level(shaking: float) -> int:
    return sum(shaking >= start for start in LEVELS.values()) - 1


def day(t_ms: int) -> str:
    date = pd.Timestamp(t_ms, unit="ms", tz="UTC").to_pydatetime().astimezone()
    return f"{date:%b} {date.day}"


def picture(rows: pd.DataFrame, streets: StreetMap) -> dict:
    """Everything the page draws, in meters from the map's corner."""
    stretches = []
    for place, visits in rows.sort_values("t_ms").groupby(PLACE):
        column, row, index, stretch = place
        line = streets.lines(column, row)[index][1]
        length = distances_along(line)[-1]
        size = length / stretch_count(length)
        x, y = between(line, (stretch + 0.5) * size, length)[0]
        shaking = float(visits["shaking"].mean())
        stretches.append({
            "path": svg_path(between(line, stretch * size, (stretch + 1) * size)),
            "x": round(x, 1), "y": round(-y, 1),
            "shaking": round(shaking, 1), "level": level(shaking),
            "rides": [[day(t_ms), round(value, 1)] for t_ms, value in zip(visits["t_ms"], visits["shaking"])],
        })
    # The roughest come last, so they're drawn on top.
    stretches.sort(key=lambda stretch: stretch["shaking"])

    # One ride can be wrong about a stretch, so the list only has those with more.
    worst = []
    for number in reversed(range(len(stretches))):
        here = stretches[number]
        near = any(math.dist((here["x"], here["y"]), (stretches[other]["x"], stretches[other]["y"])) < WORST_APART for other in worst)
        if len(here["rides"]) > 1 and not near and len(worst) < WORST_SHOWN:
            worst.append(number)

    xs, ys = ([stretch[axis] for stretch in stretches] for axis in "xy")
    left, right, top, bottom = min(xs) - MARGIN, max(xs) + MARGIN, min(ys) - MARGIN, max(ys) + MARGIN
    ground = {"path": "", "street": "", "water": "", "park": ""}
    for column in range(int(left // SQUARE), int(right // SQUARE) + 1):
        for row in range(int(-bottom // SQUARE), int(-top // SQUARE) + 1):
            for width, line in streets.lines(column, row):
                ground["street" if width else "path"] += svg_path(line)
            for kind, name in ((1, "water"), (2, "park")):
                ground[name] += "".join(svg_path(outline, closed=True) for outline in streets.outlines(kind, column, row))
    return {
        "box": [round(left), round(top), round(right - left), round(bottom - top)],
        "ground": ground, "stretches": stretches, "worst": worst, "levels": list(LEVELS.items()),
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Draw the roads you've ridden by how rough they are.")
    parser.add_argument("rides", type=Path, help="the folder with the rides")
    parser.add_argument("map", type=Path, help="the map from make_map.py")
    parser.add_argument("page", type=Path, help="the page to write, outside the repo")
    parser.add_argument("--end", nargs=2, action="append", default=[], metavar=("RIDE", "TIME"), help="when a ride really ended")
    args = parser.parse_args(argv)
    ends = {name: pd.Timestamp(time) for name, time in args.end}
    if unknown := [name for name in ends if not (args.rides / name).exists()]:
        parser.error(f"no such ride: {', '.join(unknown)}")

    streets = StreetMap(args.map)
    rides = {path.name: read_ride(path, ends.get(path.name)) for path in sorted(args.rides.glob("*.sqlite"))}
    rides = {name: fixes for name, fixes in rides.items() if len(fixes)}
    rows = measure({name: snap(fixes, streets) for name, fixes in rides.items()}) if rides else pd.DataFrame()
    if rows.empty:
        print("no ride has riding on the map's streets, so no page was written")
        return 2
    template = Path(__file__).with_name("rough_roads_page.html").read_text(encoding="utf-8")
    page = template.replace("{/* the picture */}", json.dumps(picture(rows, streets), separators=(",", ":")))
    args.page.write_text(page, encoding="utf-8")

    shared = rows.groupby(PLACE)["ride"].size()
    print(f"{args.page}: {len(shared)} stretches from {rows['ride'].nunique()} rides, {(shared > 1).sum()} ridden more than once")
    if (shared > 1).any():
        count, match, again = agreement(rows)
        print(f"Each ride against the others on the same stretch, {count} times: {match:.2f}, where 0 is chance and 1 is perfect.")
        print(f"Of the roughest fifth by the other rides, {again:.0%} was in the ride's own roughest fifth. By chance it's 20%.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
