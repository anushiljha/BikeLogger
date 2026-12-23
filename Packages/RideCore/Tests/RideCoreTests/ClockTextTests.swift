import RideCore
import Testing

@Test("The clock rolls over at each minute and at the hour", arguments: [
    (0, "00:00"),
    (59, "00:59"),
    (60, "01:00"),
    (3599, "59:59"),
    (3600, "1:00:00"),
    (3723, "1:02:03"),
])
func clock(seconds: Int, text: String) {
    #expect(clockText(seconds: seconds) == text)
}
