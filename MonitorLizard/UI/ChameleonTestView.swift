//
//  ChameleonTestView.swift
//  MonitorLizard
//
//  Version 2: test controls for the chameleon (with the others, ⌥⇧⌘L), shown
//  while he's the chosen animal.
//

import SwiftUI

struct ChameleonTestView: View {
    @AppStorage(ChameleonHabitat.poseKey) private var pose = ChameleonPose.standing.rawValue
    @AppStorage(ChameleonHabitat.fromAboveKey) private var fromAbove = false
    @AppStorage(ChameleonHabitat.seeThroughKey) private var seeThrough = SkinFilter.defaultAmount

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Pose (test)", selection: $pose) {
                ForEach(ChameleonPose.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
            Toggle("Seen from above (test)", isOn: $fromAbove)
            HStack {                                 // step 3c
                Text("See-through")
                Slider(value: $seeThrough, in: 0...1)
                    .accessibilityLabel("See-through skin")
                Text("\(Int((seeThrough * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
            Text(ChameleonHabitat.shared.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
