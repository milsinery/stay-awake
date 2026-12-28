import Foundation

/// When Stay Awake holds: selected days and hours, optionally only on Wi-Fi or Ethernet, or on power,
/// and, on battery, only while the charge is above a limit.
/// `wifi` and `wifiConnected` keep their names, because the rule is stored under `customWifi`: a cable counts too.
/// Weekday numbers match `Calendar`: 1 is Sunday. Day bits use the same order, Sunday = bit 0.
public struct Schedule: Equatable {
    public var days: Int
    public var allDay: Bool
    public var start: Int // minutes from midnight
    public var end: Int
    public var wifi: Bool
    public var power: Bool
    public var battery: Bool
    public var batteryLimit: Int // percent; at or below it the Mac sleeps on battery

    public static let weekdays = 0b0111110
    public static let everyDay = 0b1111111
    public static let defaultBatteryLimit = 10
    /// The slider's range in By Rule. Stay Awake keeps the default, with no setting.
    public static let batteryLimits = 5...50
    public static let batteryLimitStep = 5
    public static let standard = Schedule(days: weekdays, allDay: false, start: 8 * 60, end: 20 * 60, wifi: true, power: false, battery: true)
    public static let customDefault = Schedule(days: everyDay, allDay: true, start: 8 * 60, end: 20 * 60, wifi: false, power: false, battery: true)

    public init(
        days: Int, allDay: Bool, start: Int, end: Int, wifi: Bool, power: Bool,
        battery: Bool = false, batteryLimit: Int = defaultBatteryLimit
    ) {
        self.days = days
        self.allDay = allDay
        self.start = start
        self.end = end
        self.wifi = wifi
        self.power = power
        self.battery = battery
        self.batteryLimit = min(Schedule.batteryLimits.upperBound, max(Schedule.batteryLimits.lowerBound, batteryLimit))
    }

    /// "Only on power adapter" keeps the Mac awake only while charging, so the battery limit has nothing to guard then.
    public var guardsBattery: Bool {
        battery && !power
    }

    public func hasDay(_ weekday: Int) -> Bool {
        days & (1 << (weekday - 1)) != 0
    }

    public enum Pause: Equatable, CaseIterable {
        case noWifi
        case onBattery
        case lowBattery
        case offSchedule
    }

    /// Wi-Fi is checked before power, power before the charge, and the charge before the clock. The first miss wins.
    /// `batteryLevel` is the internal battery in percent, nil on a Mac without one.
    public func pause(weekday: Int, minute: Int, wifiConnected: Bool, onPower: Bool, batteryLevel: Int? = nil) -> Pause? {
        if wifi && !wifiConnected { return .noWifi }
        if power && !onPower { return .onBattery }
        if battery && !onPower, let batteryLevel, batteryLevel <= batteryLimit { return .lowBattery }
        if !isScheduled(weekday: weekday, minute: minute) { return .offSchedule }
        return nil
    }

    public func isScheduled(weekday: Int, minute: Int) -> Bool {
        if allDay || start == end { return hasDay(weekday) }
        if start < end { return hasDay(weekday) && (start..<end).contains(minute) }
        // Overnight range: the part after midnight belongs to the previous day's schedule.
        if minute >= start { return hasDay(weekday) }
        if minute < end { return hasDay(weekday == 1 ? 7 : weekday - 1) }
        return false
    }
}

public enum SleepMode: String, Equatable {
    case sleep, awake, custom
}

public enum SleepPolicy {
    public static func shouldDisableSleep(
        mode: SleepMode,
        custom: Schedule,
        weekday: Int,
        minute: Int,
        wifiConnected: Bool,
        onPower: Bool,
        batteryLevel: Int? = nil
    ) -> Bool {
        let schedule: Schedule
        switch mode {
        case .sleep:
            return false
        case .awake:
            schedule = .standard
        case .custom:
            schedule = custom
        }
        return schedule.pause(
            weekday: weekday,
            minute: minute,
            wifiConnected: wifiConnected,
            onPower: onPower,
            batteryLevel: batteryLevel
        ) == nil
    }

    /// Whole percent from IOKit's current and maximum capacity. Nil when the values make no sense.
    public static func batteryPercent(current: Int, capacity: Int) -> Int? {
        guard capacity > 0, current >= 0 else { return nil }
        return min(100, current * 100 / capacity)
    }

    /// ⌃⌥⌘S switches between Allow Sleep and Stay Awake. By Rule leaves the menu for one of those two.
    public static func modeAfterHotkey(current: SleepMode, sleepCurrentlyDisabled: Bool) -> SleepMode {
        switch current {
        case .sleep:
            return .awake
        case .awake:
            return .sleep
        case .custom:
            return sleepCurrentlyDisabled ? .sleep : .awake
        }
    }
}
