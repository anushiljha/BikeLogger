# The ride database

One SQLite file on the phone, `BikeLogger.sqlite`. The tables are made by
[`Migration1.swift`](../Packages/Persistence/Sources/Persistence/Migration1.swift),
[`Migration2.swift`](../Packages/Persistence/Sources/Persistence/Migration2.swift) and
[`Migration3.swift`](../Packages/Persistence/Sources/Persistence/Migration3.swift).

```mermaid
erDiagram
    ride ||--o{ gps_point : has
    ride ||--o{ motion_sample : has
    ride ||--o{ pressure_sample : has
    ride ||--|{ ride_event : has
    ride {
        int id PK
        int start_ms
        int end_ms "NULL while open"
        text device
        text mount
        text route_name
        int motion_hz
        int motion_scale "divide motion by this"
        int motion_dropped "1 if its motion is only on the PC"
    }
    gps_point {
        int ride_id PK, FK
        int t_ms PK
        real lat
        real lon
        real accuracy_m
        real speed_mps
        real speed_accuracy_mps
        real altitude_m
        real altitude_accuracy_m
        real course_deg
        real course_accuracy_deg
    }
    motion_sample {
        int ride_id PK, FK
        int t_ms PK
        real accel_xyz "3 columns, m/s² × motion_scale"
        real gravity_xyz "3 columns, m/s² × motion_scale"
        real rotation_xyz "3 columns, rad/s × motion_scale"
    }
    pressure_sample {
        int ride_id PK, FK
        int t_ms PK
        real pressure_hpa
    }
    ride_event {
        int id PK
        int ride_id FK
        int t_ms
        text kind "start, stop, gap, resume"
        int gap_ms "only for a gap"
        real battery "0 to 1"
    }
```

## Why it looks like this

- **Time** is always in milliseconds since 1970, and is the sensor's own time, not the
  moment the app handled the reading.
- **Readings are keyed by ride and time.** The rows are stored in that order, so
  reading one ride from start to end is a single pass, with no extra index.
- **One open ride.** A unique index on the rides without an end refuses a second one.
- **Units match the old Galaxy S4 rides.** iOS reports acceleration in g with the
  opposite sign, and pressure in kPa. Here, a phone lying face up reads about +9.81 on
  `gravity_z`, once it's divided by `motion_scale`.
- **Motion is stored as whole numbers**, 10,000 to one m/s² or radian per second. SQLite
  keeps those in 2 or 3 bytes each instead of 8. The rounding, 0.00005 at most, is far
  below the sensors' own noise. Each ride says what to divide by in `motion_scale`; for
  rides from before this it's 1, because they were saved as measured.
- **Gravity has its own columns.** It shows which way is down, so a bump can be
  measured the same way at any mounting angle.
- **`route_name` can be empty**, which means the name was cleared. NULL means it never had one.
- **NULL means the phone couldn't tell**, for example its direction while standing still.

An hour of riding, at 100 motion readings a second, takes about 17 MB.

**The phone keeps about 130 hours of motion.** Past 2 GB, the oldest rides that are on the PC lose
their rows in `motion_sample` there, and `motion_dropped` becomes 1. Their other tables stay, so the
app still shows them. They are never sent again, and the file on the PC is always whole. The PC
deletes nothing.

## Reading it in pandas

On the PC, each ride is a file of its own with these same tables, named after when it
started, in UTC. **Export all rides** in the app makes one file with every ride instead, without
the motion that is only on the PC.

[`read_motion.py`](../tools/read_motion.py) divides by `motion_scale`, so every ride comes
out in m/s² and radians per second, however it was stored:

```python
from read_motion import read_motion

motion = read_motion("BikeLogger-2027-01-05T181502Z.sqlite")
```

What you call your rides is in `names.json` beside them, by file name, because a ride can get
its name after it was sent. In the ride's own file, `route_name` is only what it was called by
then. An empty name there means it was cleared:

```python
import json

names = json.load(open("names.json"))  # {"BikeLogger-2027-01-05T181502Z.sqlite": "Lake loop"}
```

The other tables need no conversion and can be read with `pd.read_sql`.

When copying `BikeLogger.sqlite` off the phone by hand instead, copy
`BikeLogger.sqlite-wal` with it: the newest rows can still be in there.
