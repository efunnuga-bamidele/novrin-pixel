import CoreGraphics
import Foundation
import Metal
import PixelCore
import QuartzCore

/// How the canvas lies in the view. `scale` is how many dots of the screen one dot of the canvas is wide: a whole number, or one part of it.
struct Camera: Equatable {
    static let steps: [Double] = [1 / 8, 1 / 6, 1 / 5, 1 / 4, 1 / 3, 1 / 2] + [1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 56, 64, 80, 96, 128, 160].map(Double.init)
    var scale = 8.0
    /// Where the upper left corner of the canvas is, in dots of the screen. Always whole.
    var x = 0.0, y = 0.0
    /// The size of the view in dots of the screen.
    var width = 100.0, height = 100.0

    static func step(_ s: Double, _ by: Int) -> Double { let i = steps.indices.min { abs(steps[$0] - s) < abs(steps[$1] - s) }!; return steps[min(max(i + by, 0), steps.count - 1)] }
    static func near(_ s: Double) -> Double { steps.min { abs(log($0 / s)) < abs(log($1 / s)) }! }
    func at(_ px: Double, _ py: Double) -> (x: Double, y: Double) { ((px - x) / scale, (py - y) / scale) }
    mutating func zoom(to s: Double, _ px: Double, _ py: Double) { let p = at(px, py); scale = s; x = (px - p.x * s).rounded(); y = (py - p.y * s).rounded() }
    mutating func fit(_ w: Int, _ h: Int) {
        let room = min((width - 24) / Double(w), (height - 24) / Double(h))
        scale = Self.steps.last { $0 <= room } ?? Self.steps[0]
        x = ((width - Double(w) * scale) / 2).rounded(); y = ((height - Double(h) * scale) / 2).rounded()
    }
    /// A part of the canvas always stays in sight.
    mutating func hold(_ w: Int, _ h: Int) {
        let rx = min(60, width / 3), ry = min(60, height / 3)
        x = min(max(x, rx - Double(w) * scale), width - rx).rounded(); y = min(max(y, ry - Double(h) * scale), height - ry).rounded()
    }
}

