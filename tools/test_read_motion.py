"""Tests for read_motion.py: old and new rides come out in the same units."""

from __future__ import annotations

import sqlite3
from pathlib import Path

import pytest

from read_motion import VALUES, read_motion

MEASURED = [1.5, -2.25, 30.0, 0.5, -1.0, 9.8067, 0.01, -0.02, 3.0]


def make_file(path: Path, scales: list[int], has_column: bool = True) -> Path:
    """One ride for each scale, with one reading that measured the same every time."""
    database = sqlite3.connect(path)
    database.execute("CREATE TABLE ride (id INTEGER PRIMARY KEY)")
    if has_column:
        database.execute("ALTER TABLE ride ADD COLUMN motion_scale INTEGER NOT NULL DEFAULT 1")
    database.execute(f"CREATE TABLE motion_sample (ride_id INTEGER, t_ms INTEGER, {' REAL, '.join(VALUES)} REAL)")
    for ride, scale in enumerate(scales, start=1):
        database.execute("INSERT INTO ride (id) VALUES (?)", [ride])
        if has_column:
            database.execute("UPDATE ride SET motion_scale = ? WHERE id = ?", [scale, ride])
        stored = MEASURED if scale == 1 else [round(value * scale) for value in MEASURED]
        database.execute(f"INSERT INTO motion_sample VALUES (?, ?{', ?' * 9})", [ride, ride * 1000, *stored])
    database.commit()
    database.close()
    return path


def test_a_ride_from_before_the_change(tmp_path: Path) -> None:
    motion = read_motion(make_file(tmp_path / "old.sqlite", [1], has_column=False))
    assert motion[VALUES].values.tolist() == [MEASURED]


def test_old_and_new_rides_in_one_export(tmp_path: Path) -> None:
    motion = read_motion(make_file(tmp_path / "all.sqlite", [1, 10_000]))
    assert motion["ride_id"].tolist() == [1, 2]
    for row in motion[VALUES].values.tolist():
        assert row == pytest.approx(MEASURED)


def test_time_is_in_utc(tmp_path: Path) -> None:
    motion = read_motion(make_file(tmp_path / "ride.sqlite", [10_000]))
    assert str(motion["time"][0]) == "1970-01-01 00:00:01+00:00"
