//
//  WallpaperTestView.swift
//  MonitorLizard
//
//  Version 2 step 1 (test): can the sandboxed app read the current wallpaper,
//  without any permission? Shown with the other test controls (⌥⇧⌘L).
//

import AppKit
import ImageIO
import SwiftUI

/// What the app could find out about one display's wallpaper.
struct WallpaperReport {
    var display: String
    var file: String
    var outcome: String
    var colors: [[WallpaperColors.RGB]] = []

    static func make(for screen: NSScreen) -> WallpaperReport {
        let workspace = NSWorkspace.shared
        var report = WallpaperReport(display: screen.localizedName, file: "none given", outcome: "")
        let fill = (workspace.desktopImageOptions(for: screen)?[.fillColor] as? NSColor)?.usingColorSpace(.sRGB)
        let fillText = fill.map {
            String(format: "Fill color %.2f, %.2f, %.2f.", $0.redComponent, $0.greenComponent, $0.blueComponent)
        } ?? "No fill color."

        guard let url = workspace.desktopImageURL(for: screen) else {
            report.outcome = "macOS gave no file. \(fillText)"
            return report
        }
        report.file = url.lastPathComponent
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                  ] as CFDictionary)
            else {
                report.outcome = "File opened, but it isn't a picture. \(fillText)"
                return report
            }
            report.colors = WallpaperColors.grid(of: image, columns: 6, rows: 4)
            report.outcome = "READ OK, \(CGImageSourceGetCount(source)) picture(s) in the file. \(fillText)"
        } catch {
            report.outcome = "BLOCKED: \(error.localizedDescription) \(fillText)"
        }
        return report
    }
}

struct WallpaperTestView: View {
    @State private var reports: [WallpaperReport] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Check wallpaper (test)") {
                reports = NSScreen.screens.map(WallpaperReport.make(for:))
                for r in reports {
                    TestControls.log("Monitor Lizard: wallpaper on \(r.display): \(r.file): \(r.outcome)")
                }
            }
            ForEach(reports.indices, id: \.self) { index in
                let report = reports[index]
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(report.display): \(report.file)").font(.caption.bold())
                    Text(report.outcome).font(.caption).textSelection(.enabled)
                    if !report.colors.isEmpty { swatches(report.colors) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The colours the app read, laid out like the screen.
    private func swatches(_ rows: [[WallpaperColors.RGB]]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(rows[row].indices, id: \.self) { column in
                        let c = rows[row][column]
                        Rectangle()
                            .fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                            .frame(width: 30, height: 28)
                    }
                }
            }
        }
        .border(.secondary)
        .accessibilityLabel("Colors read from the wallpaper")
    }
}
