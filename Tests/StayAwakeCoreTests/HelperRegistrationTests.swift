import XCTest
@testable import StayAwakeCore

final class HelperRegistrationTests: XCTestCase {
    func testEnabledHelperNeedsNothing() {
        XCTAssertEqual(HelperRegistration.step(for: .enabled), .nothing)
    }

    func testNotFoundAfterAnUpdateIsRegisteredAgainInsteadOfIgnored() {
        // Regression: 1.1 only logged "property list not found" and never registered, so the helper
        // never ran and the menu-bar icon stayed on the moon.
        XCTAssertEqual(HelperRegistration.step(for: .notFound), .register)
    }

    func testNotFoundThatRegisterRefusesClearsTheStaleRegistration() {
        XCTAssertEqual(HelperRegistration.step(for: .notFound, registerFailed: true), .clearStaleRegistrationThenRegister)
    }

    func testNotRegisteredIsRegisteredOnce() {
        XCTAssertEqual(HelperRegistration.step(for: .notRegistered), .register)
        XCTAssertEqual(HelperRegistration.step(for: .notRegistered, registerFailed: true), .nothing)
    }

    func testRequiresApprovalAsksTheUser() {
        XCTAssertEqual(HelperRegistration.step(for: .requiresApproval), .askForApproval)
    }

    func testRetryIsThrottled() {
        let now = Date()
        XCTAssertTrue(HelperRegistration.mayRetry(lastAttempt: nil, now: now))
        XCTAssertFalse(HelperRegistration.mayRetry(lastAttempt: now.addingTimeInterval(-10), now: now))
        XCTAssertTrue(HelperRegistration.mayRetry(lastAttempt: now.addingTimeInterval(-61), now: now))
    }
}
