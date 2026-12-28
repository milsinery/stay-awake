import XCTest
@testable import StayAwakeCore

final class BatteryLimitTests: XCTestCase {
    private let monday = 2
    private let noon = 12 * 60

    func testStayAwakeAndByRuleStartAtTenPercent() {
        XCTAssertTrue(Schedule.standard.battery)
        XCTAssertEqual(Schedule.standard.batteryLimit, 10)
        XCTAssertTrue(Schedule.customDefault.battery)
        XCTAssertEqual(Schedule.customDefault.batteryLimit, 10)
    }

    func testOnBatteryTheLimitItselfAlreadyCounts() {
        let rule = Schedule.customDefault
        XCTAssertEqual(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 10), .lowBattery)
        XCTAssertEqual(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 3), .lowBattery)
        XCTAssertNil(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 11))
    }

    func testPowerAdapterNoBatteryAndSwitchOffNeverCount() {
        // Plugged in at 5 %: the Mac is charging, so there is nothing to protect.
        XCTAssertNil(Schedule.customDefault.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: true, batteryLevel: 5))
        // A Mac mini or an iMac has no battery at all.
        XCTAssertNil(Schedule.customDefault.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: nil))
        var off = Schedule.customDefault
        off.battery = false
        XCTAssertNil(off.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 5))
    }

    func testTheSliderLimitIsUsed() {
        var rule = Schedule.customDefault
        rule.batteryLimit = 40
        XCTAssertEqual(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 35), .lowBattery)
        XCTAssertNil(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 45))
    }

    func testStoredLimitStaysWithinTheSliderRange() {
        XCTAssertEqual(Schedule(days: Schedule.everyDay, allDay: true, start: 0, end: 0, wifi: false, power: false, battery: true, batteryLimit: 0).batteryLimit, 5)
        XCTAssertEqual(Schedule(days: Schedule.everyDay, allDay: true, start: 0, end: 0, wifi: false, power: false, battery: true, batteryLimit: 90).batteryLimit, 50)
    }

    func testOnlyOnPowerAdapterLeavesTheLimitNothingToGuard() {
        var rule = Schedule.customDefault
        XCTAssertTrue(rule.guardsBattery)
        rule.power = true
        XCTAssertFalse(rule.guardsBattery)
        // The power condition already lets the Mac sleep on battery, and says so.
        XCTAssertEqual(rule.pause(weekday: monday, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 5), .onBattery)
    }

    func testNetworkAndPowerComeBeforeTheChargeAndTheChargeBeforeTheClock() {
        XCTAssertEqual(
            Schedule.standard.pause(weekday: monday, minute: noon, wifiConnected: false, onPower: false, batteryLevel: 5),
            .noWifi
        )
        // Saturday is off schedule for Stay Awake, but low battery is the first miss.
        XCTAssertEqual(
            Schedule.standard.pause(weekday: 7, minute: noon, wifiConnected: true, onPower: false, batteryLevel: 5),
            .lowBattery
        )
    }

    func testStayAwakeSleepsAtTheBuiltInLimit() {
        XCTAssertFalse(SleepPolicy.shouldDisableSleep(
            mode: .awake,
            custom: .customDefault,
            weekday: monday,
            minute: noon,
            wifiConnected: true,
            onPower: false,
            batteryLevel: 10
        ))
        XCTAssertTrue(SleepPolicy.shouldDisableSleep(
            mode: .awake,
            custom: .customDefault,
            weekday: monday,
            minute: noon,
            wifiConnected: true,
            onPower: false,
            batteryLevel: 11
        ))
    }

    func testPercentFromIOKitCapacity() {
        // Apple laptops report capacity in percent already; older or third-party sources use mAh.
        XCTAssertEqual(SleepPolicy.batteryPercent(current: 15, capacity: 100), 15)
        XCTAssertEqual(SleepPolicy.batteryPercent(current: 1000, capacity: 4000), 25)
        XCTAssertEqual(SleepPolicy.batteryPercent(current: 120, capacity: 100), 100)
        XCTAssertNil(SleepPolicy.batteryPercent(current: 10, capacity: 0))
        XCTAssertNil(SleepPolicy.batteryPercent(current: -1, capacity: 100))
    }
}
