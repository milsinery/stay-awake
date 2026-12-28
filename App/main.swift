import AppKit
import Carbon
import CoreWLAN
import IOKit.ps
import ServiceManagement
import SwiftUI
import SystemConfiguration

// Strings come from <lang>.lproj/Localizable.strings; the English text is the key and the fallback.
private func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

// The language the app's strings are shown in, so dates and times match the text around them.
private let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

typealias Mode = SleepMode

// The internal battery in percent, nil on a Mac without one. A UPS or a connected device is a power source too.
private func batteryLevel() -> Int? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
        return nil
    }
    for source in sources {
        guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let capacity = description[kIOPSMaxCapacityKey] as? Int else {
            continue
        }
        return SleepPolicy.batteryPercent(current: current, capacity: capacity)
    }
    return nil
}

// A Mac mini or an iMac has no battery: the limit is neither shown nor mentioned there.
private let hasBattery = batteryLevel() != nil

extension Schedule {
    static var custom: Schedule {
        let defaults = UserDefaults.standard
        return Schedule(
            days: defaults.object(forKey: "customDays") as? Int ?? customDefault.days,
            allDay: defaults.object(forKey: "customAllDay") as? Bool ?? customDefault.allDay,
            start: defaults.object(forKey: "customStart") as? Int ?? customDefault.start,
            end: defaults.object(forKey: "customEnd") as? Int ?? customDefault.end,
            wifi: defaults.object(forKey: "customWifi") as? Bool ?? customDefault.wifi,
            power: defaults.object(forKey: "customPower") as? Bool ?? customDefault.power,
            battery: defaults.object(forKey: "customBattery") as? Bool ?? customDefault.battery,
            batteryLimit: defaults.object(forKey: "customBatteryLimit") as? Int ?? customDefault.batteryLimit
        )
    }

    func pauseReason(at now: Date, wifiConnected: () -> Bool, onPower: () -> Bool, batteryLevel: () -> Int?) -> String? {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: now)
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return pause(weekday: weekday, minute: minute, wifiConnected: wifiConnected(), onPower: onPower(), batteryLevel: batteryLevel())
            .map(Schedule.text(for:))
    }

    static func text(for pause: Pause) -> String {
        switch pause {
        case .noWifi:
            return L("no Wi-Fi or Ethernet")
        case .onBattery:
            return L("on battery")
        case .lowBattery:
            return L("low battery")
        case .offSchedule:
            return L("off schedule")
        }
    }

    var summary: String {
        if days == 0 { return L("No days selected") }
        var parts: [String] = []
        if days == Schedule.everyDay && allDay {
            parts.append(L("Always"))
        } else {
            parts.append(daysSummary + (allDay ? "" : " \(Schedule.time(start)) – \(Schedule.time(end))"))
        }
        if wifi { parts.append(L("on Wi-Fi or Ethernet")) }
        if power { parts.append(L("on power")) }
        if guardsBattery && hasBattery { parts.append(String(format: L("battery above %@"), Schedule.percent(batteryLimit))) }
        return parts.joined(separator: ", ")
    }

    // Percent in the app's language, like the hours: "10%" in English, "10 %" in Russian.
    static func percent(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.locale = appLocale
        return formatter.string(from: NSNumber(value: Double(value) / 100)) ?? "\(value)%"
    }

    private var daysSummary: String {
        switch days {
        case Schedule.everyDay: return L("Every day")
        case Schedule.weekdays: return L("Weekdays")
        case 0b1000001: return L("Weekends")
        default: return Schedule.orderedWeekdays.filter(hasDay).map(Schedule.dayName).joined(separator: ", ")
        }
    }

    // Weekdays in the order of the user's calendar, e.g. Monday first.
    static var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    // Two letters, capitalised: "Mo" in English, "Пн" in Russian.
    static func dayName(_ weekday: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = appLocale
        return String(calendar.shortWeekdaySymbols[weekday - 1].prefix(2)).capitalized(with: appLocale)
    }

    // AM/PM symbols in the app's language, but the 12/24-hour cycle the user picked in System Settings.
    static func time(_ minutes: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = appLocale
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current)
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }
}

