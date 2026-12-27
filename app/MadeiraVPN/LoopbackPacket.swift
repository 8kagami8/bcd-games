// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

import Foundation

/// The addresses of BCD's VPN and what it does with a packet. The tunnel's interface has `device`; a
/// packet this device sends to `peer` comes back to it with the two addresses swapped, so a connection to
/// `peer` reaches this device's own services (lockdownd, remotepairingdeviced) as if from another computer.
enum LoopbackPacket {
    static let device = "10.7.1.1"
    static let peer = "10.7.0.1"
    private static let deviceBytes: [UInt8] = [10, 7, 1, 1]
    private static let peerBytes: [UInt8] = [10, 7, 0, 1]

    /// The packet to hand back, or nil for one that is not IPv4 from `device` to `peer`. The IPv4, TCP and
    /// UDP checksums are sums over both addresses, so a swap leaves them right.
    static func reflected(_ packet: Data) -> Data? {
        var bytes = [UInt8](packet)
        guard bytes.count >= 20, bytes[0] >> 4 == 4,
              Array(bytes[12..<16]) == deviceBytes, Array(bytes[16..<20]) == peerBytes else { return nil }
        bytes.replaceSubrange(12..<16, with: peerBytes)
        bytes.replaceSubrange(16..<20, with: deviceBytes)
        return Data(bytes)
    }
}
