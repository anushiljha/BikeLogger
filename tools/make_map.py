"""Make the small map the app draws, from OpenStreetMap's file for a whole state.

Usage:
    python tools/make_map.py STATE.osm.pbf MAP.sqlite --area SOUTH WEST NORTH EAST

Get the state's file from https://download.geofabrik.de. Taking the whole state means the
site never learns which part of it you ride in. The area is in degrees. Keep the map out of
the repo, because it's centered on where you live. It needs `pip install osmium`.

The map holds streets, service roads and paths, with stop signs, traffic lights and
crossings, and the outlines of buildings. Sidewalks are left out, because they would draw
nearly every street three times, and so are parking aisles, driveways, drive-throughs and sheds.

It's one SQLite file. The area is cut into squares of 500 m, so the app can read only the
ones around you:

    map      one row: how to turn degrees into meters from the southwest corner
             x = (lon - west) * x_per_degree, y = (lat - south) * y_per_degree
    square   id = 1000 * floor(y / 500) + floor(x / 500)
             lines: for each line, its width (1 byte), how many points (2), the points
             signs: for each sign, its kind (1 byte), its heading (1), its point
             buildings: for each building, how many points (2 bytes), the points

A point is x and y inside its square, in quarter meters, 2 bytes each, low byte first. A
heading is in steps of 2 degrees clockwise from north, or 255 for none. For a stop sign it's
the way you ride when the sign is for you, and for a crossing the way the road runs.

A building isn't cut at the edge of a square, or the edge would show as a wall. It's whole in
every square it reaches, so its x and y can be outside the square, and below zero: they're
signed. The last point joins the first. A courtyard is filled in, since hardly any building has one.

Map data is © OpenStreetMap contributors, under the Open Database License.
"""

from __future__ import annotations

import argparse
import math
import os
import sqlite3
import struct
import sys
from collections import defaultdict
from contextlib import closing
from dataclasses import dataclass
from itertools import pairwise
from pathlib import Path

import osmium

SQUARE = 500
PER_METER = 4
METERS_PER_DEGREE = 111_320

NARROW, WIDE = 0, 1
STREETS = {
    "trunk", "trunk_link", "primary", "primary_link", "secondary", "secondary_link", "tertiary", "tertiary_link",
    "unclassified", "residential", "living_street",
}
PATHS = {"path", "footway", "cycleway", "pedestrian", "track", "bridleway"}

STOP, LIGHT, CROSSING = 0, 1, 2
SIGNS = {"stop": STOP, "traffic_signals": LIGHT, "crossing": CROSSING}
NO_HEADING = 255
# The map often has a light for each lane or corner, and a crossing for each half of a road.
LIGHTS_APART = 40
CROSSINGS_APART = 15

# In square meters. A smaller one is a shed.
SMALLEST_BUILDING = 30

Point = tuple[float, float]


@dataclass
class Sign:
    kind: int
    point: Point
    direction: str
    heading: int = NO_HEADING
    # Whether it's on a line that is drawn.
    is_on_line: bool = False


@dataclass
class Area:
    south: float
    west: float
    north: float
    east: float

    def __post_init__(self) -> None:
        self.y_per_degree = METERS_PER_DEGREE
        self.x_per_degree = METERS_PER_DEGREE * math.cos(math.radians((self.south + self.north) / 2))

    def point(self, location: osmium.osm.Location) -> Point:
        return (location.lon - self.west) * self.x_per_degree, (location.lat - self.south) * self.y_per_degree

    def holds(self, point: Point) -> bool:
        x, y = point
        return 0 <= x < (self.east - self.west) * self.x_per_degree and 0 <= y < (self.north - self.south) * self.y_per_degree


def line_width(road: str, service: str = "", footway: str = "") -> int | None:
    """WIDE, NARROW, or None for a way that isn't drawn."""
    if road in STREETS:
        return WIDE
    if road == "service" and service not in {"parking_aisle", "driveway", "drive-through"}:
        return NARROW
    if road in PATHS and footway not in {"sidewalk", "crossing"}:
        return NARROW
    return None


