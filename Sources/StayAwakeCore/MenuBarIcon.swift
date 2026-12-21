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

/// The menu's width follows its longest subtitle line, so a known line never wraps.
/// A rule the user built can be longer than the maximum; only then does a line wrap.
public enum MenuLayout {
    public static let minWidth: Double = 290
    public static let maxWidth: Double = 400
    /// Text starts after the checkmark column (32 pt) and ends before the trailing inset (14 pt).
    public static let textInsets: Double = 32 + 14

    public static func width(forLongestLine line: Double) -> Double {
        min(maxWidth, max(minWidth, (line + textInsets).rounded(.up)))
    }
}
