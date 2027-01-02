//
//  SkinFilter.swift
//  MonitorLizard
//
//  Version 2 step 3c: lets the wallpaper show through the chameleon's green
//  skin, so he takes on the colours behind him. The app never sees the
//  wallpaper: it only makes those parts of the picture partly see-through, and
//  macOS puts the picture over the desktop as usual.
//
//  A small step after the 3D drawing looks at each dot. Where the skin is green,
//  most of its own colour goes and the background comes through, darkened by the
//  skin's own light and shade, so the scales and the roundness of the body stay.
//  Orange, yellow, eyes, helmet rim and spikes stay solid.
//

import Foundation
import Metal

nonisolated final class SkinFilter: @unchecked Sendable {      // Metal's queue and pipeline are thread-safe

    /// How much of the green skin's own colour gives way (0…1).
    /// All of it (chosen by the developer, 2027-01-01, after trying it on many wallpapers).
    static let defaultAmount = 1.0

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState

    init?(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            guard let function = library.makeFunction(name: "seeThroughSkin") else { return nil }
            pipeline = try device.makeComputePipelineState(function: function)
        } catch {
            TestControls.log("Monitor Lizard: couldn't make the see-through skin: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    /// A texture for RealityKit to draw into, and the same texture as plain values for the filter to read.
    func makeCanvas(side: Int) -> (drawing: any MTLTexture, reading: any MTLTexture)? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: side, height: side,
                                                         mipmapped: false)
        d.usage = [.renderTarget, .shaderRead, .pixelFormatView]
        d.storageMode = .private
        guard let drawing = device.makeTexture(descriptor: d),
              let reading = drawing.makeTextureView(pixelFormat: .bgra8Unorm) else { return nil }
        return (drawing, reading)
    }

    /// Filters `from` into `to` (both `bgra8Unorm`). Returns the work, ready to present or commit.
    func prepare(from: any MTLTexture, to: any MTLTexture, amount: Float) -> (any MTLCommandBuffer)? {
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return nil }
        var amount = min(max(amount, 0), 1)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(from, index: 0)
        encoder.setTexture(to, index: 1)
        encoder.setBytes(&amount, length: MemoryLayout<Float>.size, index: 0)
        encoder.dispatchThreads(MTLSize(width: min(from.width, to.width), height: min(from.height, to.height), depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        return buffer
    }

    /// Compiled when first used (a few lines, so it takes no noticeable time).
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    kernel void seeThroughSkin(texture2d<float, access::read> drawn [[texture(0)]],
                               texture2d<float, access::write> shown [[texture(1)]],
                               constant float &amount [[buffer(0)]],
                               uint2 at [[thread_position_in_grid]]) {
        float4 dot = drawn.read(at);                     // colour already multiplied by alpha
        if (dot.a < 0.004) { shown.write(dot, at); return; }
        float3 skin = dot.rgb / dot.a;
        // How green: 0 for orange, yellow, grey and brown; 1 for clear green.
        float green = (skin.g - max(skin.r, 0.95 * skin.b)) / max(skin.g, 0.001);
        float through = smoothstep(0.03, 0.28, green) * amount;
        // The skin's own light and shade, kept as a darkening of what comes through (and a
        // little shine on the brightest scales).
        float bright = max(skin.r, max(skin.g, skin.b));
        float light = 0.16 + 1.25 * bright;
        float passes = 0.9 * min(light, 0.92);
        float shine = clamp(light - 0.92, 0.0, 0.5) * 0.5;
        float alpha = dot.a * (1.0 - through * passes);
        // Step 4: a faint sheen of his own, so he stays whole on a black wallpaper (without it
        // his green skin vanished there and his feet looked detached).
        float3 sheen = dot.a * (shine + 0.15 * bright * bright) + 0.18 * dot.rgb;
        float3 colour = dot.rgb * (1.0 - through) + through * sheen;
        shown.write(float4(min(colour, float3(alpha)), alpha), at);
    }
    """
}
