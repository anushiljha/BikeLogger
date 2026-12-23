/// A length of time as a rider reads it: "04:09", or "1:02:03" past an hour.
public func clockText(seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = twoDigits(seconds / 60 % 60)
    let rest = twoDigits(seconds % 60)
    return hours > 0 ? "\(hours):\(minutes):\(rest)" : "\(minutes):\(rest)"
}

private func twoDigits(_ number: Int) -> String {
    number < 10 ? "0\(number)" : "\(number)"
}
