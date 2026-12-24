"""Open a ride's motion in pandas, in m/s² and radians per second.

    from read_motion import read_motion
    motion = read_motion("BikeLogger-2027-01-05T181502Z.sqlite")

Newer rides store motion as whole numbers, to take less room, and `ride.motion_scale` says
what to divide them by. Older rides were saved as measured. Both come out the same here.
"""

from __future__ import annotations

import sqlite3
from contextlib import closing
from pathlib import Path

import pandas as pd

VALUES = [f"{kind}_{axis}" for kind in ("accel", "gravity", "rotation") for axis in "xyz"]


def read_motion(path: str | Path) -> pd.DataFrame:
    """Every motion reading in the file, oldest first. The file is only read."""
    with closing(sqlite3.connect(f"{Path(path).resolve().as_uri()}?mode=ro", uri=True)) as database:
        rides = pd.read_sql("SELECT * FROM ride", database, index_col="id")
        motion = pd.read_sql("SELECT * FROM motion_sample ORDER BY t_ms", database)
    # Files from before the change don't have the column.
    if "motion_scale" in rides:
        motion[VALUES] = motion[VALUES].div(motion["ride_id"].map(rides["motion_scale"]), axis=0)
    motion["time"] = pd.to_datetime(motion["t_ms"], unit="ms", utc=True)
    return motion
