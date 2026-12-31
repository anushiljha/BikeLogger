import RideCore
import Testing

struct DirectionsTests {
    /// Meters east and north of a made-up corner.
    private func place(_ east: Double, _ north: Double) -> Place {
        Place(latitude: 10 + north / 111_320, longitude: 20 + east / 109_628.8)
    }

    /// 500 m north, 300 m east on Grove Street, and 400 m north again.
    private func toTheLibrary(_ first: String = "Turn right onto Grove Street") throws -> Directions {
        try #require(Directions([
            Directions.Step(words: "Proceed to the route", line: [place(0, 0), place(0, 0)]),
            Directions.Step(words: first, line: [place(0, 0), place(0, 500)]),
            Directions.Step(words: "Use the crosswalk and turn left onto Mill Avenue", line: [place(0, 500), place(300, 500)]),
            Directions.Step(words: "The destination is on your left", line: [place(300, 500), place(300, 900)]),
        ]))
    }

    /// One fix for every 6 m.
    private func ride(_ follower: inout DirectionsFollower, from a: (Double, Double), to b: (Double, Double)) {
        let steps = Int(max(abs(b.0 - a.0), abs(b.1 - a.1)) / 6)
        for step in 0...steps {
            let part = Double(step) / Double(steps)
            follower.add(place(a.0 + (b.0 - a.0) * part, a.1 + (b.1 - a.1) * part))
        }
    }

    @Test func aTurnIsAtTheEndOfItsStep() throws {
        let directions = try toTheLibrary()
        #expect(directions.turns.map(\.kind) == [.right, .left, .there])
        #expect(directions.turns.map { $0.meters.rounded() } == [500, 800, 1200])
        #expect(directions.line.count == 4)
        #expect(Directions([Directions.Step(words: "Arrive", line: [place(0, 0)])]) == nil)
    }

    @Test func onlyAStreetsNameStandsAlone() throws {
        func words(_ sentence: String) throws -> String { try toTheLibrary(sentence).turns[0].words }
        #expect(try words("Turn right onto Grove Street") == "Grove Street")
        #expect(try words("Turn right onto 21st St") == "21st St")
        #expect(try words("Turn right onto the path") == "Turn right onto the path")
        #expect(try words("Turn right") == "Turn right")
        #expect(try words("Use the crosswalk and turn right onto Grove Street") == "Use the crosswalk and turn right onto Grove Street")
    }

    @Test func theArrowSaysWhatTheWordsSay() throws {
        func kind(_ sentence: String) throws -> Directions.Turn.Kind { try toTheLibrary(sentence).turns[0].kind }
        #expect(try kind("Take a slight left turn onto Right Lane") == .slightLeft)
        #expect(try kind("Keep right onto Grove Street") == .slightRight)
        #expect(try kind("Take a sharp left turn onto Grove Street") == .left)
        #expect(try kind("Make a U-turn onto Grove Street") == .back)
        #expect(try kind("Continue straight onto the path") == .straight)
        // Without a side in the words, it's the bend of the line: here a corner to the right.
        #expect(try kind("Continue onto Grove Street") == .right)
        #expect(try kind("Biegen Sie rechts ab") == .right)
    }

    @Test func theNextTurnComesCloser() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (4, 0), to: (4, 400))
        #expect(follower.turn.words == "Grove Street")
        #expect(abs(follower.turn.meters - follower.meters - 100) < 1)
        #expect(abs(follower.metersToGo - 800) < 1)
        ride(&follower, from: (4, 400), to: (4, 504))
        ride(&follower, from: (4, 504), to: (150, 504))
        #expect(follower.turn.kind == .left)
        #expect(abs(follower.metersToGo - 550) < 1)
        #expect(!follower.hasLeft)
    }

    @Test func youGetThere() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (0, 0), to: (0, 500))
        ride(&follower, from: (0, 500), to: (300, 500))
        ride(&follower, from: (300, 500), to: (300, 860))
        #expect(!follower.isThere)
        ride(&follower, from: (300, 860), to: (300, 890))
        #expect(follower.isThere && !follower.isOver)
        // Locking up behind it changes nothing, and riding on ends it.
        ride(&follower, from: (300, 890), to: (380, 950))
        #expect(follower.isThere && !follower.isOver && !follower.hasLeft)
        ride(&follower, from: (380, 950), to: (380, 1100))
        #expect(follower.isOver)
    }

    @Test func oneBadFixIsNotLeaving() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (0, 0), to: (0, 200))
        for _ in 0..<3 { follower.add(place(90, 200)) }
        #expect(!follower.hasLeft)
        follower.add(place(0, 206))
        for _ in 0..<3 { follower.add(place(90, 200)) }
        #expect(!follower.hasLeft)
    }

    @Test func leavingAndComingBack() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (0, 0), to: (0, 200))
        ride(&follower, from: (0, 200), to: (-120, 200))
        #expect(follower.hasLeft)
        ride(&follower, from: (-120, 200), to: (0, 200))
        #expect(!follower.hasLeft)
        #expect(abs(follower.meters - 200) < 1)
    }

    @Test func ridingBackIsLeaving() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (0, 0), to: (0, 300))
        ride(&follower, from: (0, 300), to: (0, 210))
        #expect(!follower.hasLeft)
        ride(&follower, from: (0, 210), to: (0, 150))
        #expect(follower.hasLeft)
    }

    /// The phone was locked for a while, or you knew a short cut.
    @Test func aLaterPartOfTheLineCounts() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (0, 0), to: (0, 100))
        follower.add(place(300, 700))
        #expect(!follower.hasLeft)
        #expect(abs(follower.metersToGo - 200) < 1)
        #expect(follower.turn.kind == .there)
    }

    /// Up a street, around a block, and down the same street again.
    @Test func aLineThatComesBackIsFollowedInOrder() throws {
        var follower = DirectionsFollower(try #require(Directions([
            Directions.Step(words: "Turn left", line: [place(0, 0), place(0, 1000)]),
            Directions.Step(words: "Turn left", line: [place(0, 1000), place(-100, 1000)]),
            Directions.Step(words: "Turn left", line: [place(-100, 1000), place(-100, 900), place(0, 900)]),
            Directions.Step(words: "Arrive at the destination", line: [place(0, 900), place(0, 100)]),
        ])))
        ride(&follower, from: (0, 0), to: (0, 600))
        #expect(abs(follower.meters - 600) < 1)
        ride(&follower, from: (0, 600), to: (0, 1000))
        ride(&follower, from: (0, 1000), to: (-100, 1000))
        ride(&follower, from: (-100, 1000), to: (-100, 900))
        ride(&follower, from: (-100, 900), to: (0, 900))
        ride(&follower, from: (0, 900), to: (0, 400))
        #expect(abs(follower.metersToGo - 300) < 1)
        #expect(!follower.hasLeft)
    }

    /// A ride can start at a door far from the street, and mustn't ask for a new route there.
    @Test func gettingToTheLineIsNotLeavingIt() throws {
        var follower = DirectionsFollower(try toTheLibrary())
        ride(&follower, from: (-100, 0), to: (-100, 30))
        ride(&follower, from: (-100, 30), to: (0, 30))
        #expect(!follower.hasLeft)
        #expect(abs(follower.meters - 30) < 1)

        var wrongWay = DirectionsFollower(try toTheLibrary())
        ride(&wrongWay, from: (-100, 0), to: (-250, 0))
        #expect(wrongWay.hasLeft)
    }

    @Test func theLineAheadStartsWhereYouAre() throws {
        let directions = try toTheLibrary()
        let rest = directions.rest(from: 600)
        #expect(rest.count == 3)
        #expect(abs(rest[0].longitude - place(100, 500).longitude) < 1e-6)
        #expect(rest.last == place(300, 900))
        #expect(directions.rest(from: directions.meters).count == 1)
        #expect(abs(directions.heading(at: 0)) < 1)
        #expect(abs(directions.heading(at: 550) - 90) < 1)
        #expect(abs(directions.heading(at: directions.meters)) < 1)
    }

    @Test func distancesReadLikeRoadSigns() {
        let feet = { turnDistanceText($0 / 3.28084) }
        #expect([0, 39, 41, 74, 76, 349, 990].map(feet) == [
            "Now", "Now", "50 feet", "50 feet", "100 feet", "350 feet", "1000 feet",
        ])
        #expect([1001, 5280, 7000].map(feet) == ["0.2 miles", "1.0 miles", "1.3 miles"])
    }
}
