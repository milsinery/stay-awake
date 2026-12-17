import XCTest
@testable import StayAwakeCore

final class VPNWifiLockTests: XCTestCase {
    func testInterfaceNameComesFromTheStoreKey() {
        XCTAssertEqual(VPNWifiLock.interface(fromKey: "State:/Network/Interface/utun4/IPv4"), "utun4")
        XCTAssertEqual(VPNWifiLock.interface(fromKey: "State:/Network/Interface/en0/IPv4"), "en0")
        XCTAssertNil(VPNWifiLock.interface(fromKey: "State:/Network/Interface/utun4/IPv6"))
        XCTAssertNil(VPNWifiLock.interface(fromKey: "State:/Network/Global/IPv4"))
    }

    func testOnlyATunnelWithIPv4IsAVPN() {
        // Pritunl (OpenVPN) on a MacBook: Wi-Fi plus utun4 with an address.
        XCTAssertTrue(VPNWifiLock.vpnIsUp(interfacesWithIPv4: ["en0", "utun4"]))
        XCTAssertTrue(VPNWifiLock.vpnIsUp(interfacesWithIPv4: ["en0", "ipsec0"]))
        XCTAssertTrue(VPNWifiLock.vpnIsUp(interfacesWithIPv4: ["en0", "ppp0"]))
        // utun0–utun3 belong to macOS and have no IPv4, so they never show up in this list.
        XCTAssertFalse(VPNWifiLock.vpnIsUp(interfacesWithIPv4: ["en0"]))
        XCTAssertFalse(VPNWifiLock.vpnIsUp(interfacesWithIPv4: []))
    }

    func testADropTurnsWifiOffAtOnce() {
        var lock = VPNWifiLock()
        XCTAssertFalse(lock.update(vpnUp: true, enabled: true))
        XCTAssertTrue(lock.update(vpnUp: false, enabled: true))
        // Wi-Fi going off changes the network again; the VPN is still down, so nothing more happens.
        XCTAssertFalse(lock.update(vpnUp: false, enabled: true))
    }

    func testNoVPNYetLeavesWifiOnSoTheVPNCanConnect() {
        var lock = VPNWifiLock()
        XCTAssertFalse(lock.update(vpnUp: false, enabled: true))
        XCTAssertFalse(lock.update(vpnUp: false, enabled: true))
        XCTAssertFalse(lock.vpnWasUp)
    }

    func testSwitchOffNeverTurnsWifiOff() {
        var lock = VPNWifiLock()
        XCTAssertFalse(lock.update(vpnUp: true, enabled: false))
        XCTAssertFalse(lock.update(vpnUp: false, enabled: false))
    }

    func testSwitchTurnedOnWhileTheVPNIsUpCatchesTheNextDrop() {
        var lock = VPNWifiLock()
        XCTAssertFalse(lock.update(vpnUp: true, enabled: false))
        XCTAssertFalse(lock.update(vpnUp: true, enabled: true))
        XCTAssertTrue(lock.update(vpnUp: false, enabled: true))
    }

    func testEveryDropCountsAfterTheVPNReconnects() {
        var lock = VPNWifiLock()
        _ = lock.update(vpnUp: true, enabled: true)
        XCTAssertTrue(lock.update(vpnUp: false, enabled: true))
        XCTAssertFalse(lock.update(vpnUp: true, enabled: true))
        XCTAssertTrue(lock.update(vpnUp: false, enabled: true))
    }
}
