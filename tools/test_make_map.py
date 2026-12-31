"""Tests for make_map.py, on a made-up town.

Run from the repo root:
    python -m pytest tools
"""

from __future__ import annotations

import sqlite3
import struct
from collections import defaultdict
from contextlib import closing
from pathlib import Path

import pytest

import make_map
from make_map import ADDRESS, CROSSING, LIGHT, NARROW, NO_HEADING, PLACE, STOP, STREET, WIDE

# About 3.3 km each way, on the equator, where a degree is as long both ways.
AREA = ["0", "0", "0.03", "0.03"]


class Town:
    """Collects made-up places, in meters from the southwest corner, and makes a map of them."""

    def __init__(self, folder: Path) -> None:
        self.folder = folder
        self.nodes: list[str] = []
        self.ways: list[str] = []
        self.relations: list[str] = []

    @staticmethod
    def _tags(tags: dict[str, str]) -> str:
        return "".join(f'<tag k="{key}" v="{value}"/>' for key, value in tags.items())

    def node(self, x: float, y: float, **tags: str) -> int:
        number = len(self.nodes) + 1
        lat, lon = (value / make_map.METERS_PER_DEGREE for value in (y, x))
        self.nodes.append(f'<node id="{number}" version="1" lat="{lat:.7f}" lon="{lon:.7f}">{self._tags(tags)}</node>')
        return number

    def way(self, *nodes: int, **tags: str) -> None:
        refs = "".join(f'<nd ref="{node}"/>' for node in nodes)
        self.ways.append(f'<way id="{len(self.ways) + 1}" version="1">{refs}{self._tags(tags)}</way>')

    def outline(self, *corners: tuple[float, float], **tags: str) -> None:
        """A closed way, which ends where it starts."""
        nodes = [self.node(*corner) for corner in corners]
        self.way(*nodes, nodes[0], **tags)

    def relation(self, *roles: str, **tags: str) -> None:
        """Puts the last ways together, one for each role."""
        first = len(self.ways) - len(roles) + 1
        members = "".join(f'<member type="way" ref="{first + at}" role="{role}"/>' for at, role in enumerate(roles))
        self.relations.append(f'<relation id="{len(self.relations) + 1}" version="1">{members}{self._tags(tags)}</relation>')

    def make(self, area: list[str] = AREA) -> int:
        source = self.folder / "town.osm"
        source.write_text(f'<osm version="0.6">{"".join(self.nodes + self.ways + self.relations)}</osm>', encoding="utf-8")
        return make_map.main([str(source), str(self.target), "--area", *area])

    @property
    def target(self) -> Path:
        return self.folder / "map.sqlite"

    def read(self) -> tuple[dict, list]:
        """The lines in each square, and every sign, back in meters from the corner."""
        lines, signs = defaultdict(list), []
        with closing(sqlite3.connect(self.target)) as database:
            rows = database.execute("SELECT id, lines, signs FROM square").fetchall()
        for number, line_bytes, sign_bytes in rows:
            row, column = divmod(number, 1000)

            def place(x: int, y: int) -> tuple[float, float]:
                return column * 500 + x / 4, row * 500 + y / 4

            at = 0
            while at < len(line_bytes):
                width, count = struct.unpack_from("<BH", line_bytes, at)
                values = struct.unpack_from(f"<{2 * count}H", line_bytes, at + 3)
                lines[column, row].append((width, [place(*pair) for pair in zip(values[::2], values[1::2])]))
                at += 3 + 4 * count
            signs += [(kind, heading, place(x, y)) for kind, heading, x, y in struct.iter_unpack("<BBHH", sign_bytes)]
        return dict(lines), signs

    def names(self) -> dict[tuple[int, int], list[str | None]]:
        """The name of each line in each square, in the order of its lines."""
        with closing(sqlite3.connect(self.target)) as database:
            names = dict(database.execute("SELECT id, name FROM street_name"))
            rows = database.execute("SELECT id, names FROM square").fetchall()
        return {divmod(number, 1000)[::-1]: [names.get(id) for id, in struct.iter_unpack("<H", data)] for number, data in rows}

    def places(self) -> list[tuple[int, str, str, list[tuple[int, int]]]]:
        """What can be searched for, with its spots in meters."""
        with closing(sqlite3.connect(self.target)) as database:
            rows = database.execute("SELECT kind, name, detail, spots FROM place").fetchall()
        return [(kind, name, detail, list(struct.iter_unpack("<II", spots))) for kind, name, detail, spots in rows]

    def shapes(self, name: str) -> dict[tuple[int, int], list[list[tuple[float, float]]]]:
        """The outlines in each square that has any, in meters from the corner of the map."""
        found = defaultdict(list)
        with closing(sqlite3.connect(self.target)) as database:
            rows = database.execute(f"SELECT id, {name} FROM square").fetchall()
        for number, data in rows:
            row, column = divmod(number, 1000)
            at = 0
            while at < len(data):
                count, = struct.unpack_from("<H", data, at)
                values = struct.unpack_from(f"<{2 * count}h", data, at + 2)
                found[column, row].append([(column * 500 + x / 4, row * 500 + y / 4) for x, y in zip(values[::2], values[1::2])])
                at += 2 + 4 * count
        return dict(found)

    def buildings(self) -> dict[tuple[int, int], list[set]]:
        """Only the corners, since any of them can come first."""
        found = self.shapes("buildings")
        assert all(len(set(corners)) == len(corners) for square in found.values() for corners in square)
        return {square: [set(corners) for corners in outlines] for square, outlines in found.items()}


