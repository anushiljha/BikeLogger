"""Tests for rough_roads.py, on made-up rides through a made-up town."""

from __future__ import annotations

import json
import math
import re
import sqlite3
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

import rough_roads
from make_map import METERS_PER_DEGREE, WIDE, Area, write
from rough_roads import PLACE, SHOWN_AT, StreetMap, agreement, measure, read_ride, snap

START = pd.Timestamp("2027-01-05T18:00:00Z")
SPEED = 5
# How much of a sine wave's height is left in its root mean square.
WAVE = math.sqrt(0.5)


@pytest.fixture
def town(tmp_path: Path) -> Path:
    """Two streets on the equator, where a degree is as long both ways. They cross at (400, 100)."""
    path = tmp_path / "map.sqlite"
    streets = [(WIDE, "Oak Street", [(100, 100), (900, 100)]), (WIDE, "", [(400, 0), (400, 400)])]
    write(path, Area(0, 0, 0.03, 0.03), streets, [], {"water": [[(0, 200), (100, 200), (100, 300)]]}, [])
    return path


def make_ride(
    path: Path, shaking: float, speed: float = SPEED, start: tuple[float, float] = (102.5, 104), course: int = 90,
    seconds: int = 60, up: tuple[float, float, float] = (0, 0, 1), sideways: float = 0, begin: pd.Timestamp = START,
) -> Path:
    """A straight ride that shakes evenly. `up` is the way the phone's sensor is turned."""
    first = int(begin.timestamp() * 1000)
    database = sqlite3.connect(path)
    database.execute("CREATE TABLE ride (id INTEGER PRIMARY KEY, motion_scale INTEGER)")
    database.execute("INSERT INTO ride VALUES (1, 1)")
    database.execute("CREATE TABLE gps_point (t_ms, lat, lon, accuracy_m, speed_mps, course_deg)")
    way = np.array([math.sin(math.radians(course)), math.cos(math.radians(course))])
    for second in range(seconds):
        x, y = (start + way * speed * second) / METERS_PER_DEGREE
        database.execute("INSERT INTO gps_point VALUES (?, ?, ?, 4, ?, ?)", [first + 1000 * second, y, x, speed, course])
    names = [f"{kind}_{axis}" for kind in ("accel", "gravity", "rotation") for axis in "xyz"]
    database.execute(f"CREATE TABLE motion_sample (ride_id, t_ms, {', '.join(names)})")
    aside = np.roll(up, 1)
    for reading in range(-100, 100 * seconds):
        wave = math.sin(2 * math.pi * reading / 10)
        acceleration = wave * (shaking * np.array(up) + sideways * aside)
        values = [*acceleration, *(9.8 * np.array(up)), 0, 0, 0]
        database.execute(f"INSERT INTO motion_sample VALUES (1, ?{', ?' * 9})", [first + 10 * reading, *map(float, values)])
    database.commit()
    database.close()
    return path


def rows_of(town: Path, *rides: Path) -> pd.DataFrame:
    return measure({ride.name: snap(read_ride(ride), StreetMap(town)) for ride in rides})


def test_a_ride_has_one_number_for_each_stretch(tmp_path: Path, town: Path) -> None:
    rows = rows_of(town, make_ride(tmp_path / "ride.sqlite", shaking=3))
    # 60 seconds at 5 m/s are 300 m, from the start of the street.
    assert rows["stretch"].tolist() == [0, 1, 2, 3, 4, 5]
    assert rows["shaking"].tolist() == pytest.approx([3 * WAVE / SPEED * SHOWN_AT] * 6, rel=0.02)


def test_twice_the_speed_with_twice_the_shaking_is_the_same_road(tmp_path: Path, town: Path) -> None:
    slow = rows_of(town, make_ride(tmp_path / "slow.sqlite", shaking=3))
    fast = rows_of(town, make_ride(tmp_path / "fast.sqlite", shaking=6, speed=2 * SPEED, seconds=30))
    assert fast["shaking"].tolist() == pytest.approx(slow["shaking"].tolist(), rel=0.02)


def test_only_up_and_down_counts_however_the_phone_is_turned(tmp_path: Path, town: Path) -> None:
    flat = rows_of(town, make_ride(tmp_path / "flat.sqlite", shaking=3))
    turned = rows_of(town, make_ride(tmp_path / "turned.sqlite", shaking=3, up=(0, 0.6, -0.8)))
    swaying = rows_of(town, make_ride(tmp_path / "swaying.sqlite", shaking=3, up=(1, 0, 0), sideways=20))
    assert turned["shaking"].tolist() == pytest.approx(flat["shaking"].tolist(), rel=0.02)
    assert swaying["shaking"].tolist() == pytest.approx(flat["shaking"].tolist(), rel=0.02)


