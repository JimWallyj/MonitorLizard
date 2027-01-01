//
//  WallpaperColors.swift
//  MonitorLizard
//
//  Version 2 step 1: average colours of a picture, in a grid of areas. The
//  chameleon will use these to match the wallpaper around it.
//

import CoreGraphics

nonisolated enum WallpaperColors {

    struct RGB: Equatable, Sendable {
        var red: Double, green: Double, blue: Double      // sRGB, 0…1
    }

    /// The picture's average colours, row by row from the top, each row left to right.
    /// Empty if the picture can't be drawn.
    static func grid(of image: CGImage, columns: Int, rows: Int) -> [[RGB]] {
        guard columns > 0, rows > 0 else { return [] }
        let samples = 16                                  // per area, each way
        let width = columns * samples, height = rows * samples
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        return (0..<rows).map { row in
            (0..<columns).map { column in
                var red = 0, green = 0, blue = 0
                for y in (row * samples)..<((row + 1) * samples) {
                    for x in (column * samples)..<((column + 1) * samples) {
                        let i = (y * width + x) * 4
                        red += Int(bytes[i]); green += Int(bytes[i + 1]); blue += Int(bytes[i + 2])
                    }
                }
                let total = Double(samples * samples * 255)
                return RGB(red: Double(red) / total, green: Double(green) / total, blue: Double(blue) / total)
            }
        }
    }
}
