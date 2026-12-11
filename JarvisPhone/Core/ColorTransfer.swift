import ARKit
import CoreImage
import SceneKit
import UIKit

enum ColorTransferCommand: Equatable {
    case pick, paint, cancel, light

    static func parse(_ text: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(text)
        if s.range(of: #"^(?:pega|pegue|pegar|captura|capture|capturar|copia|copie|copiar|pinca|pincar) (?:essa |esta |a )?cor(?: (?:da|do|dessa|desse|desta|deste|de) [a-z ]+| aqui)?$"#, options: .regularExpression) != nil { return .pick }
        if s.range(of: #"^(?:pinta|pinte|pintar|deixa|troca|muda) (?:a |essa |esta )?(?:cor da )?parede (?:com |pela |na |da )?(?:a )?cor (?:da|do|dessa|desse) [a-z ]+$"#, options: .regularExpression) != nil { return .pick }
        if ["conta gotas", "abrir conta gotas", "modo conta gotas", "modo cor", "modo cores", "copiar cor", "pega a cor"].contains(s) { return .pick }
        if ["cancelar cor", "cancela a cor", "cancelar a cor", "cancelar conta gotas", "solta a cor", "descarta essa cor", "modo livre", "mao livre", "libera minha mao", "sair do modo cor"].contains(s) { return .cancel }
        if s.range(of: #"^(?:joga|jogue|aplica|aplique|aplicar|pinta|pinte|coloca|coloque|solta|solte) (?:essa|esta|a) cor (?:na|nessa|nesta) (?:parede|luz|lampada|luminaria)$"#, options: .regularExpression) != nil {
            return s.hasSuffix("parede") ? .paint : .light
        }
        return nil
    }
}

struct CameraSwatch: Equatable {
    let red: Int
    let green: Int
    let blue: Int
    init(_ red: Int, _ green: Int, _ blue: Int) {
        self.red = red; self.green = green; self.blue = blue
    }
    init?(style: String) {
        guard style.hasPrefix("#"), style.utf8.count == 7,
              style.dropFirst().allSatisfy({ $0.isHexDigit }), let rgb = UInt32(style.dropFirst(), radix: 16) else { return nil }
        self.init(Int(rgb >> 16), Int((rgb >> 8) & 255), Int(rgb & 255))
    }
    var style: String { String(format: "#%02X%02X%02X", red, green, blue) }
    var uiColor: UIColor { UIColor(red: CGFloat(red)/255, green: CGFloat(green)/255, blue: CGFloat(blue)/255, alpha: 1) }
    static func representative(_ pixels: [Self]) -> Self? {
        guard !pixels.isEmpty else { return nil }
        let mid = pixels.count/2
        return Self(pixels.map(\.red).sorted()[mid], pixels.map(\.green).sorted()[mid], pixels.map(\.blue).sorted()[mid])
    }
}

struct ColorCarryGesture {
    enum Event: Equatable { case pick, drop }
    private var opened = false
    private var down = false
    private var began: Double?
    private var sampled = false
    private var last = -Double.infinity

    mutating func update(ratio: Double, time: Double) -> Event? {
        guard time.isFinite else { opened=false; down=false; began=nil; return nil }
        if !ratio.isFinite || time < last || time-last > 0.45 {
            opened = false; down = false; began = nil
        }
        last = time
        guard ratio.isFinite else { return nil }
        if ratio > 0.48 {
            opened = true; began = nil
            let release = down
            down = false
            return release ? .drop : nil
        }
        guard opened, ratio < 0.28, !down else {
            if ratio >= 0.28 { began = nil }
            return nil
        }
        if began == nil { began = time }
        guard time-(began ?? time) >= 0.12 else { return nil }
        down = true
        if sampled { return nil }
        sampled = true
        return .pick
    }
}

/// Sample the camera buffer that produced the hand observation. Cropping before Vision's
/// contrast enhancement preserves the perceived shirt colour; Core Image applies the
/// camera buffer's actual YCbCr matrix and colour space.
enum ColorSampler {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static func imagePoint(_ point: CGPoint, size: CGSize, display: CGAffineTransform) -> CGPoint? {
        guard size.width > 0, size.height > 0, CGRect(origin: .zero, size: size).contains(point) else { return nil }
        let p = CGPoint(x: point.x/size.width, y: point.y/size.height).applying(display.inverted())
        return (0...1).contains(p.x) && (0...1).contains(p.y) ? p : nil
    }
    static func pointBeyondTip(_ tip: CGPoint, palm: CGPoint, span: Double?, size: CGSize) -> CGPoint? {
        let dx = tip.x-palm.x, dy = tip.y-palm.y, d = hypot(dx,dy)
        guard d > 2 else { return nil }
        let offset = min(48, max(16, CGFloat(span ?? 0.07)*sqrt(size.width*size.height)*0.48))
        let point = CGPoint(x: tip.x + dx/d*offset, y: tip.y + dy/d*offset)
        return CGRect(origin: .zero, size: size).contains(point) ? point : nil
    }
    static func read(_ buffer: CVPixelBuffer, at point: CGPoint) -> CameraSwatch? {
        let image = CIImage(cvPixelBuffer: buffer)
        let x = floor(point.x*image.extent.width), y = floor((1-point.y)*image.extent.height)
        let roi = CGRect(x: x-4, y: y-4, width: 9, height: 9)
        guard image.extent.contains(roi) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 4*81)
        bytes.withUnsafeMutableBytes { raw in
            context.render(image, toBitmap: raw.baseAddress!, rowBytes: 36, bounds: roi, format: .RGBA8, colorSpace: sRGB)
        }
        var sampled: [CameraSwatch] = []
        sampled.reserveCapacity(81)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let red = Int(bytes[index])
            let green = Int(bytes[index+1])
            let blue = Int(bytes[index+2])
            sampled.append(CameraSwatch(red, green, blue))
        }
        return CameraSwatch.representative(sampled)
    }
}


