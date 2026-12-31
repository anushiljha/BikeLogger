// The iPhone's units, turned into the ones the Galaxy S4 used, so old and new rides
// can be compared.

/// iOS reports acceleration in g, with the opposite sign to Android. In m/s², a phone
/// lying face up reads about +9.81 on z.
public func metersPerSecondSquared(fromG g: Double) -> Double {
    g * -9.80665
}

public func hectopascals(fromKilopascals kilopascals: Double) -> Double {
    kilopascals * 10
}

/// Only for showing a speed. It's saved in m/s.
public func milesPerHour(fromMetersPerSecond metersPerSecond: Double) -> Double {
    metersPerSecond * 2.23694
}

/// Only for showing a distance.
public func miles(fromMeters meters: Double) -> Double {
    meters / 1609.344
}
