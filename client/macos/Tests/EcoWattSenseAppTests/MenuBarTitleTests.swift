import Foundation
import Testing
@testable import EcoWattSenseApp

private func time(_ seconds: Double) -> Date {
    Date(timeIntervalSince1970: 1_000_000 + seconds)
}

@Test func theFirstReadingGivesATitleAtOnce() {
    var title = MenuBarTitle()
    #expect(title.add(watts: 17.43, at: time(0)) == "17.4 W")
}

@Test func theTitleDoesNotChangeEverySecond() {
    var title = MenuBarTitle()
    _ = title.add(watts: 10, at: time(0))
    #expect(title.add(watts: 12, at: time(1)) == nil)
    #expect(title.add(watts: 14, at: time(2)) == nil)
}

@Test func afterTheIntervalTheTitleIsTheAverageOfTheReadingsSinceTheLastChange() {
    var title = MenuBarTitle()
    _ = title.add(watts: 10, at: time(0))
    _ = title.add(watts: 12, at: time(1))
    _ = title.add(watts: 14, at: time(2))
    // 12, 14 and 16 are the readings since the first title.
    #expect(title.add(watts: 16, at: time(3)) == "14.0 W")
}

@Test func theAverageStartsAgainAfterEachChange() {
    var title = MenuBarTitle()
    _ = title.add(watts: 100, at: time(0))
    _ = title.add(watts: 20, at: time(1))
    _ = title.add(watts: 20, at: time(2))
    _ = title.add(watts: 20, at: time(3))                // the title changes here
    _ = title.add(watts: 8, at: time(4))
    _ = title.add(watts: 8, at: time(5))
    #expect(title.add(watts: 8, at: time(6)) == "8.0 W")  // the 100 W of long ago is gone
}

@Test func aLongPauseStillGivesATitleAtOnce() {
    var title = MenuBarTitle()
    _ = title.add(watts: 10, at: time(0))
    #expect(title.add(watts: 30, at: time(600)) != nil)
}