def read(source: Path, area: Area) -> tuple[list[tuple[int, list[Point]]], list[Sign], list[list[Point]]]:
    """The lines that are drawn, with their widths, the signs on them, and the buildings."""
    lines = []
    signs = {}
    buildings = []
    # An area is a closed way, or several ways that make one outline together.
    items = osmium.FileProcessor(str(source)).with_areas(osmium.filter.KeyFilter("building"))
    # In these files, every node comes before the ways.
    for item in items.with_filter(osmium.filter.KeyFilter("highway", "building")):
        tags = item.tags
        if item.is_area():
            if tags.get("building", "no") != "no":
                buildings += outlines(item, area)
            continue
        if "highway" not in tags or item.is_relation():
            continue
        if item.is_node():
            if tags["highway"] in SIGNS and area.holds(point := area.point(item.location)):
                signs[item.id] = Sign(SIGNS[tags["highway"]], point, tags.get("direction", ""))
            continue
        width = line_width(tags["highway"], tags.get("service", ""), tags.get("footway", ""))
        nodes = [node for node in item.nodes if node.location.valid()]
        points = [area.point(node.location) for node in nodes]
        if width is None or len(points) < 2 or not any(map(area.holds, points)):
            continue
        lines.append((width, points))
        for index, node in enumerate(nodes):
            sign = signs.get(node.ref)
            # A crossing is also on the path that crosses, but its stripes follow the road.
            if sign and not (sign.kind == CROSSING and tags["highway"] in PATHS):
                sign.is_on_line = True
                sign.heading = heading(sign, points[max(index - 1, 0)], points[min(index + 1, len(points) - 1)])
    return lines, [sign for sign in signs.values() if sign.is_on_line], buildings


def outlines(building: osmium.osm.Area, area: Area) -> list[list[Point]]:
    """Nearly always one. Some buildings are in the map as several that stand apart."""
    # The file repeats the first point at the end.
    rings = [[area.point(node.location) for node in ring][:-1] for ring in building.outer_rings()]
    return [ring for ring in rings if any(map(area.holds, ring)) and size(ring) >= SMALLEST_BUILDING]


def size(outline: list[Point]) -> float:
    """In square meters, by the shoelace formula."""
    return abs(sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in pairwise([*outline, outline[0]]))) / 2


def heading(sign: Sign, before: Point, after: Point) -> int:
    along = math.degrees(math.atan2(after[0] - before[0], after[1] - before[1]))
    if sign.kind == CROSSING or (sign.kind == STOP and sign.direction == "forward"):
        return round(along / 2) % 180
    if sign.kind == STOP and sign.direction == "backward":
        return round((along + 180) / 2) % 180
    return NO_HEADING


