import RideCore
import Testing

@Test("The part of the day a ride started in", arguments: [
    (0, "morning"), (11, "morning"), (12, "afternoon"), (16, "afternoon"), (17, "evening"), (20, "evening"),
    (21, "night"), (23, "night"),
])
func partsOfTheDay(hour: Int, words: String) {
    #expect(partOfDay(hour: hour) == words)
}
