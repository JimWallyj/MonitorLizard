//
//  WallpaperColorsTests.swift
//  MonitorLizardTests
//
//  Version 2 step 1: average colours of a picture.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct WallpaperColorsTests {

    /// 80 × 80: top half red, bottom left green, bottom right blue.
    private func picture() throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 320,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ rect: CGRect) {
            context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            context.fill(rect)
        }
        fill(1, 0, 0, CGRect(x: 0, y: 40, width: 80, height: 40))      // y runs up from the bottom
        fill(0, 1, 0, CGRect(x: 0, y: 0, width: 40, height: 40))
        fill(0, 0, 1, CGRect(x: 40, y: 0, width: 40, height: 40))
        return try #require(context.makeImage())
    }

    @Test func gridIsTopRowFirstLeftToRight() throws {
        let grid = WallpaperColors.grid(of: try picture(), columns: 2, rows: 2)
        try #require(grid.count == 2 && grid.allSatisfy { $0.count == 2 })
        #expect(grid[0][0].red > 0.9 && grid[0][1].red > 0.9)
        #expect(grid[1][0].green > 0.9 && grid[1][0].red < 0.1)
        #expect(grid[1][1].blue > 0.9 && grid[1][1].red < 0.1)
    }

    @Test func noAreasGivesNoColours() throws {
        #expect(WallpaperColors.grid(of: try picture(), columns: 0, rows: 2).isEmpty)
    }
}
