//
//  ContentView.swift
//  MonitorLizard
//
//  The control window: Start / Pause / Stop and the lizard's settings.
//  Phase 5 step 1: the developer test controls show only after ⌥⇧⌘L.
//  Phase 5 step 5: grouped into Lizard, Behaviour and App; Launch at login; About.
//

import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @Environment(LizardController.self) private var controller
    @AppStorage(TestControls.visibleKey) private var testControls = false
    @AppStorage(AppDelegate.showInDockKey) private var showInDock = false
    @AppStorage(Species.storageKey) private var species = Species.monitor     // version 2 step 4
    @AppStorage(LizardAnimator.sizeKey) private var size = 1.0
    /// While dragging the size slider: the lizard changes size when you let go.
    @State private var sizeDraft: Double?
    /// Launch at login lives with macOS, so it's read from there rather than stored here.
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginNeedsApproval = LaunchAtLogin.needsApproval
    @AppStorage(LizardView.storageKey) private var viewRaw = "auto"
    @AppStorage(BehaviourBrain.fastKey) private var fastChoices = false
    @AppStorage(RestBehaviour.testKey) private var restTest = "normal"
    @AppStorage(LizardAnimator.clickToWakeKey) private var clickToWake = true
    @AppStorage(Displays.modeKey) private var displaysMode = "all"
    @AppStorage(Displays.preferCrossKey) private var preferCross = false
    @AppStorage(Energy.storageKey) private var energy = 0.5
    @AppStorage(LizardView.forceLookKey) private var forceLook = false
    @AppStorage(WindowScanner.followEdgesKey) private var followEdges = false
    @AppStorage(PerformancePreset.storageKey) private var presetRaw = PerformancePreset.lowFPS.rawValue
    @AppStorage(LightingPreset.storageKey) private var lightingRaw = LightingPreset.softSky.rawValue
    @AppStorage(ShadowPreset.storageKey) private var shadowRaw = ShadowPreset.darker.rawValue
    @AppStorage(BreathingPreset.storageKey) private var breathingRaw = BreathingPreset.normal.rawValue
    @AppStorage(WanderSimulation.longRestsKey) private var longRests = false
    @AppStorage(LizardAnimator.naturalWalkKey) private var naturalWalk = true
    @AppStorage(LizardAnimator.halfSpeedKey) private var halfSpeed = false
    @AppStorage(LizardAnimator.preferSidesKey) private var preferSides = false

    var body: some View {
        // Phase 6: scrolls, so the window can be made shorter than everything in it (the test controls
        // make it taller than a laptop screen).
        ScrollViewReader { proxy in
        ScrollView {
        VStack(spacing: 14) {
            // Phase 6 step 2: the app icon (AppIcon.icon), as macOS draws it.
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)

            Text("Monitor Lizard")
                .font(.title2.bold())

            // Lizard: status and Start / Pause / Stop.
            GroupBox {
                VStack(spacing: 12) {
                    Picker("Species", selection: $species) {
                        ForEach(Species.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .help("Which lizard lives on your desktop. One at a time.")

                    Label(controller.statusText, systemImage: controller.statusSymbol)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Status: \(controller.statusText)")

                    HStack(spacing: 12) {
                        Button(controller.startTitle) { controller.start() }
                            .disabled(!controller.canStart)
                            .keyboardShortcut(.defaultAction)

                        Button("Pause") { controller.pause() }
                            .disabled(!controller.canPause)

                        Button("Stop") { controller.stop() }
                            .disabled(!controller.canStop)
                    }
                    .controlSize(.large)
                }
                .padding(6)
            } label: {
                Text("Lizard").font(.headline)
            }

            // Behaviour: energy, size, click to wake.
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Energy")
                        Text("Calm").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $energy, in: 0...1)
                            .accessibilityLabel("Energy")
                            .accessibilityValue(energy < 0.34 ? "Calm" : energy > 0.66 ? "Lively" : "Normal")
                        Text("Lively").font(.caption).foregroundStyle(.secondary)
                    }
                    .help("Calm: rests and sleeps most of the time, and uses less battery. Lively: roams and rarely stops.")
                    HStack {
                        Text("Size")
                        Slider(value: Binding(get: { sizeDraft ?? size }, set: { sizeDraft = $0 }),
                               in: 0.5...1.5,
                               onEditingChanged: { editing in
                                   if !editing, let draft = sizeDraft {
                                       size = draft
                                       sizeDraft = nil
                                   }
                               })
                        .accessibilityLabel("Size")
                        .accessibilityValue("\(Int(((sizeDraft ?? size) * 100).rounded())) percent")
                        Text("\(Int(((sizeDraft ?? size) * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                    Toggle("Click to wake", isOn: $clickToWake)
                        .help("Click a resting or sleeping lizard to make it react.")
                    Picker("Displays", selection: $displaysMode) {
                        Text("All displays").tag("all")
                        Text("Main display only").tag("main")
                    }
                    .pickerStyle(.menu)
                    .help("With more than one display, the lizard sometimes walks across to another one.")
                }
                .padding(6)
            } label: {
                Text("Behaviour").font(.headline)
            }

            // App: Dock and login.
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show in Dock", isOn: $showInDock)
                        .help("Off: the lizard lives in the menu bar only. On: also in the Dock and ⌘-Tab.")
                    Toggle("Launch at login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { on in
                            LaunchAtLogin.set(on)
                            refreshLoginState()
                        }))
                        .help("Start Monitor Lizard when you log in to your Mac.")
                    if loginNeedsApproval {
                        HStack(spacing: 4) {
                            Text("Allow it in Login Items.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Open Settings…") { LaunchAtLogin.openSettings() }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            } label: {
                Text("App").font(.headline)
            }

            HStack(spacing: 18) {
                Button("Help") { HelpPage.open() }
                Button("About Monitor Lizard") { AboutBox.show() }
            }
            .buttonStyle(.link)
            .font(.caption)

            // Phase 5 step 1: developer test controls, shown with ⌥⇧⌘L.
            if testControls {
                Divider()
                    .id("testControls")
                Text("Test controls (⌥⇧⌘L hides them)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if species == .chameleon { ChameleonTestView() }     // version 2

                Picker("View (test)", selection: $viewRaw) {
                    Text("Auto (lizard chooses)").tag("auto")
                    ForEach(LizardView.allCases) { view in
                        Text(view.displayName).tag(view.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Toggle("Fast choices (test)", isOn: $fastChoices)
                    .disabled(viewRaw != "auto")
                Toggle("Always cross displays (test)", isOn: $preferCross)
                    .disabled(viewRaw != "auto")
                Picker("Rests (test)", selection: $restTest) {
                    Text("Normal").tag("normal")
                    Text("Always bask").tag("bask")
                    Text("Always look around").tag("look")
                    Text("Always sleep (30–45 s)").tag("sleep")
                    Text("Always rear up").tag("tripod")
                    Text("Always stretch").tag("stretch")
                    Text("Always scratch").tag("scratch")
                    Text("Always tail whip").tag("whip")
                }
                .pickerStyle(.menu)
                Toggle("Look at me (test)", isOn: $forceLook)
                Toggle("Follow window edges (test)", isOn: $followEdges)

                Picker("Performance (test)", selection: $presetRaw) {
                    ForEach(PerformancePreset.allCases) { preset in
                        Text(preset.displayName).tag(preset.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Picker("Lighting (test)", selection: $lightingRaw) {
                    ForEach(LightingPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Picker("Shadow (test)", selection: $shadowRaw) {
                    ForEach(ShadowPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Toggle("Long rests (test)", isOn: $longRests)
                Toggle("Natural walk (test)", isOn: $naturalWalk)
                Toggle("Half speed (test)", isOn: $halfSpeed)
                Toggle("Prefer window sides (test)", isOn: $preferSides)

                Picker("Breathing (test)", selection: $breathingRaw) {
                    ForEach(BreathingPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .padding(24)
        }
        .onChange(of: testControls) { _, shown in
            // Phase 6 step 3: the window may be shorter than its contents; bring the test
            // controls into view when ⌥⇧⌘L shows them.
            guard shown else { return }
            DispatchQueue.main.async {
                withAnimation { proxy.scrollTo("testControls", anchor: .top) }
            }
        }
        }
        .frame(minWidth: 360, maxWidth: 360, minHeight: 320, idealHeight: 760, maxHeight: .infinity)
        .onAppear { refreshLoginState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginState()
        }
        .background {
            // Phase 5 step 1 round 2: ⌥⇧⌘L also as a keyboard shortcut on an invisible button, in case
            // the app-wide key monitor doesn't see the keys (the window just needs to be in front).
            Button("Toggle test controls") {
                testControls.toggle()
                if !testControls { TestControls.resetToDefaults() }
            }
            .keyboardShortcut("l", modifiers: [.command, .option, .shift])
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    private func refreshLoginState() {
        launchAtLogin = LaunchAtLogin.isEnabled
        loginNeedsApproval = LaunchAtLogin.needsApproval
    }
}

#Preview {
    ContentView()
        .environment(LizardController())
}
