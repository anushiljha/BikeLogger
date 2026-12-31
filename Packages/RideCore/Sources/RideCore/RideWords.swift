/// For a ride without a name: "Tuesday evening". The hour is from 0 to 23.
public func partOfDay(hour: Int) -> String {
    switch hour {
    case ..<12: "morning"
    case ..<17: "afternoon"
    case ..<21: "evening"
    default: "night"
    }
}