def test_a_fix_at_a_corner_stays_on_the_street_you_ride(tmp_path: Path, town: Path) -> None:
    # 4 m beside the street, so near the corner the cross street is closer.
    fixes = snap(read_ride(make_ride(tmp_path / "ride.sqlite", shaking=3, start=(380, 104), seconds=9)), StreetMap(town))
    assert len(fixes) == 9
    assert fixes["line"].nunique() == 1


def test_both_ways_along_a_street_are_the_same_stretches(tmp_path: Path, town: Path) -> None:
    there = make_ride(tmp_path / "there.sqlite", shaking=3)
    back = make_ride(tmp_path / "back.sqlite", shaking=3, start=(397.5, 96), course=270)
    rows = rows_of(town, there, back)
    assert rows.groupby(PLACE).size().tolist() == [2] * 6


def test_a_street_in_the_next_square(tmp_path: Path, town: Path) -> None:
    # The map is cut every 500 m, and the street goes on in the next square.
    rows = rows_of(town, make_ride(tmp_path / "ride.sqlite", shaking=3, start=(450, 104), seconds=20))
    assert sorted(rows["column"].unique()) == [0, 1]


def test_far_from_any_street_or_too_slow_is_left_out(tmp_path: Path, town: Path) -> None:
    assert rows_of(town, make_ride(tmp_path / "field.sqlite", shaking=3, start=(500, 200))).empty
    assert read_ride(make_ride(tmp_path / "walk.sqlite", shaking=3, speed=1)).empty


def test_nothing_after_the_real_end(tmp_path: Path) -> None:
    ride = make_ride(tmp_path / "ride.sqlite", shaking=3)
    assert len(read_ride(ride, START + pd.Timedelta(seconds=19))) == 20


def test_agreement() -> None:
    def rows(second: list[float]) -> pd.DataFrame:
        first = [float(value) for value in range(1, 11)]
        return pd.DataFrame({
            **dict.fromkeys(["column", "row", "line"], 0), "stretch": [*range(10)] * 2,
            "ride": ["a"] * 10 + ["b"] * 10, "shaking": first + second,
        })

    same = agreement(rows([float(value) for value in range(1, 11)]))
    assert same == (20, pytest.approx(1), 1)
    turned_around = agreement(rows([float(value) for value in range(10, 0, -1)]))
    assert turned_around == (20, pytest.approx(-1), 0)


def run(tmp_path: Path, town: Path, *more: str) -> tuple[int, Path]:
    page = tmp_path / "page.html"
    return rough_roads.main([str(tmp_path / "rides"), str(town), str(page), *more]), page


def test_the_page(tmp_path: Path, town: Path, capsys: pytest.CaptureFixture[str]) -> None:
    rides = tmp_path / "rides"
    rides.mkdir()
    # 800 m of street, of which only the first 300 m were ridden twice.
    make_ride(rides / "a.sqlite", shaking=3, seconds=155)
    make_ride(rides / "b.sqlite", shaking=6, begin=START + pd.Timedelta(days=1))
    code, page = run(tmp_path, town)
    assert code == 0
    assert "2 rides, 6 ridden more than once" in capsys.readouterr().out

    text = page.read_text(encoding="utf-8")
    # The page must not tell a map site where you ride.
    assert set(re.findall(r"https?://[^\"' ]+", text)) == {"http://www.w3.org/2000/svg"}
    data = json.loads(re.search(r"const data = (\{.*\});", text)[1])
    twice = [stretch for stretch in data["stretches"] if len(stretch["rides"]) == 2]
    assert [day for day, _ in twice[0]["rides"]] == ["Jan 5", "Jan 6"]
    assert twice[0]["shaking"] == pytest.approx(4.5 * WAVE / SPEED * SHOWN_AT, abs=0.1)
    assert data["ground"]["water"].startswith("M") and data["ground"]["water"].endswith("Z")
    # The places listed are apart, and more than one ride has been there.
    places = [data["stretches"][index] for index in data["worst"]]
    assert len(places) == 2
    assert all(len(place["rides"]) == 2 for place in places)
    assert abs(places[0]["x"] - places[1]["x"]) >= rough_roads.WORST_APART


def test_no_page_without_riding(tmp_path: Path, town: Path) -> None:
    (tmp_path / "rides").mkdir()
    code, page = run(tmp_path, town)
    assert code == 2
    assert not page.exists()


def test_an_end_for_a_ride_that_is_not_there(tmp_path: Path, town: Path) -> None:
    (tmp_path / "rides").mkdir()
    with pytest.raises(SystemExit):
        run(tmp_path, town, "--end", "gone.sqlite", "2027-01-05T18:00:00Z")
