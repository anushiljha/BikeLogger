# The ride database

One SQLite file on the phone, `BikeLogger.sqlite`. The tables are made by
[`Migration1.swift`](../Packages/Persistence/Sources/Persistence/Migration1.swift).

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
        real accel_xyz "3 columns, m/s²"
        real gravity_xyz "3 columns, m/s²"
        real rotation_xyz "3 columns, rad/s"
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
  `gravity_z`.
- **Gravity has its own columns.** It shows which way is down, so a bump can be
  measured the same way at any mounting angle.
- **NULL means the phone couldn't tell**, for example its direction while standing still.

An hour of motion at 100 readings a second takes about 39 MB.

## Reading it in pandas

On the PC, each ride is a file of its own with these same tables, named after when it
started, in UTC. **Export rides** in the app makes one file with every ride instead.

```python
import sqlite3
import pandas as pd

db = sqlite3.connect("BikeLogger-2027-01-05T181502Z.sqlite")
motion = pd.read_sql("SELECT * FROM motion_sample ORDER BY t_ms", db)
motion["time"] = pd.to_datetime(motion["t_ms"], unit="ms", utc=True)
```

When copying `BikeLogger.sqlite` off the phone by hand instead, copy
`BikeLogger.sqlite-wal` with it: the newest rows can still be in there.