// One hovered row for the whole menu: rows that move under a still cursor never get a hover-exit event.
private final class Hover: ObservableObject {
    static let shared = Hover()
    @Published var row: String?
}

// Why the selected mode isn't keeping the Mac awake right now, shown under it in the menu.
// The icon's tooltip says the same, but macOS doesn't show tooltips of menu bar items.
private final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published var pauseNote: String?
    @Published var width = CGFloat(MenuLayout.minWidth)
}

// A menu row drawn as a SwiftUI view: picking a regular menu item would close the menu.
// Quit uses it too, so all rows share one text inset.
private struct MenuRow: View {
    var mode: Mode?
    let title: String
    var shortcut: String?
    var subtitle: () -> String? = { nil }
    let action: () -> Void
    @AppStorage("mode") private var current = Mode.awake.rawValue
    // A plain observable instead of @State: the command line toolchain lacks the SwiftUI macro plugin.
    @ObservedObject private var hover = Hover.shared
    @ObservedObject private var state = MenuState.shared

    var body: some View {
        let isSelected = mode?.rawValue == current
        let isHovered = hover.row == title
        let secondary = isHovered ? Color.white.opacity(0.8) : Color.secondary
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 12)
                    .opacity(isSelected ? 1 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let subtitle = subtitle() {
                        // Wraps instead of ending in "…": "on Wi-Fi or Ethernet" made the Stay Awake summary longer than the row.
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if isSelected, let note = state.pauseNote {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // The text column fills the row instead of sharing it with a spacer, so a subtitle wraps only at the edge.
                .frame(maxWidth: .infinity, alignment: .leading)
                if let shortcut {
                    Text(shortcut).foregroundStyle(secondary)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(isHovered ? Color.white : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 5).fill(isHovered ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxHeight: .infinity, alignment: .top)
        .onHover { isInside in
            if isInside {
                hover.row = title
            } else if hover.row == title {
                hover.row = nil
            }
        }
        .padding(.horizontal, 5)
        .frame(width: state.width)
    }
}

// The system switch draws grey inside a menu, which never becomes the key window, so draw our own.
private struct MenuSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? Color.accentColor : Color.primary.opacity(0.15))
                .frame(width: 32, height: 18)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .padding(2)
                }
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
        }
        .buttonStyle(.plain)
    }
}

// The system slider draws grey inside a menu too, as if it were locked, so draw one that looks like it in the accent colour.
// Click or drag anywhere on it; the value snaps to the step.
private struct MenuSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    private let knob: CGFloat = 16

    var body: some View {
        GeometryReader { geometry in
            let usable = max(1, geometry.size.width - knob)
            let fraction = CGFloat(value - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.15))
                    .frame(height: 4)
                    .padding(.horizontal, knob / 2)
                Capsule()
                    .fill(Color(nsColor: .controlAccentColor))
                    .frame(width: usable * fraction, height: 4)
                    .offset(x: knob / 2)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                    .frame(width: knob, height: knob)
                    .offset(x: usable * fraction)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let position = min(1, max(0, (drag.location.x - knob / 2) / usable))
                let raw = Double(range.lowerBound) + Double(position) * Double(range.upperBound - range.lowerBound)
                let snapped = Int((raw / Double(step)).rounded()) * step
                // Every write re-applies the rule, so write only when the value actually moves.
                if snapped != value { value = snapped }
            })
        }
        .frame(height: 20)
    }
}

// Custom settings, shown right in the menu under the Custom row while Custom is selected.
// Each part is its own menu item: the hours are hidden as an item, so no view ever changes height.
private struct CustomScheduleMenuView: View {
    enum Part { case days, hours, conditions, battery, batteryLimit }

