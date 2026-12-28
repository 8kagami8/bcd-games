// SPDX-License-Identifier: GPL-3.0-or-later

// The answers .NET tests for (ios_refusals.h) and IPv4 options on IPv6 sockets (ios_dualstack_opt.h), on the Mac's own sockets.
import Darwin
import Foundation
import MadeiraNtdll
import Testing

/// Runs `body` with an environment variable set. The suites below are serialized, and each variable is read by one suite only.
private func with(_ name: String, _ value: String, _ body: () -> Void) {
    setenv(name, value, 1)
    body()
    unsetenv(name)
}

@Suite(.serialized) struct RefusalTests {
    private let noMemory: UInt32 = 0xc000_0017, commit: UInt32 = 0x1000, reserve: UInt32 = 0x2000

    @Test func aReservationBelow4GBIsTaken() {
        #expect(low_reserve_taken(noMemory, 0x4000_0000, reserve) == 1)
        #expect(low_reserve_taken(noMemory, 0x1_0000, reserve | commit) == 1)
        with("MADEIRA_LOW_RESERVE_TAKEN", "0") { #expect(low_reserve_taken(noMemory, 0x4000_0000, reserve) == 0) }
    }

    @Test func everyOtherAnswerStays() {
        #expect(low_reserve_taken(noMemory, 0, reserve) == 0)
        #expect(low_reserve_taken(noMemory, 0x1_0000_0000, reserve) == 0)
        #expect(low_reserve_taken(noMemory, 0x4000_0000, commit) == 0)
        #expect(low_reserve_taken(0, 0x4000_0000, reserve) == 0)
        #expect(low_reserve_taken(0xc000_0018, 0x4000_0000, reserve) == 0)
    }

    @Test func onlyTheContextFlagIsRefused() {
        #expect(apc_context_refused(0x1_0000) == 1)
        #expect(apc_context_refused(0x1_0001) == 1)
        #expect(apc_context_refused(0) == 0)
        #expect(apc_context_refused(1) == 0)
        with("MADEIRA_APC_CONTEXT_REFUSE", "0") { #expect(apc_context_refused(0x1_0000) == 0) }
    }
}

/// The pull request workflow sets this: its macOS runs on a Linux kernel, whose IPv6 sockets take IPv4 options, so there is no
/// refusal to test. On a Mac these tests always run.
private let refusesIPv4Options = ProcessInfo.processInfo.environment["BCD_TEST_LINUX_SOCKETS"] != "1"

@Suite(.serialized) struct DualStackOptionTests {
    private func withSocket(_ family: Int32, _ body: (Int32) -> Void) {
        let fd = socket(family, SOCK_DGRAM, 0)
        #expect(fd >= 0)
        body(fd)
        close(fd)
    }

    private func ipv6(_ fd: Int32, _ option: Int32) -> Int32 {
        var value: Int32 = -2, size = socklen_t(4)
        getsockopt(fd, IPPROTO_IPV6, option, &value, &size)
        return value
    }

    @Test(.enabled(if: refusesIPv4Options, "Linux sockets take the option"))
    func anIPv4OptionReachesItsIPv6Option() {
        withSocket(AF_INET6) { fd in
            var value: Int32 = 99, read: Int32 = 0
            #expect(setsockopt(fd, IPPROTO_IP, IP_TTL, &value, 4) == -1, "the host itself refuses it")
            #expect(host_set_option(fd, IP_TTL, &value, 4) == 0)
            #expect(ipv6(fd, IPV6_UNICAST_HOPS) == 99)
            #expect(host_get_option(fd, IP_TTL, &read) == 0 && read == 99)
            var byte: UInt8 = 7
            #expect(host_set_option(fd, IP_MULTICAST_TTL, &byte, 1) == 0)
            #expect(ipv6(fd, IPV6_MULTICAST_HOPS) == 7)
            value = 0
            #expect(host_set_option(fd, IP_MULTICAST_LOOP, &value, 4) == 0)
            #expect(ipv6(fd, IPV6_MULTICAST_LOOP) == 0)
            value = 1
            #expect(host_set_option(fd, IP_DONTFRAG, &value, 4) == 0)
            #expect(ipv6(fd, 62 /* IPV6_DONTFRAG, hidden from Swift */) == 1)
        }
    }

    @Test(.enabled(if: refusesIPv4Options, "Linux sockets take the option"))
    func otherRefusalsStay() {
        withSocket(AF_INET6) { fd in
            var value: Int32 = 9
            #expect(host_set_option(fd, IP_TOS, &value, 4) == -1)
            with("MADEIRA_DUALSTACK_IPV4", "0") {
                #expect(host_set_option(fd, IP_TTL, &value, 4) == -1)
                #expect(errno == EINVAL)
            }
        }
    }

    @Test func anIPv4SocketIsUntouched() {
        withSocket(AF_INET) { fd in
            var value: Int32 = 9, read: Int32 = 0
            #expect(host_set_option(fd, IP_TTL, &value, 4) == 0)
            #expect(host_get_option(fd, IP_TTL, &read) == 0 && read == 9)
        }
    }
}