def apart(signs: list[Sign], meters: float) -> list[Sign]:
    """Leaves out every sign that is closer than `meters` to one before it."""
    kept = defaultdict(list)
    for sign in signs:
        x, y = (int(value // meters) for value in sign.point)
        near = [other for i in (x - 1, x, x + 1) for j in (y - 1, y, y + 1) for other in kept.get((i, j), ())]
        if all(math.dist(sign.point, other.point) >= meters for other in near):
            kept[x, y].append(sign)
    return [sign for group in kept.values() for sign in group]


def without_doubles(signs: list[Sign]) -> list[Sign]:
    """One light for each junction, and no crossings there, since the light already says it."""
    lights = apart([sign for sign in signs if sign.kind == LIGHT], LIGHTS_APART)
    crossings = [
        sign for sign in signs
        if sign.kind == CROSSING and all(math.dist(sign.point, light.point) >= LIGHTS_APART for light in lights)
    ]
    return [sign for sign in signs if sign.kind == STOP] + lights + apart(crossings, CROSSINGS_APART)


def square_of(point: Point) -> tuple[int, int]:
    return math.floor(point[0] / SQUARE), math.floor(point[1] / SQUARE)


def cut(line: list[Point]) -> list[tuple[tuple[int, int], list[Point]]]:
    """Cuts a line at the edges of the squares, so a long road is in every square it passes."""
    pieces = []
    for (x0, y0), (x1, y1) in pairwise(line):
        cuts = {0.0, 1.0}
        for start, end in ((x0, x1), (y0, y1)):
            low, high = sorted((start, end))
            for edge in range(math.floor(low / SQUARE) + 1, math.ceil(high / SQUARE)):
                cuts.add((edge * SQUARE - start) / (end - start))
        for first, last in pairwise(sorted(cuts)):
            a, middle, b = ((x0 + (x1 - x0) * part, y0 + (y1 - y0) * part) for part in (first, (first + last) / 2, last))
            square = square_of(middle)
            if pieces and pieces[-1][0] == square:
                pieces[-1][1].append(b)
            else:
                pieces.append((square, [a, b]))
    return pieces


def reached(outline: list[Point]) -> list[tuple[int, int]]:
    """Every square that a building is in, or at least very near to."""
    west, south = square_of((min(x for x, _ in outline), min(y for _, y in outline)))
    east, north = square_of((max(x for x, _ in outline), max(y for _, y in outline)))
    return [(column, row) for row in range(south, north + 1) for column in range(west, east + 1)]


def packed(point: Point, square: tuple[int, int], layout: str = "<HH") -> bytes:
    return struct.pack(layout, *(round((value - index * SQUARE) * PER_METER) for value, index in zip(point, square)))


def write(
    target: Path, area: Area, lines: list[tuple[int, list[Point]]], signs: list[Sign], buildings: list[list[Point]]
) -> None:
    """Writes the map beside `target` first, so the PC never sends half of one."""
    def is_kept(square: tuple[int, int]) -> bool:
        return area.holds(((square[0] + 0.5) * SQUARE, (square[1] + 0.5) * SQUARE))

    squares = defaultdict(lambda: [b"", b"", b""])
    for width, line in lines:
        for square, points in cut(line):
            if is_kept(square):
                squares[square][0] += struct.pack("<BH", width, len(points)) + b"".join(packed(p, square) for p in points)
    for sign in signs:
        square = square_of(sign.point)
        if square in squares:
            squares[square][1] += struct.pack("<BB", sign.kind, sign.heading) + packed(sign.point, square)
    for outline in buildings:
        for square in filter(is_kept, reached(outline)):
            squares[square][2] += struct.pack("<H", len(outline)) + b"".join(packed(p, square, "<hh") for p in outline)

    draft = target.with_name(target.name + ".draft")
    draft.unlink(missing_ok=True)
    with closing(sqlite3.connect(draft)) as database:
        database.execute("CREATE TABLE map (south REAL, west REAL, x_per_degree REAL, y_per_degree REAL)")
        database.execute(
            "CREATE TABLE square (id INTEGER PRIMARY KEY, lines BLOB NOT NULL, signs BLOB NOT NULL, buildings BLOB NOT NULL)"
        )
        database.execute("INSERT INTO map VALUES (?, ?, ?, ?)", [area.south, area.west, area.x_per_degree, area.y_per_degree])
        database.executemany(
            "INSERT INTO square VALUES (?, ?, ?, ?)",
            [(1000 * row + column, *squares[column, row]) for column, row in sorted(squares, key=lambda square: square[::-1])],
        )
        database.commit()
    os.replace(draft, target)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Make the small map the app draws.")
    parser.add_argument("source", type=Path, help="OpenStreetMap's file for the whole state")
    parser.add_argument("target", type=Path, help="the map to write, outside the repo")
    parser.add_argument("--area", type=float, nargs=4, required=True, metavar=("SOUTH", "WEST", "NORTH", "EAST"))
    args = parser.parse_args(argv)
    area = Area(*args.area)
    lines, signs, buildings = read(args.source, area)
    if not lines:
        print("there are no streets in that area, so no map was written; check the order: south, west, north, east")
        return 2
    signs = without_doubles(signs)
    write(args.target, area, lines, signs, buildings)
    stops, lights, crossings = (sum(sign.kind == kind for sign in signs) for kind in (STOP, LIGHT, CROSSING))
    print(f"{args.target}: {args.target.stat().st_size / 1e6:.2f} MB")
    print(f"{len(lines):,} streets and paths, {stops:,} stop signs, {lights:,} lights, {crossings:,} crossings")
    print(f"{len(buildings):,} buildings")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