    let part: Part
    @AppStorage("customDays") private var days = Schedule.customDefault.days
    @AppStorage("customAllDay") private var allDay = Schedule.customDefault.allDay
    @AppStorage("customStart") private var start = Schedule.customDefault.start
    @AppStorage("customEnd") private var end = Schedule.customDefault.end
    @AppStorage("customWifi") private var wifi = Schedule.customDefault.wifi
    @AppStorage("customPower") private var power = Schedule.customDefault.power
    @AppStorage("customBattery") private var battery = Schedule.customDefault.battery
    @AppStorage("customBatteryLimit") private var batteryLimit = Schedule.customDefault.batteryLimit
    @ObservedObject private var state = MenuState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch part {
            case .days:
                // Fixed gaps from the text's edge: a wider menu doesn't spread the circles apart.
                HStack(spacing: 6) {
                    ForEach(Schedule.orderedWeekdays, id: \.self) { weekday in
                        dayButton(weekday)
                    }
                }
                .padding(.bottom, 2)
                switchRow(L("All day"), isOn: $allDay)
            case .hours:
                timeRow(L("From"), minutes: $start)
                timeRow(L("To"), minutes: $end)
            case .conditions:
                switchRow(L("Only on Wi-Fi or Ethernet"), isOn: $wifi)
                switchRow(L("Only on power adapter"), isOn: $power)
            case .battery:
                switchRow(String(format: L("Only with battery above %@"), Schedule.percent(batteryLimit)), isOn: $battery)
            case .batteryLimit:
                HStack(spacing: 8) {
                    Text(Schedule.percent(Schedule.batteryLimits.lowerBound))
                    MenuSlider(value: $batteryLimit, range: Schedule.batteryLimits, step: Schedule.batteryLimitStep)
                    Text(Schedule.percent(Schedule.batteryLimits.upperBound))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .accessibilityLabel(L("Battery limit"))
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 32)
        .padding(.trailing, 14)
        .padding(.vertical, 3)
        .frame(width: state.width)
    }

    private func dayButton(_ weekday: Int) -> some View {
        let bit = 1 << (weekday - 1)
        let isOn = days & bit != 0
        return Button {
            days ^= bit
        } label: {
            // A circle with the label centred. The menu is never the key window, so ask for the
            // system accent colour explicitly: it follows System Settings and doesn't go grey.
            Text(Schedule.dayName(weekday))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(isOn ? Color(nsColor: .controlAccentColor) : Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(MenuSwitchStyle())
        }
    }

    // Arrows instead of a time field: a menu doesn't pass keyboard input to text fields.
    private func timeRow(_ title: String, minutes: Binding<Int>) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Spacer()
            stepButton("chevron.left") { minutes.wrappedValue = (minutes.wrappedValue + 1410) % 1440 }
            Text(Schedule.time(minutes.wrappedValue))
                .monospacedDigit()
                .frame(width: 70)
            stepButton("chevron.right") { minutes.wrappedValue = (minutes.wrappedValue + 30) % 1440 }
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let sleepItem = NSMenuItem()
    private let awakeItem = NSMenuItem()
    private let customItem = NSMenuItem()
    private let customDaysItem = NSMenuItem()
    private let customHoursItem = NSMenuItem()
    private let customConditionsItem = NSMenuItem()
    private let customBatteryItem = NSMenuItem()
    private let customBatteryLimitItem = NSMenuItem()
    private let quitItem = NSMenuItem()
    private let daemonClient = DaemonClient()
    private var timer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var didPromptForDaemonApproval = false
    private var isTerminating = false
    private var isMenuOpen = false

    private var mode: Mode {
        get { UserDefaults.standard.string(forKey: "mode").flatMap(Mode.init) ?? .awake }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mode") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let hasShortcut = registerHotKey()
        let select: (Mode) -> () -> Void = { mode in
            { [weak self] in
                self?.mode = mode
                self?.apply(userInitiated: true)
            }
        }
        sleepItem.view = NSHostingView(rootView: MenuRow(
            mode: .sleep, title: L("Allow Sleep"), shortcut: hasShortcut ? "⌃⌥⌘S" : nil,
            subtitle: { L("macOS default") }, action: select(.sleep)
        ))
        awakeItem.view = NSHostingView(rootView: MenuRow(
            mode: .awake, title: L("Stay Awake"), subtitle: { Schedule.standard.summary }, action: select(.awake)
        ))
        // While By Rule is selected, the settings below show the rule instead of a subtitle.
        customItem.view = NSHostingView(rootView: MenuRow(
            mode: .custom, title: L("By Rule"),
            subtitle: { UserDefaults.standard.string(forKey: "mode") == Mode.custom.rawValue ? nil : Schedule.custom.summary },
            action: select(.custom)
        ))
        customDaysItem.view = NSHostingView(rootView: CustomScheduleMenuView(part: .days))
        customHoursItem.view = NSHostingView(rootView: CustomScheduleMenuView(part: .hours))
        customConditionsItem.view = NSHostingView(rootView: CustomScheduleMenuView(part: .conditions))
        customBatteryItem.view = NSHostingView(rootView: CustomScheduleMenuView(part: .battery))
        customBatteryLimitItem.view = NSHostingView(rootView: CustomScheduleMenuView(part: .batteryLimit))
        quitItem.view = NSHostingView(rootView: MenuRow(title: L("Quit"), shortcut: "⌘Q") { NSApp.terminate(nil) })

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(sleepItem)
        menu.addItem(awakeItem)
        menu.addItem(.separator())
        menu.addItem(customItem)
        menu.addItem(customDaysItem)
        menu.addItem(customHoursItem)
        menu.addItem(customConditionsItem)
        menu.addItem(customBatteryItem)
        menu.addItem(customBatteryLimitItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem.menu = menu

        registerLoginItem()
        registerDaemon()
        apply(userInitiated: false)
        // The network, power and the clock change on their own, so re-check them regularly.
        // Common modes: the menu stays open while a row is clicked, and in that tracking mode
        // a default-mode timer doesn't fire, so nothing would correct the icon until the menu closed.
        let timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.apply(userInitiated: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Mode and Custom settings take effect as soon as they change in the menu.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.apply(userInitiated: false)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isTerminating = true
        // The helper also allows sleep when this connection drops. Ask explicitly first.
        if SMAppService.daemon(plistName: SleepDaemon.plistName).status == .enabled {
            _ = daemonClient.setDisablesleep(false, waitUpTo: 3)
        }
        return .terminateNow
    }

    // Global ⌃⌥⌘S via Carbon: works from any app and needs no Accessibility permission.
    private func registerHotKey() -> Bool {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                delegate.toggleMode()
            }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)

        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_S),
            UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: OSType(0x534C_5450), id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return status == noErr
    }

