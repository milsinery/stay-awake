import Foundation

/// Turns Wi-Fi off the moment the VPN goes down, so the Mac never stays on Wi-Fi without it.
/// Only a drop counts: with no VPN yet Wi-Fi has to stay on, or the VPN could never connect.
public struct VPNWifiLock: Equatable {
    /// Store keys of interfaces that have an IPv4 address, e.g. `State:/Network/Interface/utun4/IPv4`.
    public static let ipv4KeyPattern = "State:/Network/Interface/[^/]+/IPv4"

    public private(set) var vpnWasUp = false

    public init() {}

    /// `State:/Network/Interface/utun4/IPv4` is `utun4`.
    public static func interface(fromKey key: String) -> String? {
        let parts = key.split(separator: "/")
        guard parts.count == 5, parts[0] == "State:", parts[1] == "Network", parts[2] == "Interface", parts[4] == "IPv4" else {
            return nil
        }
        return String(parts[3])
    }

    /// A VPN is a tunnel with an IPv4 address: utun for OpenVPN, WireGuard and most clients,
    /// ipsec for the built-in IKEv2, ppp for L2TP. macOS keeps utun0–utun3 for its own services, without IPv4.
    public static func vpnIsUp(interfacesWithIPv4: [String]) -> Bool {
        interfacesWithIPv4.contains { name in
            ["utun", "ipsec", "ppp"].contains { name.hasPrefix($0) }
        }
    }

    /// True when Wi-Fi has to go off now. The VPN is tracked while the switch is off too,
    /// so turning it on with the VPN already up still catches the next drop.
    public mutating func update(vpnUp: Bool, enabled: Bool) -> Bool {
        defer { vpnWasUp = vpnUp }
        return enabled && vpnWasUp && !vpnUp
    }
}