@pytest.fixture
def town(tmp_path: Path) -> Town:
    return Town(tmp_path)


@pytest.mark.parametrize(
    ("tags", "width"),
    [
        ({"highway": "residential"}, WIDE),
        ({"highway": "primary"}, WIDE),
        ({"highway": "cycleway"}, NARROW),
        ({"highway": "footway"}, NARROW),
        ({"highway": "service"}, NARROW),
        ({"highway": "service", "service": "alley"}, NARROW),
        ({"highway": "service", "service": "driveway"}, None),
        ({"highway": "service", "service": "parking_aisle"}, None),
        ({"highway": "footway", "footway": "sidewalk"}, None),
        ({"highway": "motorway"}, None),
        ({"building": "yes"}, None),
    ],
)
def test_what_is_drawn_and_how_wide(town: Town, tags: dict[str, str], width: int | None) -> None:
    town.way(town.node(100, 100), town.node(200, 100), highway="track")
    town.way(town.node(100, 300), town.node(200, 300), **tags)
    assert town.make() == 0
    found = [line_width for line_width, points in town.read()[0][0, 0] if points[0][1] > 200]
    assert found == ([] if width is None else [width])


def test_a_long_straight_road_is_in_every_square_it_passes(town: Town) -> None:
    town.way(town.node(100, 250), town.node(2100, 250), highway="secondary")
    town.make()
    lines, _ = town.read()
    assert sorted(lines) == [(0, 0), (1, 0), (2, 0), (3, 0), (4, 0)]
    assert lines[1, 0] == [(WIDE, [(500, 250), (1000, 250)])]
    assert lines[4, 0] == [(WIDE, [(2000, 250), (2100, 250)])]


def test_every_piece_of_a_street_has_its_name(town: Town) -> None:
    town.way(town.node(100, 300), town.node(200, 300), highway="service")
    town.way(town.node(100, 250), town.node(1100, 250), highway="secondary", name="Mill Avenue")
    town.way(town.node(100, 200), town.node(200, 200), highway="cycleway", name="École Trail")
    town.make()
    assert town.names() == {(0, 0): [None, "Mill Avenue", "École Trail"], (1, 0): ["Mill Avenue"], (2, 0): ["Mill Avenue"]}
    assert {square: len(lines) for square, lines in town.read()[0].items()} == {(0, 0): 3, (1, 0): 1, (2, 0): 1}


def test_a_name_is_stored_once(town: Town) -> None:
    for y in (100, 200):
        town.way(town.node(100, y), town.node(200, y), highway="residential", name="Oak Street")
    town.way(town.node(100, 300), town.node(200, 300), highway="service", service="driveway", name="Not Drawn")
    town.make()
    with closing(sqlite3.connect(town.target)) as database:
        assert database.execute("SELECT id, name FROM street_name").fetchall() == [(1, "Oak Street")]


def test_a_slanted_road_has_no_holes(town: Town) -> None:
    town.way(town.node(120, 80), town.node(1730, 1290), town.node(1200, 40), highway="tertiary")
    town.make()
    pieces = [points for lines in town.read()[0].values() for _, points in lines]
    ends = [point for points in pieces for point in (points[0], points[-1])]
    loose = [end for end in ends if ends.count(end) == 1]
    assert sorted(loose) == [(120, 80), (1200, 40)]


def test_the_table_turns_a_position_into_its_place(town: Town) -> None:
    town.way(town.node(612.5, 1234), town.node(700, 1234), highway="residential")
    town.make()
    with closing(sqlite3.connect(town.target)) as database:
        south, west, x_per_degree, y_per_degree = database.execute("SELECT * FROM map").fetchone()
    degrees = 1 / make_map.METERS_PER_DEGREE
    place = ((612.5 * degrees - west) * x_per_degree, (1234 * degrees - south) * y_per_degree)
    assert town.read()[0][1, 2][0][1][0] == pytest.approx(place, abs=0.25)


