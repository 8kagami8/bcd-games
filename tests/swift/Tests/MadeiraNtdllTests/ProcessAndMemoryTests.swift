// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// How a process's end is reported, the memory a program is told of, and two switches of the address map (Sources/MadeiraNtdll).
// A switch is read once a process, so each of its values runs in a process of its own.
import Foundation
import MadeiraNtdll
import Testing

/// Wine's stub status 0x80000100 ("unimplemented function ... aborting") reached the app as a plain 1, and the Dock watch kept the
/// session open on a dead desktop (the Resident Evil Requiem demo).
struct ExitCodeTests {
    @Test(arguments: [0x8000_0100, 0xc000_0005, 0xc000_0100] as [UInt32]) func anErrorStatusStaysWhole(status: UInt32) {
        #expect(exit_code(Int32(bitPattern: status)) == Int32(bitPattern: status))
    }

    @Test(arguments: [(0, 0), (1, 1), (0x100, 1), (0x4000, 1), (0x101, 0x101)] as [(Int32, Int32)])
    func anotherStatusIsNeverCutToZero(status: Int32, code: Int32) {
        #expect(exit_code(status) == code)
        #expect(exit_code_not_ios(status) == code)
    }

    @Test func withoutWineIOSAnErrorStatusIsCutToo() {
        #expect(exit_code_not_ios(Int32(bitPattern: 0x8000_0100)) == 1)
        #expect(exit_code_not_ios(Int32(bitPattern: 0xc000_0005)) == Int32(bitPattern: 0xc000_0005))
    }
}

/// A process the storm breaker ends while it is inside ExitProcess ends with the status it chose, not c0000005 (Marvel's Spider-Man
/// Remastered, Palworld).
struct ExitingStatusTests {
    private final class Table {
        private let table = exiting_table_new()
        deinit { exiting_table_free(table) }

        func record(_ peb: UInt, _ code: Int32) { exiting_record(table, peb, code) }
        func status(_ peb: UInt) -> Int32? {
            var code: Int32 = -1
            return exiting_find(table, peb, &code) == 1 ? code : nil
        }
    }

    @Test func aRecordedProcessIsFoundWithItsStatus() {
        let table = Table(), failed = Int32(bitPattern: 0xdead_c0de)
        #expect(table.status(0x1000) == nil)
        table.record(0x1000, 0)
        table.record(0x2000, failed)
        #expect(table.status(0x1000) == 0)
        #expect(table.status(0x2000) == failed)
        #expect(table.status(0x3000) == nil)
        #expect(table.status(0) == nil, "a thread without a PEB, though six slots are empty")
    }

    @Test func theNinthProcessTakesTheOldestOnesPlace() {
        let table = Table()
        for n in 1...9 { table.record(UInt(n) * 0x1000, Int32(n)) }
        #expect(table.status(0x1000) == nil)
        for n in 2...9 { #expect(table.status(UInt(n) * 0x1000) == Int32(n)) }
    }
}

/// totalphys-cap: RDR2 reserves 7/8 of the memory it is told of in one block, which no address map has room for at a 16 GB iPad's
/// 15,389 MB. Unlike totalphys, the cap never raises a report.
struct TotalPhysCapTests {
    private static let reports: [UInt64] = [3072, 4095, 6143, 7455, 8191, 8192, 11980, 15389, 15416]

    /// The report in MB, with 4 KB pages.
    private func capped(_ report: UInt64, _ cap: Int64) -> UInt64 { (totalphys_cap((report << 20) / 4096, cap, 4096) * 4096) >> 20 }

    @Test(arguments: reports, [0, -5] as [Int64]) func noCap(report: UInt64, cap: Int64) {
        #expect(capped(report, cap) == report)
    }

    @Test(arguments: reports, [4096, 8191, 12000] as [Int64]) func aCapOnlyLowers(report: UInt64, cap: Int64) {
        #expect(capped(report, cap) == min(report, UInt64(cap)))
    }
}

/// env.MADEIRA_VA_PRESSURE_GAP_OK: a scan that succeeded after grinding through the hole iOS refuses below the app image is not pressure
/// (Ratchet & Clank: Rift Apart: 2.9 GB more anonymous memory when it counted as such).
struct VaPressureTests {
    @Test func onlyASuccessfulScanFirstRefusedBelowTheBandIsSkipped() async {
        await #expect(processExitsWith: .success) {
            let found: UInt = 0x70_4000_0000, hole: UInt = 0x1_0000_0000
            setenv("MADEIRA_VA_PRESSURE_GAP_OK", "1", 1)
            #expect(va_pressure_low_hole(found, hole, ENOMEM) == 1)
            #expect(va_pressure_low_hole(found, 0x6f_ffff_ffff, ENOMEM) == 1, "the last byte below the band")
            #expect(va_pressure_low_hole(0, hole, ENOMEM) == 0, "the scan failed")
            #expect(va_pressure_low_hole(found, 0, ENOMEM) == 0, "nothing was refused")
            #expect(va_pressure_low_hole(found, hole, EEXIST) == 0, "the address was occupied")
            #expect(va_pressure_low_hole(found, 0x70_0000_0000, ENOMEM) == 0, "the band's first byte")
            #expect(va_pressure_low_hole(found, 0x73_ffdf_0000, ENOMEM) == 0, "inside the band")
            #expect(va_pressure_low_hole(found, 0x73_ffdf_0000, EEXIST) == 0, "occupied, inside the band")
        }
    }

