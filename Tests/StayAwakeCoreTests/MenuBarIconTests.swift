import XCTest
@testable import StayAwakeCore

final class MenuBarIconTests: XCTestCase {
    func testIconFollowsTheSelectedModeOnly() {
        XCTAssertEqual(MenuBarIcon.imageName(for: .sleep), "MenuBarAllowSleep")
        XCTAssertEqual(MenuBarIcon.imageName(for: .awake), "MenuBarStayAwake")
        XCTAssertEqual(MenuBarIcon.imageName(for: .custom), "MenuBarByRule")
    }

    func testStayAwakeOnAWeekendIsPausedButStillTheSelectedOption() {
        // Saturday 12 Dec 2026, 10:30: the standard schedule (weekdays) is paused, so the Mac may sleep,
        // but the selected option is still Stay Awake, so the icon is the sun.
        let paused = Schedule.standard.pause(weekday: 7, minute: 10 * 60 + 30, wifiConnected: true, onPower: true)
        XCTAssertEqual(paused, .offSchedule)
        XCTAssertFalse(SleepPolicy.shouldDisableSleep(mode: .awake, custom: .customDefault, weekday: 7, minute: 630, wifiConnected: true, onPower: true))
        XCTAssertEqual(MenuBarIcon.imageName(for: .awake), "MenuBarStayAwake")
    }

    func testMenuIsAsWideAsItsLongestLineWithinLimits() {
        XCTAssertEqual(MenuLayout.width(forLongestLine: 100), 290)
        XCTAssertEqual(MenuLayout.width(forLongestLine: 300.5), 347)
        XCTAssertEqual(MenuLayout.width(forLongestLine: 600), 400)
    }

    func testAllowSleepStillLetsTheMacSleep() {
        XCTAssertFalse(SleepPolicy.shouldDisableSleep(mode: .sleep, custom: .customDefault, weekday: 2, minute: 630, wifiConnected: true, onPower: true))
    }
}
