import Foundation

/// What the app knows about the helper's registration with macOS (mirrors SMAppService.Status).
public enum HelperRegistrationStatus: Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
}

/// What the app should do about it. After an update macOS can report `.notFound` for a helper
/// whose property list is in the bundle (the old registration no longer matches the new copy),
/// so `.notFound` is treated like "not registered": register it again, and if that is refused,
/// clear the stale registration first and register once more.
public enum HelperRegistrationStep: Equatable {
    case register
    case clearStaleRegistrationThenRegister
    case askForApproval
    case nothing
}

public enum HelperRegistration {
    /// - Parameter registerFailed: true when a plain register() call has already been refused this launch.
    public static func step(for status: HelperRegistrationStatus, registerFailed: Bool = false) -> HelperRegistrationStep {
        switch status {
        case .enabled:
            return .nothing
        case .requiresApproval:
            return .askForApproval
        case .notRegistered:
            return registerFailed ? .nothing : .register
        case .notFound:
            return registerFailed ? .clearStaleRegistrationThenRegister : .register
        }
    }

    /// The helper is retried while the mode wants a change it cannot make, but not on every 10 s tick.
    public static func mayRetry(lastAttempt: Date?, now: Date, minimumInterval: TimeInterval = 60) -> Bool {
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= minimumInterval
    }
}
