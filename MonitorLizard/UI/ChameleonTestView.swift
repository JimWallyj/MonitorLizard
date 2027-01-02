//
//  ChameleonTestView.swift
//  MonitorLizard
//
//  Version 2 step 3b (test): shows the chameleon standing still on the desktop.
//  With the other test controls (⌥⇧⌘L).
//

import SwiftUI

struct ChameleonTestView: View {
    @AppStorage(ChameleonPreview.shownKey) private var shown = false
    @AppStorage(ChameleonPreview.poseKey) private var pose = ChameleonPose.standing.rawValue
    @AppStorage(ChameleonPreview.fromAboveKey) private var fromAbove = false
    @AppStorage(ChameleonPreview.seeThroughKey) private var seeThrough = SkinFilter.defaultAmount

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Show chameleon (test)", isOn: $shown)
                .onChange(of: shown) { ChameleonPreview.shared.update() }
            if shown {
                Picker("Pose", selection: $pose) {
                    ForEach(ChameleonPose.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                Toggle("Seen from above", isOn: $fromAbove)
                HStack {                                 // step 3c
                    Text("See-through")
                    Slider(value: $seeThrough, in: 0...1)
                        .accessibilityLabel("See-through skin")
                    Text("\(Int((seeThrough * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                Text(ChameleonPreview.shared.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
