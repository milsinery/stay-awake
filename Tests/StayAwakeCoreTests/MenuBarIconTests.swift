import XCTest
@testable import StayAwakeCore

final class MenuBarIconTests: XCTestCase {
    func testIconFollowsTheSelectedModeOnly() {
        XCTAssertEqual(MenuBarIcon.symbol(for: .sleep), "moon.fill")
        XCTAssertEqual(MenuBarIcon.symbol(for: .awake), "sun.max.fill")
        XCTAssertEqual(MenuBarIcon.symbol(for: .custom), "calendar")
    }

    func testStayAwakeOnAWeekendIsPausedButStillTheSelectedOption() {
        // Saturday 12 Dec 2026, 10:30: the standard schedule (weekdays) is paused, so the Mac may sleep,
        // but the selected option is still Stay Awake, so the icon is the sun.
        let paused = Schedule.standard.pause(weekday: 7, minute: 10 * 60 + 30, wifiConnected: true, onPower: true)
        XCTAssertEqual(paused, .offSchedule)
        XCTAssertFalse(SleepPolicy.shouldDisableSleep(mode: .awake, custom: .customDefault, weekday: 7, minute: 630, wifiConnected: true, onPower: true))
        XCTAssertEqual(MenuBarIcon.symbol(for: .awake), "sun.max.fill")
    }

    func testAllowSleepStillLetsTheMacSleep() {
        XCTAssertFalse(SleepPolicy.shouldDisableSleep(mode: .sleep, custom: .customDefault, weekday: 2, minute: 630, wifiConnected: true, onPower: true))
    }
}