@pytest.mark.parametrize(("direction", "heading"), [("forward", 45), ("backward", 135), ("both", NO_HEADING), ("", NO_HEADING)])
def test_a_stop_sign_knows_who_it_is_for(town: Town, direction: str, heading: int) -> None:
    """The road is drawn from west to east, so forward is east: 90 degrees, stored as 45."""
    sign = town.node(200, 100, highway="stop", direction=direction)
    town.way(town.node(100, 100), sign, town.node(300, 100), highway="residential")
    town.make()
    assert town.read()[1] == [(STOP, heading, (200, 100))]


def test_a_crossing_follows_the_road_and_not_the_path(town: Town) -> None:
    middle = town.node(200, 200, highway="crossing")
    town.way(town.node(200, 100), middle, town.node(200, 300), highway="footway")
    town.way(town.node(100, 200), middle, town.node(300, 200), highway="residential")
    town.make()
    assert town.read()[1] == [(CROSSING, 45, (200, 200))]


def test_signs_that_are_on_no_line_are_left_out(town: Town) -> None:
    town.way(town.node(100, 100), town.node(300, 100), highway="residential")
    town.way(town.node(100, 200), town.node(200, 200, highway="stop"), highway="service", service="driveway")
    town.way(town.node(100, 300), town.node(200, 300, highway="crossing"), highway="footway")
    town.make()
    assert town.read()[1] == []


def test_a_junction_has_one_light_and_no_crossings(town: Town) -> None:
    along = [
        town.node(100, 100),
        town.node(480, 100, highway="traffic_signals"),
        town.node(490, 100, highway="crossing"),
        town.node(510, 100, highway="traffic_signals"),
        town.node(600, 100, highway="crossing"),
        town.node(610, 100, highway="crossing"),
        town.node(700, 100),
    ]
    town.way(*along, highway="primary")
    town.make()
    assert sorted(town.read()[1]) == [(LIGHT, NO_HEADING, (480, 100)), (CROSSING, 45, (600, 100))]


def box(x: float, y: float, width: float, height: float) -> list[tuple[float, float]]:
    return [(x, y), (x + width, y), (x + width, y + height), (x, y + height)]


def test_a_building_is_in_the_map_even_far_from_a_street(town: Town) -> None:
    town.way(town.node(100, 100), town.node(200, 100), highway="residential")
    house = [(1100, 1100), (1112, 1100), (1112, 1106), (1106, 1106), (1106, 1110), (1100, 1110)]
    town.outline(*house, building="house")
    town.make()
    assert town.buildings() == {(2, 2): [set(house)]}


@pytest.mark.parametrize(("corner", "squares"), [
    ((490, 100), [(0, 0), (1, 0)]),
    ((490, 490), [(0, 0), (0, 1), (1, 0), (1, 1)]),
])
def test_a_building_on_an_edge_is_whole_in_every_square_it_reaches(
    town: Town, corner: tuple[float, float], squares: list[tuple[int, int]]
) -> None:
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*box(*corner, 30, 20), building="yes")
    town.make()
    assert town.buildings() == {square: [set(box(*corner, 30, 20))] for square in squares}


def test_what_is_not_drawn_as_a_building(town: Town) -> None:
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*box(100, 100, 5, 5), building="shed")
    town.outline(*box(100, 200, 20, 20), building="no")
    town.outline(*box(100, 300, 20, 20), leisure="park")
    town.outline(*box(100, 400, 20, 20), highway="pedestrian", area="yes")
    town.outline(*box(-100, 100, 20, 20), building="yes")
    town.outline(*box(200, 300, 20, 20), natural="wood")
    town.way(*(town.node(*corner) for corner in box(300, 100, 20, 20)), building="yes")
    town.make()
    assert [town.shapes(name) for name in ("buildings", "water")] == [{}, {}]
    assert list(town.shapes("parks")) == [(0, 0)]


def test_a_building_of_several_outlines(town: Town) -> None:
    """Two wings that stand apart, one with a courtyard, which is filled in."""
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*box(100, 100, 40, 40))
    town.outline(*box(110, 110, 10, 10))
    town.outline(*box(200, 100, 20, 40))
    town.relation("outer", "inner", "outer", type="multipolygon", building="school")
    town.make()
    (square, found), = town.buildings().items()
    assert square == (0, 0)
    assert sorted(found, key=min) == [set(box(100, 100, 40, 40)), set(box(200, 100, 20, 40))]


def around(points: list[tuple[float, float]]) -> float:
    """Square meters, below zero for an outline that runs clockwise."""
    return sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(points, points[1:] + points[:1])) / 2


