import CoreGraphics
import Dispatch
import Foundation
import Metal
import os
import simd

/// What `CatFurShader` needs to know about one cat in one frame. The order matches its `Cat` struct, all in head radii.
struct CatFrame {
    var frame = SIMD4<Float>.zero, size = SIMD4<Float>.zero, facing = SIMD4<Float>.zero
    var chest = SIMD4<Float>.zero, hip = SIMD4<Float>.zero, pose = SIMD4<Float>.zero
    var head = SIMD4<Float>.zero, headShape = SIMD4<Float>.zero, muzzle = SIMD4<Float>.zero, ears = SIMD4<Float>.zero
    var legs: [SIMD4<Float>] = []
    var arm = [SIMD4<Float>](repeating: .zero, count: 3)
    var tail: [SIMD4<Float>] = []
    var neck = SIMD4<Float>.zero, bell = SIMD4<Float>.zero
    var colors: [SIMD4<Float>] = []

    var packed: [SIMD4<Float>] {
        [frame, size, facing, chest, hip, pose, head, headShape, muzzle, ears] + legs + arm + tail + [neck, bell] + colors
    }

    static func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat = 0) -> SIMD4<Float> {
        SIMD4(Float(x), Float(y), Float(z), Float(w))
    }
}

/// Renders the furry cats on the GPU. Nil on a Mac without Metal: the cat is then only its drawn head.
@MainActor
final class CatRenderer {
    static let shared = CatRenderer()
    /// How far a picture reaches around the point between the paws, in head radii.
    static let reach: (side: CGFloat, up: CGFloat, down: CGFloat) = (3.1, 3.7, 0.3)

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let tracing: any MTLComputePipelineState
    private let shrinking: any MTLComputePipelineState
    /// Signals when a picture that took too long is done after all. No new one starts before that.
    private var unfinished: DispatchSemaphore?
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: CatFurShader.source, options: nil)
            guard let trace = library.makeFunction(name: "drawCat"), let shrink = library.makeFunction(name: "shrinkCat") else { return nil }
            tracing = try device.makeComputePipelineState(function: trace)
            shrinking = try device.makeComputePipelineState(function: shrink)
        } catch {
            Logger(subsystem: "local.mnotch", category: "cat").error("Could not compile the cat shader: \(error, privacy: .public)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    /// Nil when the GPU is too busy to finish in time: the caller then shows its last picture once more, and nothing
    /// else in the app waits. `patience` is in seconds.
    /// `floor` is the point between the paws in the picture, in pixels from its top left corner.
    func image(of cat: CatFrame, width: Int, height: Int, floor: CGPoint, pixelsPerRadius: CGFloat, isArm: Bool, patience: TimeInterval) -> CGImage? {
        if let unfinished {
            guard unfinished.wait(timeout: .now() + patience) == .success else { return nil }
            self.unfinished = nil
        }
        var cat = cat
        let samples = pixelsPerRadius < 14 ? 3 : pixelsPerRadius < 60 ? 2 : 1
        cat.frame = CatFrame.point(floor.x, floor.y, pixelsPerRadius, CGFloat(samples))
        cat.size = SIMD4(Float(width), Float(height), isArm ? 1 : 0, cat.size.w)
        let values = cat.packed
        let length = width * height * 4
        guard width > 0, height > 0, let output = device.makeBuffer(length: length, options: .storageModeShared),
              let light = device.makeBuffer(length: length * 2 * samples * samples, options: .storageModePrivate),
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        encoder.setComputePipelineState(tracing)
        encoder.setBytes(values, length: values.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setBuffer(light, offset: 0, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        let group = MTLSize(width: 8, height: 8, depth: 1)
        encoder.dispatchThreads(MTLSize(width: width * samples, height: height * samples, depth: 1), threadsPerThreadgroup: group)
        encoder.setComputePipelineState(shrinking)
        encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1), threadsPerThreadgroup: group)
        encoder.endEncoding()
        let done = DispatchSemaphore(value: 0)
        commands.addCompletedHandler { @Sendable _ in done.signal() }
        commands.commit()
        guard done.wait(timeout: .now() + patience) == .success else {
            unfinished = done
            return nil
        }
        guard commands.error == nil, let data = CGDataProvider(data: Data(bytes: output.contents(), count: length) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
