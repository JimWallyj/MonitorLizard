//
//  AboutBox.swift
//  MonitorLizard
//
//  Phase 5 step 5: the About box (the standard macOS panel) with the model credit.
//  Name, version and copyright come from the app's Info.plist.
//

import AppKit

enum AboutBox {
    /// Credit for the 3D model, labelled as AI-generated.
    nonisolated static let modelCredit =
        "3D lizard model AI-generated (CGTrader AI: Flux 2 Pro image → Tripo3D), rigged in Blender."

    nonisolated static let tagline = "An Asian water monitor that roams your desktop."

    static func show() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let credits = NSMutableAttributedString(
            string: tagline + "\n\n",
            attributes: [.font: small, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
        credits.append(NSAttributedString(
            string: modelCredit,
            attributes: [.font: small, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]))

        var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: credits]
        if let icon = placeholderIcon() { options[.applicationIcon] = icon }

        // A menu-bar-only app isn't active, so bring the panel to the front.
        NSApplication.shared.activate()
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
    }

    /// Placeholder icon until the real app icon (Phase 6): the lizard symbol in green.
    private static func placeholderIcon() -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 64, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemGreen]))
        return NSImage(systemSymbolName: "lizard.fill", accessibilityDescription: "Monitor Lizard")?
            .withSymbolConfiguration(config)
    }
}
