import Foundation

/// The menu-bar icon shows which option is selected, not whether the schedule happens to
/// keep the Mac awake right now: Allow Sleep, Stay Awake and By Rule each have their own
/// icon, also on a weekend, outside the hours or without Wi-Fi or Ethernet.
public enum MenuBarIcon {
    /// Name of the template image in Assets.xcassets for the selected option.
    public static func imageName(for mode: SleepMode) -> String {
        switch mode {
        case .sleep:
            return "MenuBarAllowSleep"
        case .awake:
            return "MenuBarStayAwake"
        case .custom:
            return "MenuBarByRule"
        }
    }

    /// Height and width of the icon in the menu bar, in points.
    public static let pointSize: Double = 16
}
