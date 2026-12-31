@testable import RideCore
import Testing

struct TypedPlaceTests {
    /// The same ones as in `tools/test_make_map.py`, because the two have to match.
    @Test("Words are plain", arguments: [
        ("Joe's Café", ["joes", "cafe"]), ("Joe\u{2019}s", ["joes"]), ("A&W, 1st-Street", ["a", "w", "1st", "street"]), ("--", []),
    ])
    func words(typed: String, words: [String]) {
        #expect(TypedPlace(typed).beginnings.map { $0[0] } == words)
    }

    @Test func aShortWordCanBeALongOne() {
        #expect(TypedPlace("Mill Rd").beginnings == [["mill"], ["rd", "road"]])
        // A street or a saint.
        #expect(TypedPlace("st").beginnings == [["st", "saint"]])
    }

    @Test func aHouseNumberCanBeLeftOut() {
        #expect(TypedPlace("12 Oak").withoutNumber == TypedPlace("oak"))
        #expect(TypedPlace("12").withoutNumber == nil)
        #expect(TypedPlace("1st Street").withoutNumber == nil)
        #expect(TypedPlace("Oak 12").withoutNumber == nil)
        #expect(TypedPlace("").withoutNumber == nil)
        #expect(TypedPlace("12 Oak").hasNumber && TypedPlace("Oak 12").hasNumber && !TypedPlace("Oak").hasNumber)
    }
}
