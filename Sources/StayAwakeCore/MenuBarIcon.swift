import Foundation

/// The menu-bar icon shows which option is selected, not whether the schedule happens to
/// keep the Mac awake right now: Allow Sleep is the moon, Stay Awake the sun, By Rule the
/// calendar, also on a weekend, outside the hours or without Wi-Fi.
public enum MenuBarIcon {
    public static func symbol(for mode: SleepMode) -> String {
        switch mode {
        case .sleep:
            return "moon.fill"
        case .awake:
            return "sun.max.fill"
        case .custom:
            return "calendar"
        }
    }
}
