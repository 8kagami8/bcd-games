// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The log-only fault reports of build/ntdll-unix, run against memory made for them (Sources/MadeiraFaultDiag). A report that
// prints to stderr runs in a process of its own: each has a limit per process and reads its switch once.
import Foundation
import MadeiraFaultDiag
import Testing

private func text(_ result: ExitTest.Result) -> String { String(decoding: result.standardErrorContent, as: UTF8.self) }

private func count(_ part: String, in text: String) -> Int { text.components(separatedBy: part).count - 1 }

struct FaultPeekTests {
    private struct Item: Equatable, CustomStringConvertible {
        var rva: UInt64, length: UInt32
        var description: String { String(rva, radix: 16) + ":\(length)" }
    }

    private func parse(_ list: String) -> [Item] {
        var rva = [UInt64](repeating: 0, count: 8), length = [UInt32](repeating: 0, count: 8)
        let n = Int(fault_diag_peek_parse(list, &rva, &length, 8))
        return (0..<n).map { Item(rva: rva[$0], length: length[$0]) }
    }

    @Test func aListOfAddressesAndLengths() {
        #expect(parse("0x1429b00:128,0x2714a0:64,0x204500:48,0x1b4ab68:16,0x1b4f300:16").map(\.description)
                == ["1429b00:128", "2714a0:64", "204500:48", "1b4ab68:16", "1b4f300:16"])
        #expect(parse("1429b00:128").map(\.description) == ["1429b00:128"])
        #expect(parse("1:1,2:256").map(\.description) == ["1:1", "2:256"])
    }

    @Test(arguments: ["", "1:257", "1:0", "zz:1"]) func aBadItemGivesNothing(list: String) {
        #expect(parse(list).isEmpty)
    }

    @Test(arguments: ["1:2,", "1:2,3"]) func theListStopsAtABadItem(list: String) {
        #expect(parse(list).map(\.description) == ["1:2"])
    }

    @Test func atMostEightItems() {
        #expect(parse("1:1,2:2,3:3,4:4,5:5,6:6,7:7,8:8,9:9").last?.description == "8:8")
    }
}

struct SpinCodeTests {
    @Test func theSpinIsNamedAndItsJumpsFollowedThroughTheImports() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_spin(3, 1, 1) })
        #expect(log.contains(#/\[spin-code\] the thread spins at guest 0x00401000 \(game\.exe\+0x1000\), window 0x[0-9a-f]+0{8}, 3 modules in the PEB32 list/#))
        #expect(log.contains("0x00401000 (the bucket, the spin is inside it): ff 25 00 23 00 01"))
        #expect(log.contains("[spin-code]   hop 0: slot 0x01002300 (winmm.asi+0x2300, import kernel32.dll!Sleep) holds 0x01000500 (winmm.asi+0x500)"))
        #expect(log.contains("[spin-code]   hop 1: slot 0x01002304 (winmm.asi+0x2304, import kernel32.dll!GetTickCount) holds 0x02000100 (kernel32.dll+0x100)"))
        #expect(log.contains("hop 2: no jmp/call [abs32] or push [abs32]; ret in these bytes: the chain ends"))
        #expect(count("the thread spins at guest", in: log) == 2, "two reports a process")
    }

    @Test func a64BitThreadPrintsNothing() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_spin(1, 0, 1) })
        #expect(!log.contains("[spin-code]"))
    }

    @Test func withoutTheKeyNothingIsPrinted() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_spin(1, 1, 0) })
        #expect(!log.contains("[spin-code]"))
    }
}

struct X86FaultTests {
    @Test func thePageTheAllocationAndASecondReadOfARegistersObject() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_page() })
        #expect(log.contains(#/page state of ESI=0x00300004: host region 0x[0-9a-f]+\+0x[0-9a-f]+ prot=rw- max=rw[x-] share_mode=\d+ pages_resident=\d+/#))
        #expect(log.contains("page state of the fault address=0x03ff0000"))
        #expect(log.contains("allocation start 0x00300000 of ESI=0x00300004 (64 KB block, in the first page)"))
        #expect(log.contains("re-read after 50 ms of ESI=0x300000: CHANGED: +0x04 db82238 -> 0"))
        #expect(log.contains("re-read after 50 ms of EDI=0x310000: unchanged"))
    }
}

