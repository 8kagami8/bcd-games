// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The aux-IAT heal of build/ntdll-unix (ios_aux_iat_heal.h) over a small kernel32 and ntdll (Sources/MadeiraNtdll/aux_iat_host.c).
// tests/host/check-aux-iat-stubs.py checks that the shipped DLLs have the instructions the heal looks for.
import Foundation
import MadeiraNtdll
import Testing

/// Two processes, by their PEBs.
private let process: UInt = 0x1000_a000, otherProcess: UInt = 0x1000_b000

private func pe(_ image: Int, _ offset: Int = 0) -> UInt { aux_iat_pe(Int32(image)) + UInt(offset) }
private func copy(_ copy: Int, _ offset: Int = 0) -> UInt { aux_iat_copy(Int32(copy)) + UInt(offset) }

/// A call of ntdll through kernel32's import stub that faulted at the function's PE address, on a thread of `process`.
private struct Fault {
    var mappings: [aux_iat_mapping]
    var pc: UInt
    var lr: UInt
    /// The stub's AuxiliaryIAT slot, and what it holds until it is healed: the stub's continuation.
    let slot: UInt, continuation: UInt
    /// The function in the shared ntdll copy, and in the copy a child process has of its own.
    let shared: UInt, own: UInt

    private init(_ mappings: () -> [aux_iat_mapping]) {
        precondition(aux_iat_reset() == 1, "no memory for the model")
        self.mappings = mappings()
        pc = pe(AUX_IAT_PE_NTDLL, AUX_IAT_FUNCTION)
        lr = copy(AUX_IAT_COPY_KERNEL32, AUX_IAT_CALL + 4)
        slot = copy(AUX_IAT_COPY_KERNEL32, AUX_IAT_AUX_SLOT)
        continuation = copy(AUX_IAT_COPY_KERNEL32, AUX_IAT_CONTINUATION)
        shared = copy(AUX_IAT_COPY_NTDLL, AUX_IAT_FUNCTION)
        own = copy(AUX_IAT_COPY_CHILD_NTDLL, AUX_IAT_FUNCTION)
    }

    /// The first process: it mapped both images, and its ntdll copy is the shared one.
    static func inFirstProcess() -> Fault {
        Fault {
            [aux_iat_mapping(pe: pe(AUX_IAT_PE_KERNEL32), copy: copy(AUX_IAT_COPY_KERNEL32), owner: 0, mapper: process),
             aux_iat_mapping(pe: pe(AUX_IAT_PE_NTDLL), copy: copy(AUX_IAT_COPY_NTDLL), owner: 0, mapper: process)]
        }
    }

    /// A child process: it mapped its kernel32 and has its own ntdll copy next to its parent's shared one.
    static func inChildProcess() -> Fault {
        Fault {
            [aux_iat_mapping(pe: pe(AUX_IAT_PE_KERNEL32), copy: copy(AUX_IAT_COPY_KERNEL32), owner: 0, mapper: process),
             aux_iat_mapping(pe: pe(AUX_IAT_PE_NTDLL), copy: copy(AUX_IAT_COPY_NTDLL), owner: 0, mapper: otherProcess),
             aux_iat_mapping(pe: pe(AUX_IAT_PE_NTDLL), copy: copy(AUX_IAT_COPY_CHILD_NTDLL), owner: process, mapper: process)]
        }
    }

    /// Whether the slot is healed when the fault is redirected to `target`.
    func heals(to target: UInt, in peb: UInt = process) -> Bool {
        aux_iat_set_mappings(mappings, Int32(mappings.count))
        return aux_iat_heal(pc, lr, peb, target) != 0
    }

    /// Where the redirect sends a thread of `process`.
    var redirect: UInt {
        aux_iat_set_mappings(mappings, Int32(mappings.count))
        return aux_iat_translate(pc, process)
    }

    var slotValue: UInt { UInt(aux_iat_read(slot)) }
}

@Suite(.serialized) struct AuxIatHealTests {
    // MARK: The first process

    @Test func theSlotGetsTheCopyTheRedirectUsesOnce() {
        let fault = Fault.inFirstProcess()
        #expect(fault.redirect == fault.shared)
        #expect(fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.shared)
        #expect(!fault.heals(to: fault.shared), "healed already")
        #expect(fault.slotValue == fault.shared)
    }

    @Test func aContinuationAtItsPEAddress() {
        let fault = Fault.inFirstProcess()
        aux_iat_write(fault.slot, UInt64(pe(AUX_IAT_PE_KERNEL32, AUX_IAT_CONTINUATION)))
        #expect(fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.shared)
    }

    @Test func aMainSlotThatHoldsTheFunctionItself() {
        let fault = Fault.inFirstProcess()
        aux_iat_write(copy(AUX_IAT_COPY_KERNEL32, AUX_IAT_MAIN_SLOT), UInt64(fault.pc))
        #expect(fault.heals(to: fault.shared))
    }

    @Test func aCallerCopyTheProcessOwns() {
        var fault = Fault.inFirstProcess()
        fault.mappings[0].owner = process
        fault.mappings[0].mapper = 0
        #expect(fault.heals(to: fault.shared))
    }

