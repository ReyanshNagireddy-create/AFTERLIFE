import CoreGraphics
import Metal
import simd

/// What one picture of the landscape needs, apart from its size.
struct SkyShot: Equatable, Sendable {
    var configuration: SkyConfiguration
    /// Where the water starts, as a share of the height from the bottom.
    var waterline: Float = 0.52
    var tilt = SIMD2<Float>(0, 0)
    var seconds: Double = 20
    var detail: Float = 2
    var ring: SkyRing?
}

/// A band of light around the session's time. Positions are shares of the picture's height.
struct SkyRing: Equatable, Sendable {
    var center = SIMD2<Float>(0.5, 0.67)
    var radius: Float = 0.155
    var progress: Float = 0
    var strength: Float = 1
    var sparks: Int = 14
    var burst: Float = 0
}

/// Draws the landscape. One is shared by the whole app, so the shader is compiled once and the
/// mountains are traced once for each size.
final class SkyRenderer: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let terrain: any MTLRenderPipelineState
    private let scene: any MTLRenderPipelineState
    private let lock = NSLock()
    private var lands: [Land] = []

    /// The mountain range. Fixed, so the place always looks like the same place.
    static let seed: Float = 7
    static let format = MTLPixelFormat.bgra8Unorm

    private struct Land { var width: Int, height: Int, waterline: Float; var shape: any MTLTexture, detail: any MTLTexture, cover: any MTLTexture }

    private init(device: any MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw SkyError.unavailable }
        self.queue = queue
        let library = try device.makeLibrary(source: SkyShader.source, options: nil)
        func pipeline(_ name: String, _ formats: [MTLPixelFormat]) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "cover")
            descriptor.fragmentFunction = library.makeFunction(name: name)
            for (index, format) in formats.enumerated() { descriptor.colorAttachments[index].pixelFormat = format }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        terrain = try pipeline("terrain", [.rgba16Float, .rgba16Float, .r8Unorm])
        scene = try pipeline("scene", [Self.format])
    }

    enum SkyError: Error { case unavailable }

    private static let shared = Task.detached(priority: .userInitiated) { () -> SkyRenderer? in
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? SkyRenderer(device: device)
    }
    /// Nil when the phone can't draw it. The app then shows a plain gradient of the same colors.
    static func load() async -> SkyRenderer? { await shared.value }

    // MARK: Drawing

    /// Adds one picture to `buffer`. The first picture at a new size also traces the mountains.
    func encode(_ shot: SkyShot, into target: any MTLTexture, buffer: any MTLCommandBuffer) {
        guard let land = land(width: target.width, height: target.height, waterline: shot.waterline) else { return }
        var uniforms = uniforms(shot, width: target.width, height: target.height)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(scene)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        encoder.setFragmentTexture(land.shape, index: 0)
        encoder.setFragmentTexture(land.detail, index: 1)
        encoder.setFragmentTexture(land.cover, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// A still picture, for cards, recaps and shared images. Slow the first time at each size, so
    /// call it away from the main thread.
    func still(_ shot: SkyShot, width: Int, height: Int) -> CGImage? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer() else { return nil }
        encode(shot, into: target, buffer: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info), let data = context.data else { return nil }
        target.getBytes(data, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }

    private func uniforms(_ shot: SkyShot, width: Int, height: Int) -> SkyUniforms {
        var uniforms = SkyUniforms(shot.configuration)
        uniforms.frame = [Float(width), Float(height), Float(shot.seconds.truncatingRemainder(dividingBy: 36_000)), Self.seed]
        uniforms.camera = [shot.tilt.x, shot.tilt.y, shot.waterline, shot.detail]
        if let ring = shot.ring {
            uniforms.ring = [ring.center.x, ring.center.y, ring.radius, ring.progress]
            uniforms.ringLook = [ring.strength, Float(ring.sparks), ring.burst, 0]
        }
        return uniforms
    }

    // MARK: Mountains

    private func land(width: Int, height: Int, waterline: Float) -> Land? {
        lock.lock()
        defer { lock.unlock() }
        if let index = lands.firstIndex(where: { $0.width == width && $0.height == height && $0.waterline == waterline }) {
            let found = lands.remove(at: index)
            lands.append(found)
            return found
        }
        func texture(_ format: MTLPixelFormat) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let shape = texture(.rgba16Float), let detail = texture(.rgba16Float), let cover = texture(.r8Unorm), let buffer = queue.makeCommandBuffer() else { return nil }
        var uniforms = uniforms(SkyShot(configuration: .pure(.midnight), waterline: waterline), width: width, height: height)
        let pass = MTLRenderPassDescriptor()
        for (index, target) in [shape, detail, cover].enumerated() {
            pass.colorAttachments[index].texture = target
            pass.colorAttachments[index].loadAction = .dontCare
            pass.colorAttachments[index].storeAction = .store
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(terrain)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        let land = Land(width: width, height: height, waterline: waterline, shape: shape, detail: detail, cover: cover)
        lands.append(land)
        if lands.count > 4 { lands.removeFirst() }
        return land
    }
}