struct X64FaultTests {
    @Test func theAccessTheCodeTheRegistersAndTheObjects() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_x64(0, 1, 0) })
        #expect(log.contains(#/\[x64-fault\] #1 a 64-bit guest faulted at address 0x8 at RIP 0x[0-9a-f]+ \(game\.exe\+0x1000\) \[exact RIP from FEX's block table\]; RAX=0x0 RCX=0x[0-9a-f]+ /#))
        #expect(log.contains("R15=0x0"))
        #expect(log.contains("registers that point into a module: RCX=0x"))
        #expect(log.contains("game.exe+0x2000"))
        #expect(log.contains("fault address minus each register (mod 2^64): -RAX=0x8 "))
        #expect(log.contains("image game.exe: base 0x"))
        #expect(log.contains("Machine 0x8664 NumberOfSections 2 TimeDateStamp 0x5f5e1000 SizeOfImage 0x100000 CheckSum 0xabcdef01"))
        #expect(log.contains("section .text    rva 0x00001000 vsize 0x00080000 chars 0x60000020 <- RIP"))
        #expect(log.contains("section .data    rva 0x00090000 vsize 0x00001000 chars 0xc0000040\n"))
        #expect(log.contains("[RBX=0x"))
        #expect(log.contains("(game.exe+0x1234)"))
        #expect(log.contains("second level: [RBX=0x"))
        #expect(log.contains("-> 0000000000001111 0000000000002222 0000000000003333 0000000000004444"))
        #expect(log.contains("end of report #1"))
        #expect(count("[x64-fault] #", in: log) == 1, "the same fault delivered again is not reported again")
    }

    @Test func a32BitProcessPrintsNothing() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_x64(1, 1, 0) })
        #expect(!log.contains("[x64-fault]"))
    }

    @Test func withoutTheKeyNothingIsPrinted() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_x64(0, 0, 0) })
        #expect(!log.contains("[x64-fault]"))
    }

    @Test func aFaultOnAReadablePagePrintsNothing() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_x64(0, 1, 1) })
        #expect(!log.contains("[x64-fault]"))
    }
}

struct NoExecAliasTests {
    @Test func codeInTheJITViewsAndZerosInTheGuestViewDiffer() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_alias(1) })
        #expect(log.contains(#/\[noexec-who\] alias: the RIP's 16 KB page is in a live anonymous JIT alias; guest view 0x[0-9a-f]+ nonzero=0 /#))
        #expect(log.contains(#/rw view 0x[0-9a-f]+ nonzero=16384 /#))
        #expect(log.contains(#/rx view 0x[0-9a-f]+ nonzero=16384 /#))
        #expect(log.contains("the views DIFFER (an aliasing fault of BCD's, not the program's)"))
    }

    @Test func zerosInEveryViewAgree() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_alias(0) })
        #expect(count("nonzero=0 hash=", in: log) == 3)
        #expect(log.contains("the views agree (what is zero is zero in all of them: the program's JIT never wrote it)"))
    }
}

struct TermCodeTests {
    @Test func rowsOfCodeAndTheUnreadableOnes() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { fault_diag_rows() })
        #expect(count("[term-code] at EIP ", in: log) == 2)
        #expect(count("[term-code] ret ", in: log) == 7 + 2)
        #expect(log.contains("[term-code] at EIP +0: 00 01 02 03 04 05 06 07 08 09 0a 0b 0c 0d 0e 0f 10 11 12 13 14 15 16 17 18 19 1a 1b 1c 1d 1e 1f"))
        #expect(log.contains("[term-code] ret -192: "))
        #expect(log.contains("[term-code] ret +0: ??\n"), "a row that runs into the hole is unreadable as a whole")
    }
}