    @Test func atMostEightLines() async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            setenv("MADEIRA_VA_PRESSURE_GAP_OK", "1", 1)
            for _ in 0..<20 { #expect(va_pressure_low_hole(0x70_4000_0000, 0x1_0000_0000, ENOMEM) == 1) }
        }
        #expect(String(decoding: result.standardErrorContent, as: UTF8.self).components(separatedBy: "[va-pressure]").count - 1 == 8)
    }

    @Test(arguments: [nil, "", "0", "yes"]) func off(value: String?) async {
        await #expect(processExitsWith: .success) { [value] in
            if let value { setenv("MADEIRA_VA_PRESSURE_GAP_OK", value, 1) } else { unsetenv("MADEIRA_VA_PRESSURE_GAP_OK") }
            #expect(va_pressure_low_hole(0x70_4000_0000, 0x1_0000_0000, ENOMEM) == 0)
        }
    }
}

/// env.MADEIRA_WOW_UNITY_PLAIN: a 32-bit Unity game's own Mono counts as Mono for plain RWX memory (From the Darkness ran at 2 FPS with
/// 92,000 emulated stores a second).
struct WowMonoTests {
    private func named(_ path: String, _ name: String) -> Bool {
        let units = Array(path.utf16)
        return image_path_named(units, units.count, name) == 1
    }

    @Test(arguments: [(#"\??\C:\Games\From The Darkness\MonoBleedingEdge\EmbedRuntime\MONO-2.0-BDWGC.DLL"#, "mono-2.0-bdwgc.dll"),
                      ("C:/x/mono.dll", "mono.dll"), ("mono.dll", "mono.dll"),
                      (#"C:\windows\mono\libmono-2.0-x86.dll"#, "libmono-2.0-x86.dll")])
    func theLastPartOfThePathInAnyCase(path: String, name: String) {
        #expect(named(path, name))
    }

    @Test(arguments: [#"C:\x\notmono.dll"#, #"C:\x\mono.dl"#, #"C:\mono.dll\x"#, "dll", ""]) func anotherName(path: String) {
        #expect(!named(path, "mono.dll"))
    }

    @Test func anImageWithoutAName() {
        #expect(image_path_named(nil, 0, "mono.dll") == 0)
    }

    @Test(arguments: [(nil, 0), ("", 0), ("0", 0), ("2", 0), ("11", 0), ("1", 1)] as [(String?, Int32)])
    func onlyOneTurnsItOnAndItIsReadOnce(value: String?, on: Int32) async {
        await #expect(processExitsWith: .success) { [value, on] in
            if let value { setenv("MADEIRA_WOW_UNITY_PLAIN", value, 1) } else { unsetenv("MADEIRA_WOW_UNITY_PLAIN") }
            #expect(wow_unity_plain() == on)
            setenv("MADEIRA_WOW_UNITY_PLAIN", on == 1 ? "0" : "1", 1)
            #expect(wow_unity_plain() == on)
        }
    }
}

/// env.MADEIRA_CAGE_RELEASE = 2: the 8 GB held for a Chromium cage is never held (The Last of Us Part I filled the rest of the band while its
/// first level loaded, and the host's allocator had no room left).
struct CageReleaseTests {
    @Test(arguments: [(nil, 0), ("", 0), ("0", 0), ("1", 0), ("21", 0), (" 2", 0), ("2 ", 0), ("2", 1)] as [(String?, Int32)])
    func onlyTwoSkipsTheHoldback(value: String?, skips: Int32) async {
        await #expect(processExitsWith: .success) { [value, skips] in
            if let value { setenv("MADEIRA_CAGE_RELEASE", value, 1) } else { unsetenv("MADEIRA_CAGE_RELEASE") }
            #expect(cage_boot_skip() == skips)
        }
    }
}

/// env.MADEIRA_GUARD_NEIGHBOUR_PASS: an access beside a guard page, in the same 16 KB host page, is not that guard page's (Half-Life 2,
/// Wizard101's launcher).
struct GuardNeighbourTests {
    @Test(arguments: [(nil, 1, 0), ("", 1, 0), ("1", 1, 1), ("0", 0, 0), ("11", 0, 0), ("2", 0, 0)] as [(String?, Int32, Int32)])
    func whichProgramsAreLetThrough(value: String?, program32: Int32, program64: Int32) async {
        await #expect(processExitsWith: .success) { [value, program32, program64] in
            if let value { setenv("MADEIRA_GUARD_NEIGHBOUR_PASS", value, 1) } else { unsetenv("MADEIRA_GUARD_NEIGHBOUR_PASS") }
            #expect(guard_is_neighbour(0, 1, 1) == program32)
            #expect(guard_is_neighbour(0, 1, 0) == program64)
        }
    }

    @Test(arguments: [nil, "1"] as [String?]) func theGuardPageItselfAndAnUncommittedPageAreNot(value: String?) async {
        await #expect(processExitsWith: .success) { [value] in
            if let value { setenv("MADEIRA_GUARD_NEIGHBOUR_PASS", value, 1) } else { unsetenv("MADEIRA_GUARD_NEIGHBOUR_PASS") }
            #expect(guard_is_neighbour(1, 1, 1) == 0, "its own guard")
            #expect(guard_is_neighbour(0, 0, 1) == 0, "nothing committed")
            #expect(guard_is_neighbour(1, 0, 1) == 0)
        }
    }
}
