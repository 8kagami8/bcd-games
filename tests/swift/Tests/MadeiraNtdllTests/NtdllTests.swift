// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Decisions of build/ntdll-unix that need nothing of the engine (Sources/MadeiraNtdll).
import MadeiraNtdll
import Testing

/// env.MADEIRA_HINT_STORM_N: a reservation hinted above the address map's end is refused every time; after N refusals in a row on
/// one thread it is served without its hint (Spelunky 2).
struct HintStormTests {
    /// One thread's requests, with the key at 4096.
    private final class Requests {
        private let storm = hint_storm_new()
        deinit { hint_storm_free(storm) }

        /// Whether the request is served without its hint.
        func refused(_ size: UInt64) -> Bool { hint_storm_note(storm, 1, 0, size, 4096) != 0 }
        func failedOtherwise() -> Bool { hint_storm_note(storm, 0, 0, 0, 4096) != 0 }
        func succeeded(_ size: UInt64) -> Bool { hint_storm_note(storm, 0, 1, size, 4096) != 0 }
        /// How many refusals it takes until one is served, this one included.
        func refusalsUntilServed(_ size: UInt64) -> Int? { (1...5000).first { _ in refused(size) } }
    }

    private let size: UInt64 = 0x200_0000

    @Test(arguments: [nil, "", "0", "255", "65537", "12x"]) func anythingBut256To65536IsOff(value: String?) {
        #expect(hint_storm_parse(value) == 0)
    }

    @Test(arguments: [("256", 256), ("4096", 4096), ("65536", 65536)] as [(String, UInt32)]) func theNumberOfRefusals(value: String, limit: UInt32) {
        #expect(hint_storm_parse(value) == limit)
    }

    @Test func theNthRefusalAndTheOnesAfterItAreServed() {
        let thread = Requests()
        #expect(thread.refusalsUntilServed(size) == 4096)
        #expect(thread.refused(size), "a served request does not start the count again")
    }

    @Test func anotherFailureNeitherCountsNorResets() {
        let thread = Requests()
        for _ in 1..<4096 { _ = thread.refused(size) }
        #expect(!thread.failedOtherwise())
        #expect(thread.refused(size))
        #expect(!thread.failedOtherwise())
        #expect(thread.refused(size))
    }

    @Test func anotherSizeStartsTheCountAgain() {
        let thread = Requests()
        #expect(thread.refusalsUntilServed(size) == 4096)
        #expect(thread.refusalsUntilServed(size + 0x1_0000) == 4096)
    }

    @Test func aSuccessStartsTheCountAgain() {
        let thread = Requests()
        #expect(thread.refusalsUntilServed(size) == 4096)
        #expect(!thread.succeeded(0x1000))
        #expect(thread.refusalsUntilServed(size) == 4096)
    }
}

/// env.MADEIRA_THREAD_FAULT_ISOLATE: a thread that a listed DLL started and that dies unhandled ends only itself (TEKKEN 7's GfeSDK.dll).
struct ThreadIsolateTests {
    @Test(arguments: [("GfeSDK.dll", 1), ("GfeSDK.dll,nvapi64.DLL", 2), ("a.dll,b.dll,c.dll,d.dll", 4),
                      (String(repeating: "a", count: 60) + ".dll", 1)] as [(String, Int32)])
    func oneToFourNames(value: String, count: Int32) {
        #expect(thr_isolate_count(value) == count)
    }

    @Test("a fifth name, a bad or empty name, or one over 64 characters turns the key off as a whole",
          arguments: [nil, "", "a.dll,b.dll,c.dll,d.dll,e.dll", "GfeSDK", ".dll", "Gfe SDK.dll", "GfeSDK.dll,", ",GfeSDK.dll", "x.exe",
                      String(repeating: "a", count: 61) + ".dll"])
    func off(value: String?) {
        #expect(thr_isolate_count(value) == 0)
        #expect(thr_isolate_lists(value, "GfeSDK.dll") == 0)
    }

    @Test(arguments: ["GfeSDK.dll", "gfesdk.DLL", "NVAPI64.dll"]) func aListedModuleInAnyCase(module: String) {
        #expect(thr_isolate_lists("GfeSDK.dll,nvapi64.DLL", module) == 1)
    }

    @Test(arguments: [nil, "", "GfeSDK2.dll"]) func anyOtherModule(module: String?) {
        #expect(thr_isolate_lists("GfeSDK.dll,nvapi64.DLL", module) == 0)
    }
}