struct FreedThreadTests {
    private func find(_ address: UInt64) -> String? {
        var out = [CChar](repeating: 0, count: 400)
        return fault_diag_ring_find(address, 12_000, &out, out.count) == 1 ? String(cString: out) : nil
    }

    /// 18 frees in 16 slots: slot 1 holds the newest, slot 0 the one before.
    @Test func anAddressNamesTheThreadWhoseMemoryItWas() {
        fault_diag_ring_fill(18, 10_000)
        #expect(find(0x7011_3944) == "kernel stack (the pthread_t is at its top) of tid=00e4, freed 2000 ms ago by the exit of tid=00d0 "
                + "(TEB 0x70100000, kernel stack 0x70110000..0x70114000, stack 0x70140000..0x70180000; entry 0 of the last 16)")
        #expect(find(0x7004_0010)?.hasPrefix("stack of tid=00e0, freed 2000 ms ago") == true)
        #expect(find(0x7000_0100)?.hasPrefix("TEB block of tid=00e0") == true)
        #expect(find(0x7000_1fff)?.hasPrefix("TEB block of tid=00e0") == true)
        #expect(find(0x1234_5678) == nil)
        #expect(find(0x9) == nil)
    }
}

/// A 64-bit program that cut an address on its own stack to 32 bits (Gal*Gun: Double Peace's ApexFramework_x64.dll).
struct StackNarrowTests {
    private static let reservation: UInt64 = 0x70_3b7b_0000, base: UInt64 = 0x70_3bfb_0000

    private func real(_ address: UInt64, _ length: UInt64 = 1, _ reservation: UInt64 = Self.reservation, _ base: UInt64 = Self.base) -> UInt64 {
        fault_diag_stack_real(address, length, reservation, base)
    }

    @Test func anAddressInsideTheStackGetsItsUpperHalfBack() {
        #expect(real(0x3bfa_f290) == 0x70_3bfa_f290)
        #expect(real(0x3bfa_f290, 8) == 0x70_3bfa_f290)
        #expect(real(0x3b7b_0000) == Self.reservation, "the first byte")
        #expect(real(0x3bfa_ffff) == Self.base - 1, "the last byte")
    }

    @Test func anAccessThatIsNotInsideTheStack() {
        #expect(real(0x3b7a_ffff) == 0, "one byte below")
        #expect(real(0x3bfb_0000) == 0, "one byte above")
        #expect(real(0x3bfa_fff8, 16) == 0, "it runs off the end")
        #expect(real(0x3bfa_f290, 0) == 0, "it is empty")
        #expect(real(0x7b_3bfa_f290) == 0, "the address is above 4 GB")
    }

    @Test func aStackWithoutALowForm() {
        #expect(real(0x1_0000, 1, 0x8000, 0x81_0000) == 0, "below 4 GB already")
        #expect(real(0xfff8_0000, 1, 0x70_fff0_0000, 0x71_0010_0000) == 0, "across a 4 GB line")
        #expect(real(0x3bfa_f290, 1, Self.base, Self.base) == 0, "empty")
    }

    @Test func theReportNamesTheStackAtMostFourTimes() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            fault_diag_stack(6, 1, 0, 0x3bfa_f290, 0x70_3b7b_0000, 0x70_3bfb_0000)
        })
        #expect(count("fault 0x3bfaf290 is the low 32 bits of this thread's own stack [0x703b7b0000,0x703bfb0000) (real 0x703bfaf290)", in: log) == 4)
    }

    @Test func anotherFaultPrintsNothing() async throws {
        let log = text(try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            fault_diag_stack(1, 0, 0, 0x3bfa_f290, 0x70_3b7b_0000, 0x70_3bfb_0000)   // not a bad access
            fault_diag_stack(1, 1, 1, 0x3bfa_f290, 0x70_3b7b_0000, 0x70_3bfb_0000)   // a 32-bit process
            fault_diag_stack(1, 1, 0, 0x3b7a_ffff, 0x70_3b7b_0000, 0x70_3bfb_0000)   // not on the stack
        })
        #expect(!log.contains("[stack-narrow]"))
    }
}
