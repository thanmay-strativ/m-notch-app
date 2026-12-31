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
    var tail: [SIMD4<Float>] = []
    var neck = SIMD4<Float>.zero, bell = SIMD4<Float>.zero
    var colors: [SIMD4<Float>] = []

    var packed: [SIMD4<Float>] {
        [frame, size, facing, chest, hip, pose, head, headShape, muzzle, ears] + legs + tail + [neck, bell] + colors
    }

    /// Where the raised paw shows in the picture, in head radii with y down, and how far it is up. The camera looks down a little.
    var raisedPaw: SIMD4<Float>? {
        guard size.z > 0 else { return nil }
        let paw = legs[8], depth = paw.x * facing.y + paw.z * facing.w
        return SIMD4(paw.x * facing.x + paw.z * facing.z, 0.13 * depth - paw.y, depth, size.z)
    }

    static func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat = 0) -> SIMD4<Float> {
        SIMD4(Float(x), Float(y), Float(z), Float(w))
    }
}

/// Renders the furry cats on the GPU. Nil without Metal, and then no cat shows. Every Mac that runs macOS 15 has it.
@MainActor
final class CatRenderer {
    static let shared = CatRenderer()
    /// How far a picture reaches around the point between the paws, in head radii.
    static let reach: (side: CGFloat, up: CGFloat, down: CGFloat) = (3.1, 3.7, 0.3)

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let tracing: any MTLComputePipelineState
    private let shrinking: any MTLComputePipelineState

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

    /// Starts drawing one frame and returns at once. `floor` is the point between the paws in the picture, in pixels
    /// from its top left corner.
    func start(_ cat: CatFrame, width: Int, height: Int, floor: CGPoint, pixelsPerRadius: CGFloat) -> CatRender? {
        let samples = pixelsPerRadius < 14 ? 3 : pixelsPerRadius < 60 ? 2 : 1
        let length = width * height * 4
        guard width > 0, height > 0, let output = device.makeBuffer(length: length, options: .storageModeShared),
              let light = device.makeBuffer(length: length * 2 * samples * samples, options: .storageModePrivate),
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        var cat = cat
        cat.frame = CatFrame.point(floor.x, floor.y, pixelsPerRadius, CGFloat(samples))
        (cat.size.x, cat.size.y) = (Float(width), Float(height))
        let values = cat.packed
        encoder.setComputePipelineState(tracing)
        encoder.setBytes(values, length: values.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setBuffer(light, offset: 0, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        let group = MTLSize(width: 8, height: 8, depth: 1)
        encoder.dispatchThreads(MTLSize(width: width * samples, height: height * samples, depth: 1), threadsPerThreadgroup: group)
        encoder.setComputePipelineState(shrinking)
        encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1), threadsPerThreadgroup: group)
        encoder.endEncoding()
        return CatRender(commands: commands, output: output, width: width, height: height)
    }
}

/// One frame of fur on its way from the GPU.
@MainActor
final class CatRender {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private let commands: any MTLCommandBuffer
    private let output: any MTLBuffer
    private let width: Int, height: Int
    private let done = DispatchSemaphore(value: 0)

    fileprivate init(commands: any MTLCommandBuffer, output: any MTLBuffer, width: Int, height: Int) {
        (self.commands, self.output, self.width, self.height) = (commands, output, width, height)
        commands.addCompletedHandler { @Sendable [done] _ in done.signal() }
        commands.commit()
    }

    /// Waits for at most `patience` seconds; 0 only looks. True from then on.
    func isReady(patience: TimeInterval) -> Bool {
        guard done.wait(timeout: .now() + patience) == .success else { return false }
        done.signal()
        return true
    }

    /// The cat. Nil when the GPU failed. Only when `isReady`.
    var picture: CGImage? {
        guard commands.error == nil, let data = CGDataProvider(data: Data(bytes: output.contents(), count: output.length) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: Self.colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
