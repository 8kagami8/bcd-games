// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

import Foundation
import Testing
@testable import MadeiraCore

struct LoopbackPacketTests {
    /// An IPv4 header with a valid checksum, and a payload.
    private func packet(from source: [UInt8], to destination: [UInt8]) -> Data {
        var header: [UInt8] = [0x45, 0, 0, 24, 0x12, 0x34, 0x40, 0, 64, 6, 0, 0] + source + destination
        let sum = checksum(header)
        header[10] = UInt8(sum >> 8)
        header[11] = UInt8(sum & 0xff)
        return Data(header + [1, 2, 3, 4])
    }

    private func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum = stride(from: 0, to: bytes.count, by: 2).reduce(UInt32(0)) { $0 + UInt32(bytes[$1]) << 8 + UInt32(bytes[$1 + 1]) }
        while sum > 0xffff { sum = sum & 0xffff + sum >> 16 }
        return ~UInt16(sum)
    }

    @Test func aPacketToThePeerComesBackFromIt() throws {
        let sent = packet(from: [10, 7, 1, 1], to: [10, 7, 0, 1])
        let back = [UInt8](try #require(LoopbackPacket.reflected(sent)))
        #expect(Array(back[12..<16]) == [10, 7, 0, 1])
        #expect(Array(back[16..<20]) == [10, 7, 1, 1])
        #expect(checksum(Array(back[0..<20])) == 0)
        #expect(Array(back[20...]) == [1, 2, 3, 4])
    }

    @Test func otherPacketsAreDropped() {
        #expect(LoopbackPacket.reflected(packet(from: [10, 7, 1, 1], to: [8, 8, 8, 8])) == nil)
        #expect(LoopbackPacket.reflected(packet(from: [10, 7, 0, 1], to: [10, 7, 1, 1])) == nil)
        #expect(LoopbackPacket.reflected(Data([0x60] + [UInt8](repeating: 0, count: 39))) == nil)
        #expect(LoopbackPacket.reflected(Data([0x45, 0])) == nil)
    }
}