    @Test func aThreadOfAnotherProcess() {
        let fault = Fault.inFirstProcess()
        #expect(!fault.heals(to: fault.shared, in: otherProcess))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aCallerImageWithASecondCopy() {
        var fault = Fault.inFirstProcess()
        fault.mappings.append(aux_iat_mapping(pe: pe(AUX_IAT_PE_KERNEL32), copy: copy(AUX_IAT_COPY_CHILD_NTDLL), owner: otherProcess, mapper: 0))
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test("a stale entry still claims the caller's copy", arguments: [AUX_IAT_PE_OTHER, AUX_IAT_PE_GONE]) func aStaleEntry(image: Int) {
        var fault = Fault.inFirstProcess()
        fault.mappings.append(aux_iat_mapping(pe: pe(image), copy: copy(AUX_IAT_COPY_KERNEL32), owner: 0, mapper: process))
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aCallerImageThatIsGone() {
        var fault = Fault.inFirstProcess()
        fault.mappings[0].pe = pe(AUX_IAT_PE_GONE)
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aMainSlotThatGoesElsewhere() {
        var fault = Fault.inFirstProcess()
        fault.pc += 4
        #expect(!fault.heals(to: fault.shared + 4))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aMainSlotOutsideTheImportTable() {
        let fault = Fault.inFirstProcess()
        aux_iat_set_iat_directory(UInt32(AUX_IAT_MAIN_SLOT) + 0x800)
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aSlotThatHoldsSomethingElse() {
        let fault = Fault.inFirstProcess(), other = copy(AUX_IAT_COPY_NTDLL, 0x1234 * 4)
        aux_iat_write(fault.slot, UInt64(other))
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == other)
    }

    @Test func aReturnAddressAfterAJumpToTheStub() {
        let fault = Fault.inFirstProcess()
        aux_iat_write(copy(AUX_IAT_COPY_KERNEL32, AUX_IAT_CALL), 0x1400_0000 | UInt64(AUX_IAT_STUB - AUX_IAT_CALL) / 4)   // b, not bl
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aReturnAddressAfterAnotherInstruction() {
        var fault = Fault.inFirstProcess()
        fault.lr -= 4
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aReturnAddressOutsideThePool() {
        var fault = Fault.inFirstProcess()
        fault.lr = pe(AUX_IAT_PE_KERNEL32, AUX_IAT_CALL + 4)
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aTargetTheRedirectDoesNotUse() {
        let fault = Fault.inFirstProcess()
        #expect(!fault.heals(to: fault.shared + 4))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aChildsOwnCopyOfNtdllIsNotForItsParent() {
        var fault = Fault.inFirstProcess()
        fault.mappings.insert(aux_iat_mapping(pe: pe(AUX_IAT_PE_NTDLL), copy: copy(AUX_IAT_COPY_CHILD_NTDLL), owner: otherProcess, mapper: otherProcess), at: 0)
        #expect(fault.redirect == fault.shared)
        #expect(!fault.heals(to: fault.own))
        #expect(fault.heals(to: fault.shared))
    }

    // MARK: A child process (build 665)

    @Test func aChildsSlotGetsItsOwnCopy() {
        let fault = Fault.inChildProcess()
        #expect(fault.redirect == fault.own)
        #expect(fault.heals(to: fault.own))
        #expect(fault.slotValue == fault.own)
    }

    @Test func aChildsSlotDoesNotGetTheParentsCopy() {
        let fault = Fault.inChildProcess()
        #expect(!fault.heals(to: fault.shared))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aThreadOfAnotherChild() {
        let fault = Fault.inChildProcess()
        #expect(!fault.heals(to: fault.own, in: otherProcess))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func aCallerCopyAnotherProcessMapped() {
        var fault = Fault.inChildProcess()
        fault.mappings[0].mapper = otherProcess
        #expect(!fault.heals(to: fault.own))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test func onlyAnotherProcessHasACopyOfNtdll() {
        var fault = Fault.inChildProcess()
        fault.mappings.remove(at: 1)
        fault.mappings[1].owner = otherProcess
        fault.mappings[1].mapper = otherProcess
        #expect(fault.redirect == fault.own, "the redirect takes any live copy")
        #expect(!fault.heals(to: fault.own))
        #expect(fault.slotValue == fault.continuation)
    }

    @Test("MADEIRA_IMAGE_RELOAD=0 gives an unloaded copy to whichever process maps the image next",
          arguments: [(0, false), (1, true), (2, true)] as [(Int32, Bool)])
    func imageReload(mode: Int32, heals: Bool) {
        let fault = Fault.inChildProcess()
        aux_iat_set_reload_mode(mode)
        #expect(fault.heals(to: fault.own) == heals)
        #expect(fault.slotValue == (heals ? fault.own : fault.continuation))
    }

    // MARK: The switches, each read once per process

    @Test func healOff() async {
        await #expect(processExitsWith: .success) {
            setenv("MADEIRA_AUX_IAT_HEAL", "0", 1)
            let fault = Fault.inFirstProcess()
            #expect(!fault.heals(to: fault.shared))
            #expect(fault.slotValue == fault.continuation)
        }
    }

    @Test func healOffForAChildsOwnCopy() async {
        await #expect(processExitsWith: .success) {
            setenv("MADEIRA_AUX_IAT_HEAL_CHILD", "0", 1)
            let child = Fault.inChildProcess()
            #expect(!child.heals(to: child.own))
            #expect(child.slotValue == child.continuation)
            let first = Fault.inFirstProcess()
            #expect(first.heals(to: first.shared))
        }
    }
}
