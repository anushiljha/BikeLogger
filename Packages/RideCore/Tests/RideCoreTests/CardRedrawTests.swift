import RideCore
import Testing

struct CardRedrawTests {
    /// When the card is redrawn in a minute with a fix every second and a save every 5.
    private func redraws(speed: Double?, appIsOnScreen: Bool = false, fixesLateBy late: Int = 0) -> [Int] {
        var redraws = [0]
        for second in 1...60 {
            // Every other fix is late.
            let time = second * 1000 + (second.isMultiple(of: 2) ? late : 0)
            for justSaved in second.isMultiple(of: 5) ? [false, true] : [false] where cardNeedsRedraw(
                millisecondsSinceLast: time - redraws.last!, speed: speed, appIsOnScreen: appIsOnScreen,
                justSaved: justSaved
            ) {
                redraws.append(time)
            }
        }
        return redraws
    }

    private let everySave = Array(stride(from: 0, through: 60_000, by: 5000))

    @Test func ridingRedrawsEvery3Seconds() {
        #expect(redraws(speed: 5) == Array(stride(from: 0, through: 60_000, by: 3000)))
    }

    @Test func aLateFixDoesNotCostAnotherSecond() {
        let times = redraws(speed: 5, fixesLateBy: 200)
        #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 <= 3200 })
    }

    @Test func standingStillRedrawsWithEachSave() {
        #expect(redraws(speed: 0) == everySave)
    }

    @Test func theFirstSaveAfterStoppingRedraws() {
        // Even right after a redraw. Otherwise the card would show the old speed until the next save.
        #expect(cardNeedsRedraw(millisecondsSinceLast: 500, speed: 0, appIsOnScreen: false, justSaved: true))
    }

    @Test func withoutASpeedItRedrawsWithEachSave() {
        #expect(redraws(speed: nil) == everySave)
    }

    @Test func theAppOnScreenRedrawsWithEachSave() {
        #expect(redraws(speed: 5, appIsOnScreen: true) == everySave)
    }
}