    // CoreWLAN instead of NWPathMonitor(.wifi): with a VPN active the latter reports Wi-Fi as unavailable.
    private func isWifiConnected() -> Bool {
        guard let wifi = CWWiFiClient.shared().interface(), wifi.powerOn() else { return false }
        return wifi.wlanChannel() != nil
    }

    // A cable counts like Wi-Fi: an Ethernet port (built-in, adapter or dock) that has an IPv4 address.
    // An unplugged port has none.
    private func isEthernetConnected() -> Bool {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],
              let store = SCDynamicStoreCreate(nil, "Stay Awake" as CFString, nil, nil) else {
            return false
        }
        return interfaces.contains { interface in
            guard SCNetworkInterfaceGetInterfaceType(interface) as String? == kSCNetworkInterfaceTypeEthernet as String,
                  let name = SCNetworkInterfaceGetBSDName(interface) as String? else {
                return false
            }
            return SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(name)/IPv4" as CFString) != nil
        }
    }

    private func isNetworkConnected() -> Bool {
        isWifiConnected() || isEthernetConnected()
    }

    private func isOnPower() -> Bool {
        IOPSGetProvidingPowerSourceType(nil)?.takeRetainedValue() as String? == kIOPMACPowerKey
    }

    private func pauseReason() -> String? {
        let schedule: Schedule
        switch mode {
        case .sleep: return nil
        case .awake: schedule = .standard
        case .custom: schedule = .custom
        }
        return schedule.pauseReason(at: Date(), wifiConnected: isNetworkConnected, onPower: isOnPower, batteryLevel: batteryLevel)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        Hover.shared.row = nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        apply(userInitiated: false)
    }

    private func isSleepDisabled() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return DisablesleepCommand.sleepIsDisabled(in: String(decoding: data, as: UTF8.self))
    }

    // The shortcut only switches between Allow Sleep and Stay Awake; Custom is left to the menu.
    private func toggleMode() {
        mode = SleepPolicy.modeAfterHotkey(current: mode, sleepCurrentlyDisabled: isSleepDisabled())
        apply(userInitiated: true)
    }

    private func apply(userInitiated: Bool) {
        guard !isTerminating else { return }
        let reason = pauseReason()
        let disabled = mode != .sleep && reason == nil
        var actual = isSleepDisabled()
        var changed = false
        if disabled != actual {
            let service = SMAppService.daemon(plistName: SleepDaemon.plistName)
            if service.status != .enabled {
                // Not approved yet: don't block the menu on a helper that cannot be reached.
                // A helper macOS lost track of (e.g. after an update) is registered again, at most once a minute.
                if service.status != .requiresApproval,
                   HelperRegistration.mayRetry(lastAttempt: lastDaemonRegistrationAttempt, now: Date()) {
                    registerDaemon()
                }
                if userInitiated {
                    promptForDaemonApproval(force: true)
                }
            } else if daemonClient.setDisablesleep(disabled, waitUpTo: 3) {
                // The helper confirmed the change, so the icon follows it right away. Reading pmset
                // again here can still return the old value for a moment after the helper replies.
                actual = disabled
                changed = true
            } else {
                NSLog("Stay Awake: could not set disablesleep \(disabled ? 1 : 0)")
                if userInitiated {
                    promptForDaemonApproval(force: true)
                }
            }
        }
        refresh(pauseReason: reason, disabled: actual)
        if changed {
            // Check once against the system's own state, so the icon never keeps a wrong guess.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, !self.isTerminating else { return }
                self.refresh(pauseReason: self.pauseReason(), disabled: self.isSleepDisabled())
            }
        }
    }

    private func refresh(pauseReason: String?, disabled: Bool) {
        // The icon shows the selected option (Allow Sleep, Stay Awake or By Rule), even while the schedule is paused.
        let image = NSImage(named: MenuBarIcon.imageName(for: mode))
        image?.size = NSSize(width: MenuBarIcon.pointSize, height: MenuBarIcon.pointSize)
        image?.isTemplate = true
        image?.accessibilityDescription = mode == .sleep ? L("Sleep") : L("Awake")
        statusItem.button?.image = image
        // Dimmed while the selected mode lets the Mac sleep, the way macOS shows an inactive menu bar item.
        statusItem.button?.appearsDisabled = pauseReason != nil
        let pauseNote = pauseReason.map { String(format: L("Now Mac sleeps as usual: %@"), $0) }
        MenuState.shared.pauseNote = pauseNote
        // An open menu grows with its rows but never narrows, so while it is open the rows only widen.
        let width = menuWidth()
        MenuState.shared.width = isMenuOpen ? max(MenuState.shared.width, width) : width
        if let pauseNote {
            statusItem.button?.toolTip = pauseNote
        } else if disabled {
            statusItem.button?.toolTip = mode == .custom
                ? L("Mac stays awake by your rule, even with the lid closed")
                : L("Mac stays awake, even with the lid closed")
        } else {
            statusItem.button?.toolTip = L("Mac sleeps as usual")
        }

        customDaysItem.isHidden = mode != .custom
        customHoursItem.isHidden = mode != .custom || Schedule.custom.allDay
        customConditionsItem.isHidden = mode != .custom
        // On the power adapter only, the limit has nothing to guard; a Mac without a battery has no limit at all.
        customBatteryItem.isHidden = mode != .custom || Schedule.custom.power || !hasBattery
        customBatteryLimitItem.isHidden = customBatteryItem.isHidden || !Schedule.custom.battery
        resizeMenuViews()
        // SwiftUI redraws the rows on the next run loop pass, so measure again once it has.
        DispatchQueue.main.async { self.resizeMenuViews() }
    }

    // As wide as the longest subtitle or pause note the open menu can show, so they stay on one line.
    private func menuWidth() -> CGFloat {
        // Every mode's lines count, since the mode can be switched with the menu open.
        var lines = [L("macOS default"), Schedule.standard.summary, Schedule.custom.summary]
        lines += Schedule.Pause.allCases.map { String(format: L("Now Mac sleeps as usual: %@"), Schedule.text(for: $0)) }
        // Measured with SwiftUI, which draws them: NSString measures the same text a few points narrower.
        let longest = lines.map { NSHostingView(rootView: Text($0).font(.system(size: 11)).fixedSize()).fittingSize.width }.max() ?? 0
        return CGFloat(MenuLayout.width(forLongestLine: Double(longest)))
    }

    // Rows change height as their subtitle and pause note come and go; the open menu re-lays out to the new size.
    private func resizeMenuViews() {
        for item in [sleepItem, awakeItem, customItem, customDaysItem, customHoursItem, customConditionsItem, customBatteryItem, customBatteryLimitItem, quitItem] {
            guard let view = item.view else { continue }
            view.layoutSubtreeIfNeeded()
            let size = view.fittingSize
            guard view.frame.size != size else { continue }
            view.frame.size = size
            item.menu?.itemChanged(item)
        }
    }

    // The rule only works while the app runs, so it adds itself to the user session on every launch.
    // There is no menu switch: a person turns this off only in System Settings.
    private func registerLoginItem() {
        let path = Bundle.main.bundlePath
        // Re-register after a move or rename so the registration points at this copy, not a stale path.
        if UserDefaults.standard.string(forKey: "loginItemPath") != path {
            try? SMAppService.mainApp.unregister()
        }
        guard SMAppService.mainApp.status != .enabled else { return }
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(path, forKey: "loginItemPath")
        } catch {
            NSLog("Stay Awake: session registration failed: \(error.localizedDescription)")
        }
    }

    private var lastDaemonRegistrationAttempt: Date?

    private func helperStatus(_ service: SMAppService) -> HelperRegistrationStatus {
        switch service.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        case .notRegistered: return .notRegistered
        @unknown default: return .notRegistered
        }
    }

    /// Makes sure macOS knows this copy's helper. After an update the status can be .notFound even
    /// though the property list is in the bundle; that used to be only logged and the helper never ran.
    private func registerDaemon() {
        lastDaemonRegistrationAttempt = Date()
        let service = SMAppService.daemon(plistName: SleepDaemon.plistName)
        var registerFailed = false
        for _ in 0..<3 {
            switch HelperRegistration.step(for: helperStatus(service), registerFailed: registerFailed) {
            case .register:
                do {
                    try service.register()
                } catch {
                    registerFailed = true
                    NSLog("Stay Awake: helper registration failed (status \(service.status.rawValue)): \(error.localizedDescription)")
                }
            case .clearStaleRegistrationThenRegister:
                NSLog("Stay Awake: clearing a stale helper registration")
                try? service.unregister()
                do {
                    try service.register()
                    registerFailed = false
                } catch {
                    NSLog("Stay Awake: helper registration failed after clearing (status \(service.status.rawValue)): \(error.localizedDescription)")
                    return
                }
            case .askForApproval, .nothing:
                break
            }
            if helperStatus(service) == .enabled || helperStatus(service) == .requiresApproval { break }
        }
        NSLog("Stay Awake: helper status \(service.status.rawValue)")
        if service.status == .requiresApproval {
            promptForDaemonApproval(force: false)
        }
    }

    private func promptForDaemonApproval(force: Bool) {
        let service = SMAppService.daemon(plistName: SleepDaemon.plistName)
        guard service.status == .requiresApproval else { return }
        if didPromptForDaemonApproval && !force { return }
        didPromptForDaemonApproval = true
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        let alert = NSAlert()
        alert.messageText = L("Allow the Stay Awake helper")
        alert.informativeText = L("Stay Awake needs a one-time approval to run its helper in the background. In System Settings, allow Stay Awake under Login Items. Opening when you log in is already turned on by the app; the helper's approval is separate, and either one can be changed only in System Settings.")
        alert.addButton(withTitle: L("Open Login Items Settings"))
        alert.addButton(withTitle: L("Not Now"))
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

if CommandLine.arguments.contains(Uninstall.flag) {
    _ = NSApplication.shared
    Uninstall.run()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