/// Keeps the frame that is seen, as colours and on the graphics card, and draws it. Used by the main thread.
final class Screen {
    struct Style: Equatable { var ground: Float = 0.5, showsDots = true, tile: (Int, Int)?, isRepeated = false, backing = 2.0
        static func == (a: Style, b: Style) -> Bool { a.ground == b.ground && a.showsDots == b.showsDots && a.tile?.0 == b.tile?.0 && a.tile?.1 == b.tile?.1 && a.isRepeated == b.isRepeated && a.backing == b.backing }
    }
    private let device: any MTLDevice, queue: any MTLCommandQueue, state: any MTLRenderPipelineState, none: any MTLTexture
    static let format = MTLPixelFormat.bgra8Unorm
    let render = Render()
    private struct Copy { var texture: any MTLTexture, stale: Set<Int> }
    /// The card may still read one while the next is filled.
    private var ring: [Copy] = [], at = 0
    private let free = DispatchSemaphore(value: 3)
    private var onion: (any MTLTexture)?, choice: (any MTLTexture)?, chosen: UInt64?, hasChoice = false, skin: [UInt32]?
    /// How often something was drawn, for tests.
    private(set) var draws = 0
    #if DEBUG
    /// Tests read back what went to the screen.
    static let canProve = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"] != nil
    var wantsProof = false
    private(set) var proof: [UInt32] = []
    #else
    static let canProve = false
    #endif

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Out { float4 position [[position]]; };
    vertex Out whole(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); return { float4(p * 2 - 1, 0, 1) }; }
    // u0: corner x, y, scale, backing · u1: width, height, ground, repeated · u2: grid of dots, tile width, tile height, has onion · u3: has choice, side of the checks
    static float3 look(int2 c, int2 size, constant float4* u, texture2d<float> dots, texture2d<float> skin) {
        int k = int(u[3].y);
        float g = (((c.x / k) + (c.y / k)) & 1) == 0 ? 0.93 : 0.82;
        float3 col = float3(g);
        if (u[2].w > 0) { float4 o = skin.read(uint2(c)); col = o.rgb + col * (1 - o.a); }
        float4 d = dots.read(uint2(c));
        return mix(col, d.rgb, d.a);
    }
    static bool held(int2 c, int2 size, texture2d<float> choice) { return c.x >= 0 && c.y >= 0 && c.x < size.x && c.y < size.y && choice.read(uint2(c)).r > 0; }
    fragment float4 show(Out in [[stage_in]], constant float4* u [[buffer(0)]], texture2d<float> dots [[texture(0)]], texture2d<float> skin [[texture(1)]], texture2d<float> choice [[texture(2)]]) {
        float2 q = floor(in.position.xy) - u[0].xy;
        float scale = u[0].z, backing = u[0].w;
        int2 size = int2(u[1].xy);
        float2 whole = float2(size) * scale;
        bool inside = q.x >= 0 && q.y >= 0 && q.x < whole.x && q.y < whole.y;
        float3 c = float3(u[1].z);
        if (inside || u[1].w > 0) {
            if (scale >= 1) {
                int2 p = int2(floor(q / scale)), w = ((p % size) + size) % size;
                c = look(w, size, u, dots, skin);
                int2 r = int2(q - float2(p) * scale), tile = int2(u[2].yz);
                bool isTile = tile.x > 0 && ((p.x % tile.x == 0 && r.x == 0) || (p.y % tile.y == 0 && r.y == 0));
                bool isDot = u[2].x > 0 && scale / backing >= 5 && (r.x == 0 || r.y == 0);
                if (inside && (isTile || isDot) && p.x + r.x > 0 && p.y + r.y > 0) {
                    float light = dot(c, float3(0.3, 0.59, 0.11));
                    c = isTile ? mix(c, light > 0.5 ? float3(0.05, 0.25, 0.75) : float3(0.55, 0.8, 1), 0.55) : mix(c, float3(light > 0.5 ? 0 : 1), 0.14);
                }
            } else {
                // Smaller than real: the mean of the dots under this one
                int n = int(round(1 / scale));
                int2 from = int2(floor(q)) * n;
                float3 sum = 0;
                for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { int2 p = from + int2(x, y); sum += look(inside ? min(p, size - 1) : ((p % size) + size) % size, size, u, dots, skin); }
                c = sum / float(n * n);
            }
            if (!inside) c = mix(c, float3(u[1].z), 0.35);
        }
        float2 e = max(-q - 0.5, q + 0.5 - whole);
        float away = max(e.x, e.y);
        if (away > 0 && away < backing) c = float3(0.08);
        else if (away > 0 && u[1].w == 0) c *= 1 - 0.28 * exp(-length(max(e, 0.0)) / backing / 6);
        if (u[3].x > 0) {
            // The line lies on the border between chosen and not chosen
            float2 o = float2(max(1.0, backing * 0.5));
            int2 a = int2(floor((q - o) / scale)), b = int2(floor((q + o) / scale));
            bool v = held(a, size, choice), w = held(int2(b.x, a.y), size, choice), x = held(int2(a.x, b.y), size, choice), y = held(b, size, choice);
            if (!(v == w && w == x && x == y)) c = fract((q.x + q.y) / (8 * backing)) < 0.5 ? float3(0.04) : float3(1);
        }
        return float4(c, 1);
    }
    """
    init?(_ d: any MTLDevice) {
        guard let q = d.makeCommandQueue(), let l = try? d.makeLibrary(source: Self.source, options: nil) else { return nil }
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = l.makeFunction(name: "whole"); p.fragmentFunction = l.makeFunction(name: "show"); p.colorAttachments[0].pixelFormat = Self.format
        guard let s = try? d.makeRenderPipelineState(descriptor: p), let n = Self.texture(d, 1, 1, .rgba8Unorm) else { return nil }
        device = d; queue = q; state = s; none = n
    }
    private static func texture(_ d: any MTLDevice, _ w: Int, _ h: Int, _ f: MTLPixelFormat) -> (any MTLTexture)? {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
        t.usage = .shaderRead; t.storageMode = .shared
        return d.makeTexture(descriptor: t)
    }

    // MARK: What is seen

    func show(_ s: Sprite, _ frame: Int, live: Live? = nil) {
        let blocks = render.show(s, frame: frame, live: live)
        if ring.first?.texture.width != s.width || ring.first?.texture.height != s.height {
            ring = (0..<3).compactMap { _ in Self.texture(device, s.width, s.height, .rgba8Unorm).map { Copy(texture: $0, stale: Set(0..<((s.width + Block.side - 1) / Block.side * ((s.height + Block.side - 1) / Block.side)))) } }
            onion = nil; skin = nil; choice = nil; chosen = nil; hasChoice = false
        } else { for i in ring.indices { ring[i].stale.formUnion(blocks) } }
        if let c = s.choice {
            guard chosen != c.id else { return }
            // A new one each time: the card may still read the old one
            choice = Self.texture(device, s.width, s.height, .r8Unorm)
            let b = c.flat().map { $0 == 0 ? UInt8(0) : 255 }
            choice?.replace(region: MTLRegionMake2D(0, 0, s.width, s.height), mipmapLevel: 0, withBytes: b, bytesPerRow: s.width)
            chosen = c.id; hasChoice = true
        } else { hasChoice = false; chosen = nil }
    }
    /// Pale frames below the picture, with the strength multiplied in.
    func show(onion o: [UInt32]?, _ w: Int, _ h: Int) {
        guard let o, w == render.width, h == render.height else { onion = nil; skin = nil; return }
        if o == skin { return }
        skin = o
        onion = Self.texture(device, w, h, .rgba8Unorm)
        onion?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: o, bytesPerRow: w * 4)
    }
    private func fill() {
        at = (at + 1) % max(ring.count, 1)
        guard ring.indices.contains(at) else { return }
        let w = render.width
        render.dots.withUnsafeBufferPointer { d in
            guard let p = d.baseAddress else { return }
            for i in ring[at].stale { let b = render.box(of: i); if !b.isEmpty { ring[at].texture.replace(region: MTLRegionMake2D(b.x0, b.y0, b.width, b.height), mipmapLevel: 0, withBytes: p + b.y0 * w + b.x0, bytesPerRow: w * 4) } }
        }
        ring[at].stale = []
    }
    private func encode(_ b: any MTLCommandBuffer, _ to: any MTLTexture, _ c: Camera, _ s: Style) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = to; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let e = b.makeRenderCommandEncoder(descriptor: pass) else { return }
        // Checks of about eight points
        var side = 1.0
        while side * c.scale < 7 * s.backing, side < 512 { side *= 2 }
        let t = s.tile.map { Double(min($0.0, $0.1)) * c.scale / s.backing >= 6 ? $0 : (0, 0) } ?? (0, 0)
        var u = [SIMD4<Float>(Float(c.x), Float(c.y), Float(c.scale), Float(s.backing)), SIMD4(Float(render.width), Float(render.height), s.ground, s.isRepeated ? 1 : 0), SIMD4(s.showsDots ? 1 : 0, Float(t.0), Float(t.1), onion == nil ? 0 : 1), SIMD4(hasChoice && choice != nil ? 1 : 0, Float(side), 0, 0)]
        e.setRenderPipelineState(state)
        e.setFragmentBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
        e.setFragmentTexture(ring[at].texture, index: 0); e.setFragmentTexture(onion ?? none, index: 1); e.setFragmentTexture(choice ?? none, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }
    /// False when the card is busy; ask again a little later.
    func draw(_ l: CAMetalLayer, _ c: Camera, _ s: Style) -> Bool {
        guard !ring.isEmpty else { return true }
        guard free.wait(timeout: .now()) == .success else { return false }
        guard let d = l.nextDrawable(), let b = queue.makeCommandBuffer() else { free.signal(); return false }
        fill()
        encode(b, d.texture, c, s)
        #if DEBUG
        let w = d.texture.width, h = d.texture.height, row = (w * 4 + 255) / 256 * 256
        let back = wantsProof ? device.makeBuffer(length: row * h, options: .storageModeShared) : nil
        if let back, let e = b.makeBlitCommandEncoder() { e.copy(from: d.texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1), to: back, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * h); e.endEncoding() }
        #endif
        b.present(d)
        b.addCompletedHandler { [free] _ in free.signal() }
        b.commit()
        #if DEBUG
        if let back { b.waitUntilCompleted(); proof = (0..<h).flatMap { y in Array(UnsafeBufferPointer(start: back.contents().advanced(by: y * row).assumingMemoryBound(to: UInt32.self), count: w)) } }
        #endif
        draws += 1
        return true
    }
    /// The same as a picture, for windows that nobody sees, and to measure the whole way of a dot.
    func image(_ c: Camera, _ s: Style) -> CGImage? {
        guard var p = dots(c, s) else { return nil }
        for i in p.indices { let v = p[i]; p[i] = (v >> 16 & 255) | (v & 0xFF00) | (v & 255) << 16 | 255 << 24 }
        return Self.picture(p, Int(c.width), Int(c.height))
    }
    func dots(_ c: Camera, _ s: Style) -> [UInt32]? {
        let w = Int(c.width), h = Int(c.height)
        guard w > 0, h > 0, !ring.isEmpty else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let b = queue.makeCommandBuffer() else { return nil }
        fill()
        encode(b, t, c, s)
        b.commit(); b.waitUntilCompleted()
        draws += 1
        var p = [UInt32](repeating: 0, count: w * h)
        t.getBytes(&p, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return p
    }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    nonisolated static func picture(_ dots: [UInt32], _ w: Int, _ h: Int) -> CGImage? {
        guard dots.count == w * h, w > 0, let from = CGDataProvider(data: dots.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: from, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
