/// Migration 1: the first tables. A migration that has shipped is never edited; a
/// change is a new one. Every `_ms` time is in milliseconds since 1970.
enum Migration1 {
    static let sql = """
        CREATE TABLE ride (
            id INTEGER PRIMARY KEY,
            start_ms INTEGER NOT NULL,
            -- NULL while the ride is open.
            end_ms INTEGER CHECK (end_ms >= start_ms),
            device TEXT NOT NULL,
            mount TEXT NOT NULL,
            route_name TEXT,
            motion_hz INTEGER NOT NULL
        ) STRICT;

        -- At most one open ride: every open row has the same key, 1.
        CREATE UNIQUE INDEX ride_open ON ride (end_ms IS NULL) WHERE end_ms IS NULL;

        -- NULL means the phone couldn't tell.
        CREATE TABLE gps_point (
            ride_id INTEGER NOT NULL REFERENCES ride (id),
            t_ms INTEGER NOT NULL,
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            accuracy_m REAL NOT NULL,
            speed_mps REAL,
            speed_accuracy_mps REAL,
            altitude_m REAL,
            altitude_accuracy_m REAL,
            course_deg REAL,
            course_accuracy_deg REAL,
            PRIMARY KEY (ride_id, t_ms)
        ) STRICT, WITHOUT ROWID;

        -- Acceleration without gravity, and gravity, both in m/s² with Android's sign.
        -- Rotation in radians per second.
        CREATE TABLE motion_sample (
            ride_id INTEGER NOT NULL REFERENCES ride (id),
            t_ms INTEGER NOT NULL,
            accel_x REAL NOT NULL,
            accel_y REAL NOT NULL,
            accel_z REAL NOT NULL,
            gravity_x REAL NOT NULL,
            gravity_y REAL NOT NULL,
            gravity_z REAL NOT NULL,
            rotation_x REAL NOT NULL,
            rotation_y REAL NOT NULL,
            rotation_z REAL NOT NULL,
            PRIMARY KEY (ride_id, t_ms)
        ) STRICT, WITHOUT ROWID;

        CREATE TABLE pressure_sample (
            ride_id INTEGER NOT NULL REFERENCES ride (id),
            t_ms INTEGER NOT NULL,
            pressure_hpa REAL NOT NULL,
            PRIMARY KEY (ride_id, t_ms)
        ) STRICT, WITHOUT ROWID;

        CREATE TABLE ride_event (
            id INTEGER PRIMARY KEY,
            ride_id INTEGER NOT NULL REFERENCES ride (id),
            t_ms INTEGER NOT NULL,
            kind TEXT NOT NULL CHECK (kind IN ('start', 'stop', 'gap', 'resume')),
            -- How long nothing was recorded, from t_ms. Only gaps have one.
            gap_ms INTEGER,
            -- From 0 to 1.
            battery REAL CHECK (battery BETWEEN 0 AND 1),
            CHECK ((kind = 'gap') = (gap_ms IS NOT NULL))
        ) STRICT;
        """
}