/// ARPlaneGeometry already provides a triangulated boundary. Preserve that shape
/// and remove overlapping door/window anchors when classified mesh is unavailable.
enum ColorPlanePatch {
    /// The release ray is the origin in wall coordinates. Co-planar triangles
    /// around a doorway do not prove that the opening itself can be painted.
    static func containsDrop(_ triangle: [SIMD2<Float>]) -> Bool {
        guard triangle.count == 3 else { return false }
        let winding = (0..<3).map { i in
            let a = triangle[i], b = triangle[(i+1)%3]
            return a.x*b.y - a.y*b.x
        }
        return winding.allSatisfy { $0 >= -1e-6 } || winding.allSatisfy { $0 <= 1e-6 }
    }
    static func geometry(plane: ARPlaneAnchor, hit: SIMD4<Float>, neighbours: [ARPlaneAnchor]) -> SCNGeometry? {
        let base = plane.geometry
        let vertices = base.vertices
        let indices = base.triangleIndices
        guard indices.count == base.triangleCount * 3 else { return nil }
        var triangles: [[SIMD2<Float>]] = []
        for i in 0..<base.triangleCount {
            let tri = (0..<3).map { Int(indices[i*3+$0]) }
            guard tri.allSatisfy({ vertices.indices.contains($0) }) else { return nil }
            triangles.append(tri.map { SIMD2(vertices[$0].x, vertices[$0].z) })
        }
        let local = simd_inverse(plane.transform)
        let holes = neighbours.compactMap { other -> WallOpening? in
            guard other.classification == .door || other.classification == .window else { return nil }
            let transform = local * other.transform
            guard abs(transform.columns.1.y) > 0.94 else { return nil }
            let points = other.geometry.boundaryVertices.map { transform * SIMD4($0, 1) }
            guard !points.isEmpty, points.allSatisfy({ abs($0.y) < 0.18 }) else { return nil }
            let uv = points.map { SIMD2($0.x, $0.z) }
            let low = uv.dropFirst().reduce(uv[0]) { simd_min($0,$1) }
            let high = uv.dropFirst().reduce(uv[0]) { simd_max($0,$1) }
            return WallOpening(low, high)
        }
        let localHit = local * hit
        let drop = SIMD2(localHit.x, localHit.z)
        guard !holes.contains(where: { $0.contains(drop) }) else { return nil }
        let clipped = MeasuredWall.cut(triangles, openings: holes)
        guard clipped.contains(where: { containsDrop($0.map { $0-drop }) }) else { return nil }
        let points = clipped.flatMap { $0 }
        guard points.count >= 3 else { return nil }
        let normals = [SCNVector3](repeating: SCNVector3(0,1,0), count: points.count)
        let elements = SCNGeometryElement(indices:Array(0..<Int32(points.count)),primitiveType:.triangles)
        return SCNGeometry(sources:[SCNGeometrySource(vertices:points.map { SCNVector3($0.x,0,$0.y) }),
                                    SCNGeometrySource(normals:normals),
                                    SCNGeometrySource(textureCoordinates:points.map { CGPoint(x:CGFloat($0.x), y:CGFloat($0.y)) })],
                           elements:[elements])
    }
}
