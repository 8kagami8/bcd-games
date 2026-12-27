// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

import Foundation
import NetworkExtension

/// BCD's VPN: it carries only this device's traffic to itself (LoopbackPacket), for the JIT helper.
/// app/Madeira/JITNetwork.swift connects it to turn JIT on and disconnects it afterwards.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: LoopbackPacket.peer)
        let ipv4 = NEIPv4Settings(addresses: [LoopbackPacket.device], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: LoopbackPacket.peer, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500
        setTunnelNetworkSettings(settings) { [weak self] error in
            if error == nil { self?.reflect() }
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    private func reflect() {
        packetFlow.readPackets { [weak self] packets, _ in
            guard let self else { return }
            let back = packets.compactMap(LoopbackPacket.reflected)
            if !back.isEmpty {
                packetFlow.writePackets(back, withProtocols: Array(repeating: NSNumber(value: AF_INET), count: back.count))
            }
            reflect()
        }
    }
}
