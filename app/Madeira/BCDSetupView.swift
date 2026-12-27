// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 125hz
// Copyright 2026 thebcd69 (BCD)
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
// Portions copyright 2026 creeper4004: colour profiles and Settings > Appearance, from thebcd69/bcd-games pull request #27; GPL-3.0-only, modified for BCD in November 2026. See THIRD-PARTY-NOTICES.md.
// Derived from Onboarding.swift (125hz) by BCD (thebcd69), 2026-10-18: the same setup steps with BCD's
// own look and wording. Not BCD Material: LICENSE-BCD.md's terms cover files BCD wrote from scratch.

// Modified by BCD on 2026-12-03 for the selected interface appearance.
// Modified by BCD on 2026-12-14 for local connection recovery.

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// BCD's first-run setup (2026-10-18): BCD's own look (BCDStyle) and wording over the setup
/// steps OnboardingRules and OnboardingModel (Onboarding.swift) define. The steps and
/// what each does are unchanged: pairing for JIT, Steam sign-in, Valve's client files
/// for BCD Dock, Wine Mono. Every step can be put off; Settings › JIT and Settings ›
/// Steam reopen the whole setup. Log tag: [onboarding] (no names, tokens or paths).
struct OnboardingView: View {
    @ObservedObject private var model = OnboardingModel.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @ObservedObject private var pairing = OnDevicePairing.shared
    @ObservedObject private var signIn = SteamSignInModel.shared
    @ObservedObject private var dock = MadeiraDockModel.shared
    @ObservedObject private var mono = WineMonoModel.shared
    @ObservedObject private var vcrt = VCRuntime.shared
    @State private var showSignIn = false
    /// For BCD's pairing panel (BCDJIT.swift); setup is touch only, so it reads no controller.
    @StateObject private var pairingFocus = BCDFocus(watchControllers: false)
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    var body: some View {
        NavigationStack {
            ZStack {
                BCDBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let position = OnboardingRules.position(of: model.step, in: model.steps), position.count > 1 {
                            progress(position.number, of: position.count)
                        }
                        switch model.step {
                        case .welcome: welcome
                        case .jit: jitPage
                        case .signIn: signInPage
                        case .dockClient: dockClientPage
                        case .wineMono: wineMonoPage
                        case .vcRuntime: vcRuntimePage
                        case .done: donePage
                        }
                    }
                    .padding(.horizontal, 24).padding(.vertical, 28)
                    .frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
                    .animation(.default, value: pairing.phase)
                }
            }
            .foregroundStyle(BCDStyle.text)
            .tint(BCDStyle.lavender)
        }
        .preferredColorScheme(BCDEdition.colorScheme)
        .interactiveDismissDisabled()
        .sheet(isPresented: $showSignIn) { BCDSteamSignInSheet() }   // BCD's own sign-in (BCDAccountsLive.swift)
        .onAppear {
            jit.refreshPairingStatus()
            signIn.refresh()
            dock.refresh()
        }
    }

    // MARK: Pieces

    /// "2 / 5" with a bar of segments, lit up to the current step.
    private func progress(_ number: Int, of count: Int) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(1...count, id: \.self) { index in
                    Capsule()
                        .fill(index <= number ? AnyShapeStyle(BCDStyle.glow) : AnyShapeStyle(BCDStyle.stroke))
                        .frame(height: 5)
                }
            }
            Text("\(number) / \(count)").font(BCDStyle.label(13)).foregroundStyle(BCDStyle.textSoft).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number) of \(count)")
    }

    private func header(_ title: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BCDStyle.surfaceRaised)
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(BCDStyle.glow, lineWidth: 1.5)
                Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(BCDStyle.glow)
            }
            .frame(width: 58, height: 58).accessibilityHidden(true)
            Text(title).font(BCDStyle.title(30)).accessibilityAddTraits(.isHeader)
        }
    }

    private func primary(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }.buttonStyle(BCDPrimaryButtonStyle())
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(BCDSecondaryButtonStyle())
    }

    private func note(_ text: LocalizedStringKey, symbol: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol) }
            .font(BCDStyle.body(14)).foregroundStyle(BCDStyle.textSoft)
    }

    private func status(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(BCDStyle.heading(17)).foregroundStyle(BCDStyle.mint)
    }

    private func failure(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(BCDStyle.body(15)).foregroundStyle(BCDStyle.alert)
    }

    private func point(_ number: Int, _ text: LocalizedStringKey, done: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            ZStack {
                if done {
                    Circle().fill(BCDStyle.mint.opacity(0.18))
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(BCDStyle.mint)
                } else {
                    Circle().fill(BCDStyle.glow)
                    Text("\(number)").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(BCDStyle.onAccent)
                }
            }
            .frame(width: 26, height: 26).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            .accessibilityHidden(true)
            Text(text).font(BCDStyle.body(16)).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(done ? BCDStyle.textSoft : BCDStyle.text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? Text("Done") : Text(""))
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 22) {
            BCDLogoMark(size: 84)
            if !OnboardingModel.debuggable {
                // Night round 2026-11-11 (A1 S8): a copy signed without get-task-allow can never turn JIT on; none of the setup pages could help it.
                Text("This copy can't run games yet").font(BCDStyle.title(34)).accessibilityAddTraits(.isHeader)
                Text(SigningStatus.notDebuggableMessage).font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
                primary("OK", symbol: "checkmark") { model.finish() }.padding(.top, 6)
            } else if model.since > 0 {
                // After an update: only the pages added since this device last ran setup.
                Text("Something new to set up").font(BCDStyle.title(34)).accessibilityAddTraits(.isHeader)
                Text("BCD gained a few things since your last setup:").font(BCDStyle.body(18)).foregroundStyle(BCDStyle.textSoft)
            } else {
                Text("Let's get you playing").font(BCDStyle.title(34)).accessibilityAddTraits(.isHeader)
                Text("BCD brings your Windows games to this \(device).").font(BCDStyle.body(19))
                Text("Here is what we'll set up. Every step is optional, and you can come back to any of them later.")
                    .font(BCDStyle.body(15)).foregroundStyle(BCDStyle.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            if OnboardingModel.debuggable {
                let pages = model.steps
                let offered: [LocalizedStringKey] =
                    (pages.contains(.jit) ? ["Pair this device with BCD, for JIT"] : [])
                    + (pages.contains(.signIn) ? ["Connect your Steam account"] : [])
                    + (pages.contains(.dockClient) ? ["Fetch the Steam client files that BCD Dock needs"] : [])
                    + (pages.contains(.wineMono) ? ["Add Wine Mono for games made with .NET"] : [])
                    + (pages.contains(.vcRuntime) ? ["Get Microsoft's Visual C++ runtime, which most games need"] : [])
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(offered.indices, id: \.self) { index in point(index + 1, offered[index]) }
                }
                .bcdCard(padding: 18)
                primary("Let's go", symbol: "arrow.right") { model.next() }.padding(.top, 6)
                secondary("Skip for now") { model.skip() }
            }
        }
    }

    private var jitPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("Turn on JIT", symbol: "bolt.fill")
            Text("Windows games are made of x86 code that BCD translates while they run, and iOS only allows that with JIT. Pair this \(device) with BCD once; after that, Play turns JIT on by itself.")
                .font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 16) {
                point(1, "Connect to Wi-Fi, tap **Start pairing**, and allow access to the local network.",
                      done: pairing.phase != .idle || jit.paired)
                point(2, "In Settings › Privacy & Security › Developer Mode, scroll to the bottom and tap **Pair with \(OnDevicePairing.hostName)**.",
                      done: pairing.isShowingPin || jit.paired)
                point(3, "Type in the code BCD shows you. You'll also find it in the banner at the top of the screen and in a notification.",
                      done: jit.paired)
            }
            .bcdCard(padding: 18)
            note("The first time JIT is turned on, iOS asks to add BCD's VPN. It only connects this \(device) to itself.", symbol: "network")
            if jit.paired {
                status("This \(device) is paired")
                primary("Continue", symbol: "arrow.right") { model.next() }
                secondary("Pair again") { startPairing() }
            } else {
                primary("Start pairing", symbol: "dot.radiowaves.left.and.right") { startPairing() }
                    .disabled(pairing.active)
            }
            BCDJITPairingPanel(run: BCDJITLive.pairingRun(), idPrefix: "setup.jit.") { pairing.cancel() }
                .environmentObject(pairingFocus)
            if !jit.paired {
                secondary("Decide later") {
                    if pairing.active { pairing.cancel() }
                    model.next()
                }
            }
        }
    }

    private func startPairing() {
        LogStore.shared.log("[onboarding] JIT in-app pairing started")
        pairing.start()
    }

    private var signInPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("Connect Steam", symbol: "person.crop.circle.badge.checkmark")
            Text(model.steps.contains(.dockClient)
                 ? "When a game starts through BCD Dock, BCD passes this sign-in to Valve's own Steam client, so Steam can check that the game is yours."
                 : "With your Steam account connected, BCD starts your Steam games as you.")
                .font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                note("Your password goes to Steam alone. BCD never stores it.", symbol: "lock.fill")
                note("BCD keeps the sign-in in this device's Keychain until you sign out.", symbol: "iphone")
            }
            if let name = signIn.accountName {
                status("Connected as \(name)")
                primary("Continue", symbol: "arrow.right") { model.next() }
                secondary("Switch account") {
                    LogStore.shared.log("[onboarding] sign-in replaced")
                    signIn.signOut(); showSignIn = true
                }
            } else {
                primary("Sign in to Steam", symbol: "person.crop.circle") { showSignIn = true }
                secondary("Later") { model.next() }
            }
        }
    }

    private var dockClientPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("Get BCD Dock ready", symbol: "shippingbox")
            Text("BCD Dock launches your installed Steam games with Valve's own Steam client, minus its desktop window. For that it needs a handful of client files, which BCD fetches straight from Valve.")
                .font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
            if dock.clientInstalled {
                status("Steam client files are in place")
                primary("Continue", symbol: "arrow.right") { model.next() }
            } else {
                note("Around 73 MB from Valve's update servers, every file checked against a known SHA-256 hash. Nothing runs in Windows while this happens.",
                     symbol: "checkmark.shield")
                if dock.preparing {
                    HStack(spacing: 12) {
                        ProgressView().tint(BCDStyle.fuchsia)
                        Text(dock.progress).font(BCDStyle.body(15)).foregroundStyle(BCDStyle.textSoft)
                    }
                    .bcdCard(padding: 14)
                } else {
                    if let error = dock.error {
                        failure(error)
                    }
                    primary(dock.error == nil ? "Download the files" : "Try again", symbol: "arrow.down.circle.fill") {
                        LogStore.shared.log("[onboarding] components download")
                        dock.prepareClient()
                    }
                }
                // A running download keeps going; Settings › BCD Dock shows it.
                secondary("Later") { model.next() }
            }
        }
    }

    /// Wine Mono, offered when this device has none: games made with .NET need it. The
    /// download keeps going if the page is left; Settings › .NET Framework shows it.
    private var wineMonoPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            header(".NET games", symbol: "shippingbox.and.arrow.backward")
            Text("Some games are written for Microsoft's .NET Framework. BCD plays them with Wine Mono, the open-source .NET runtime from the Wine project.")
                .font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
            if mono.installed {
                status("Wine Mono is installed")
                primary("Continue", symbol: "arrow.right") { model.next() }
            } else {
                note("It comes from WineHQ: roughly 42 MB to download and about 130 MB on the device. Most games don't need it, and Settings can add it at any time.",
                     symbol: "info.circle")
                switch mono.phase {
                case .downloading(let f), .installing(let f):
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: f).tint(BCDStyle.fuchsia)
                        Text(mono.status).font(BCDStyle.body(14)).foregroundStyle(BCDStyle.textSoft).monospacedDigit()
                    }
                    .bcdCard(padding: 14)
                case .idle:
                    if let error = mono.error {
                        failure(error)
                    }
                    primary(mono.error == nil ? "Download Wine Mono" : "Try again", symbol: "arrow.down.circle.fill") {
                        LogStore.shared.log("[onboarding] Wine Mono download")
                        mono.install()
                    }
                }
                secondary("Later") { model.next() }
            }
        }
    }

    /// Microsoft's Visual C++ runtime, for builds that do not carry it (BCD's public ones):
    /// downloaded from Microsoft by VCRuntime.shared, after the person accepts its licence.
    private var vcRuntimePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("Visual C++ runtime", symbol: "cpu")
            Text("Most Windows games are built with Microsoft's Visual C++ and won't start without its runtime files. BCD can fetch them from Microsoft and keep them on this device.")
                .font(BCDStyle.body(17)).fixedSize(horizontal: false, vertical: true)
            if vcrt.isAvailable {
                status(vcrt.sourceDescription)
                primary("Continue", symbol: "arrow.right") { model.next() }
            } else {
                note("About 25 MB, straight from Microsoft's servers. BCD keeps only the runtime's DLLs, exactly as Microsoft ships them, and runs nothing from the download. Downloading means you accept Microsoft's license terms for the runtime.",
                     symbol: "info.circle")
                Link(destination: URL(string: "https://visualstudio.microsoft.com/license-terms/vs2022-cruntime/")!) {
                    Label("Read Microsoft's license terms", systemImage: "doc.text")
                        .font(BCDStyle.label(15)).foregroundStyle(BCDStyle.lavender)
                }
                switch vcrt.status {
                case .downloading(let received, let expected):
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: expected > 0 ? Double(received) / Double(expected) : 0).tint(BCDStyle.fuchsia)
                        Text(expected > 0 ? "\(received / 1_000_000) of \(expected / 1_000_000) MB" : "Starting the download…")
                            .font(BCDStyle.body(14)).foregroundStyle(BCDStyle.textSoft).monospacedDigit()
                    }
                    .bcdCard(padding: 14)
                    secondary("Cancel") { vcrt.cancel() }
                case .installing(let fraction):
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: fraction).tint(BCDStyle.fuchsia)
                        Text("Unpacking and checking the files…").font(BCDStyle.body(14)).foregroundStyle(BCDStyle.textSoft)
                    }
                    .bcdCard(padding: 14)
                default:
                    if let error = vcrt.lastError {
                        failure(error)
                    }
                    primary(vcrt.lastError == nil ? "Accept and download" : "Try again", symbol: "arrow.down.circle.fill") {
                        LogStore.shared.log("[onboarding] VC++ runtime download")
                        vcrt.install()
                    }
                }
                if !vcrt.isBusy {
                    secondary("Later") { model.next() }
                }
            }
        }
    }

    private var donePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            BCDLogoMark(size: 72)
            Text("Ready to play").font(BCDStyle.title(34)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                if model.steps.contains(.jit) {
                    note("Settings › JIT lets you switch methods or add a pairing file.", symbol: "bolt.fill")
                }
                if model.steps.contains(.dockClient) {
                    note("Settings › BCD Dock shows the Steam games installed in BCD and launches them.", symbol: "shippingbox")
                    note("To play a Steam game: open it in your library, tap Install, then Play.", symbol: "arrow.down.circle")   // round 624 (N S10)
                }
                if model.steps.contains(.wineMono) {
                    note("Settings › .NET Framework adds or removes Wine Mono.", symbol: "shippingbox.and.arrow.backward")
                }
                if model.steps.contains(.vcRuntime) && !vcrt.isAvailable {
                    note("Games that need the Visual C++ runtime won't start until it's downloaded. Settings › Visual C++ runtime gets it any time.", symbol: "cpu")
                }
            }
            Text("Want to change something? Run this setup again from Settings › JIT or Settings › Steam.")
                .font(BCDStyle.body(15)).foregroundStyle(BCDStyle.textSoft).fixedSize(horizontal: false, vertical: true)
            primary("Open my library", symbol: "square.grid.2x2.fill") { model.finish() }
        }
    }
}