@pytest.mark.parametrize(("tags", "name"), [({"natural": "water"}, "water"), ({"leisure": "park"}, "parks")])
def test_water_and_parks_are_cut_at_the_squares(town: Town, tags: dict[str, str], name: str) -> None:
    """A slanted one over many squares: each has its own part, and together they are all of it."""
    corners = [(120, 80), (1730, 390), (1610, 1290), (900, 700), (260, 1180)]
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*corners, **tags)
    town.make()
    parts = town.shapes(name)
    assert len(parts) == 11
    for (column, row), outlines in parts.items():
        for x, y in (point for outline in outlines for point in outline):
            assert 0 <= x - column * 500 <= 500 and 0 <= y - row * 500 <= 500
    total = sum(around(outline) for outlines in parts.values() for outline in outlines)
    assert abs(total) == pytest.approx(abs(around(corners)), rel=0.001)


def test_an_island_runs_the_other_way_than_its_lake(town: Town) -> None:
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*box(600, 600, 300, 300))
    town.outline(*box(700, 700, 50, 40))
    town.relation("outer", "inner", type="multipolygon", natural="water")
    town.make()
    (square, found), = town.shapes("water").items()
    lake, island = sorted(map(around, found), key=abs, reverse=True)
    assert square == (1, 1) and lake * island < 0
    assert (abs(lake), abs(island)) == (300 * 300, 50 * 40)


def test_what_can_be_searched_for(town: Town) -> None:
    town.way(town.node(100, 50), town.node(1100, 50), highway="residential", name="Oak Street")
    address = {"addr:housenumber": "12", "addr:street": "Oak Street", "addr:city": "Springfield"}
    town.node(110, 60, amenity="cafe", name="Joe's", **address)
    town.outline(*box(200, 60, 20, 10), building="house", **address)
    town.node(300, 60, shop="books", name="Pages")
    # Nobody rides to these.
    town.node(310, 60, power="substation", name="North")
    town.node(320, 60, highway="bus_stop", name="Oak Street at Elm")
    town.node(330, 60, **{"addr:housenumber": "14"})
    town.node(-300, 60, shop="books", name="Too Far West")
    # An outline that isn't closed.
    town.way(town.node(400, 60), town.node(420, 60), town.node(420, 80))
    town.relation("outer", type="multipolygon", amenity="school", name="Broken School")
    town.make()
    assert town.places() == [
        (PLACE, "Joe's", "12 Oak Street", [(110, 60)]),
        (PLACE, "Pages", "", [(300, 60)]),
        (ADDRESS, "12 Oak Street", "Springfield", [(210, 65)]),
        (STREET, "Oak Street", "", [(100, 50), (500, 50), (1000, 50)]),
    ]


def test_a_place_that_is_in_the_map_twice_is_found_once(town: Town) -> None:
    town.way(town.node(100, 50), town.node(200, 50), highway="residential")
    town.outline(*box(100, 100, 100, 100), amenity="school", name="Hill School")
    town.node(160, 150, building="school", name="Hill School", **{"addr:housenumber": "5", "addr:street": "Elm Street"})
    town.node(900, 150, amenity="school", name="Hill School")
    town.make()
    assert town.places() == [
        (PLACE, "Hill School", "5 Elm Street", [(160, 150)]),
        (PLACE, "Hill School", "", [(900, 150)]),
    ]


@pytest.mark.parametrize(("text", "words"), [
    ("Joe's Café", " joes cafe"), ("Joe\N{RIGHT SINGLE QUOTATION MARK}s", " joes"), ("A&W, 1st-Street", " a w 1st street"), ("--", ""),
])
def test_words_are_plain(text: str, words: str) -> None:
    assert make_map.words(text) == words


def test_the_same_streets_make_the_same_file(town: Town) -> None:
    """The phone downloads the map again only when its bytes change."""
    for y, name in ((100, "Oak Street"), (200, "Elm Street"), (300, "Ash Street")):
        town.way(town.node(100, y), town.node(2100, y + 800), highway="residential", name=name)
    town.outline(*box(300, 300, 20, 20), building="yes")
    town.outline(*box(400, 300, 900, 700), natural="water")
    for x in (100, 900):
        town.node(x, 400, shop="books", name="Pages")
    town.make()
    first = town.target.read_bytes()
    town.make()
    assert town.target.read_bytes() == first


def test_an_area_without_streets_keeps_the_old_map(town: Town) -> None:
    town.way(town.node(100, 100), town.node(200, 100), highway="residential")
    town.make()
    first = town.target.read_bytes()
    assert town.make(area=["10", "10", "10.1", "10.1"]) == 2
    assert town.target.read_bytes() == first
