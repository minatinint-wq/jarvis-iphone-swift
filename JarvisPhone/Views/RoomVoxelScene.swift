import ARKit
import SceneKit
import UIKit
import simd

/// Scene content in the registered capture's coordinate system. The AR session
/// and map remain owned by Vida Real.
@MainActor final class RoomVoxelScene {
    private static let characterMask = 1 << 20
    private let view: ARSCNView
    private let root = SCNNode()
    private let character = SCNNode()
    private var layout: RoomVoxelLayout?
    private var capture: simd_float4x4?
    private var masks: [SCNNode] = []
    private var protectedRects: [CGRect] = []
    private var dragging = false
    private var hasCharacter = false
    private var lastMove: TimeInterval = 0
    private var lastSpawn: TimeInterval = 0
    private var grabOffset = CGPoint.zero
    private var lastSurface: RoomVoxelLayout.SurfaceKind?
    private var furnitureMarker: SCNNode?
    var onStatus: ((String) -> Void)?
    var enabled: Bool { layout != nil }

    init(view: ARSCNView) {
        self.view = view
        root.name = "RoomVoxel"
        root.isHidden = true
    }

    func start(sourceSHA256: String) -> Bool {
        guard let url = Bundle.main.url(forResource: "RoomVoxelPrivateLayout", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let layout = try? JSONDecoder().decode(RoomVoxelLayout.self, from: data),
              layout.matches(sourceSHA256),
              let transform = SpatialArchive.matrix(layout.captureTransform) else { return false }
        stop()
        self.layout = layout
        capture = transform
        root.addChildNode(Self.buildTerrain(layout))
        character.geometry = Self.buildCharacter()
        character.categoryBitMask = Self.characterMask
        character.isHidden = true
        root.addChildNode(character)
        view.scene.rootNode.addChildNode(root)
        masks = layout.monitors.map { _ in
            let quad = SCNPlane(width: 1, height: 1)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.colorBufferWriteMask = []
            material.writesToDepthBuffer = true
            material.readsFromDepthBuffer = false
            material.isDoubleSided = true
            quad.materials = [material]
            let node = SCNNode(geometry: quad)
            node.name = "RoomVoxelMonitorMask"
            node.renderingOrder = -1000
            node.isHidden = true
            view.scene.rootNode.addChildNode(node)
            return node
        }
        return true
    }

    func stop() {
        suspend()
        root.removeFromParentNode()
        root.childNodes.forEach { $0.removeFromParentNode() }
        masks.forEach { $0.removeFromParentNode() }
        masks.removeAll()
        layout = nil
        capture = nil
        hasCharacter = false
        lastSpawn = 0
        lastSurface = nil
        furnitureMarker?.removeFromParentNode()
        furnitureMarker = nil
    }

    func suspend() {
        dragging = false
        root.isHidden = true
        masks.forEach { $0.isHidden = true }
        protectedRects.removeAll(keepingCapacity: true)
    }

    func resetPlacement() {
        suspend()
        hasCharacter = false
        character.isHidden = true
        lastSurface = nil
        furnitureMarker?.removeFromParentNode()
        furnitureMarker = nil
    }

    func update(roomPose: simd_float4x4?, frame: ARFrame, available: Bool) {
        guard let layout, let capture, let roomPose, available,
              let camera = view.pointOfView else { suspend(); return }
        let transform = roomPose * capture
        let eye = simd_inverse(transform) * frame.camera.transform.columns.3
        guard eye.x >= layout.floor.min.x - 0.25, eye.x <= layout.floor.max.x + 0.25,
              eye.z >= layout.floor.min.z - 0.25, eye.z <= layout.floor.max.z + 0.25 else {
            suspend()
            return
        }
        root.simdTransform = transform
        root.isHidden = false
        updateMonitorMasks(layout.monitors, camera: camera)
        if !hasCharacter && frame.timestamp - lastSpawn >= 0.5 {
            lastSpawn = frame.timestamp
            let point = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.73)
            if let landing = landing(at: point) { move(to: landing) }
        }
    }

    func tap(_ point: CGPoint) {
        guard !hasCharacter, let landing = landing(at: point) else { return }
        move(to: landing)
    }

    func pan(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            let delta = gesture.translation(in: view)
            let start = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
            guard !root.isHidden, hasCharacter, !protectedRects.contains(where: { $0.contains(start) }),
                  view.hitTest(start, options: [.categoryBitMask: Self.characterMask, .firstFoundOnly: true]).first != nil else { return }
            let feet = view.projectPoint(character.worldPosition)
            grabOffset = CGPoint(x: CGFloat(feet.x) - start.x, y: CGFloat(feet.y) - start.y)
            dragging = true
            lastMove = 0
        case .changed, .ended:
            guard dragging, !root.isHidden else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if gesture.state == .ended || now - lastMove >= 1.0 / 30 {
                lastMove = now
                let target = CGPoint(x: point.x + grabOffset.x, y: point.y + grabOffset.y)
                if let landing = landing(at: target) { move(to: landing) }
            }
            if gesture.state == .ended { dragging = false }
        case .cancelled, .failed:
            dragging = false
        default:
            break
        }
    }

    private typealias Landing = (point: SIMD3<Float>, surface: RoomVoxelLayout.SurfaceKind)

    private func landing(at point: CGPoint) -> Landing? {
        guard let layout, !root.isHidden, view.bounds.contains(point),
              !protectedRects.contains(where: { $0.contains(point) }),
              let frame = view.session.currentFrame,
              case .normal = frame.camera.trackingState else { return nil }
        let inverse = simd_inverse(root.simdTransform)
        let depth = depthPoint(at: point, frame: frame)
        if let depth, let hit = validated(depth, layout: layout, inverse: inverse),
           depthSupports(hit.point, frame: frame) { return hit }

        guard let query = view.raycastQuery(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal),
              let first = view.session.raycast(query).first,
              let plane = first.anchor as? ARPlaneAnchor else { return nil }
        let p = first.worldTransform.columns.3
        let world = SIMD3(p.x, p.y, p.z)
        if let depth {
            let eye = frame.camera.transform.columns.3
            let origin = SIMD3(eye.x, eye.y, eye.z)
            if simd_distance(depth, origin) + 0.09 < simd_distance(world, origin) { return nil }
        }
        let relative = simd_inverse(plane.transform) * p
        let boundary = plane.geometry.boundaryVertices.map { SIMD2<Float>($0.x, $0.z) }
        guard boundary.count >= 3 else { return nil }
        for i in 0..<8 {
            let angle = Float(i) * .pi / 4
            let radius = RoomVoxelLayout.characterRadius
            guard MeasuredWall.contains(SIMD2(relative.x + cos(angle) * radius,
                                              relative.z + sin(angle) * radius),
                                        polygon: boundary) else { return nil }
        }
        return validated(world, layout: layout, inverse: inverse)
    }

    private func validated(_ world: SIMD3<Float>, layout: RoomVoxelLayout, inverse: simd_float4x4) -> Landing? {
        let value = inverse * SIMD4(world, 1)
        let local = SIMD3(value.x, value.y, value.z)
        guard let surface = layout.support(at: local) else { return nil }
        return (local, surface)
    }

    private func depthPoint(at point: CGPoint, frame: ARFrame) -> SIMD3<Float>? {
        let size = view.bounds.size
        guard size.width > 0, size.height > 0, view.bounds.contains(point) else { return nil }
        let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
        let normalized = CGPoint(x: point.x / size.width, y: point.y / size.height)
        let imagePoint = normalized.applying(frame.displayTransform(for: orientation, viewportSize: size).inverted())
        guard imagePoint.x.isFinite, imagePoint.y.isFinite,
              (0...1).contains(imagePoint.x), (0...1).contains(imagePoint.y) else { return nil }
        return SpatialHandMath.worldPoint(imagePoint, frame: frame)
    }

    private func depthSupports(_ center: SIMD3<Float>, frame: ARFrame) -> Bool {
        let radius = RoomVoxelLayout.characterRadius
        let offsets = [SIMD3(radius, 0, radius), SIMD3(-radius, 0, radius),
                       SIMD3(radius, 0, -radius), SIMD3(-radius, 0, -radius)]
        let inverse = simd_inverse(root.simdTransform)
        return offsets.allSatisfy { offset in
            let projected = view.projectPoint(SCNVector3(root.simdConvertPosition(center + offset, to: nil)))
            guard projected.z > 0, projected.z < 1,
                  let depth = depthPoint(at: CGPoint(x: CGFloat(projected.x), y: CGFloat(projected.y)), frame: frame) else { return false }
            let actual = inverse * SIMD4(depth, 1)
            return abs(actual.y - center.y) < 0.045 &&
                simd_distance(SIMD2(actual.x, actual.z), SIMD2(center.x + offset.x, center.z + offset.z)) < 0.075
        }
    }

    private func move(to landing: Landing) {
        character.simdPosition = landing.point + SIMD3(0, landing.surface == .floor ? 0.025 : 0.016, 0)
        character.isHidden = false
        hasCharacter = true
        if landing.surface == .floor {
            furnitureMarker?.isHidden = true
        } else {
            if furnitureMarker == nil {
                var mesh = RoomVoxelMesh()
                for x: Float in [-0.036, 0.036] {
                    for z: Float in [-0.036, 0.036] {
                        mesh.addBox(center: SIMD3(x, 0.005, z), size: SIMD3(0.067, 0.009, 0.067),
                                    color: SIMD3(0.13, 0.54, 0.46))
                    }
                }
                let marker = SCNNode(geometry: mesh.geometry())
                root.addChildNode(marker)
                furnitureMarker = marker
            }
            furnitureMarker?.simdPosition = landing.point + SIMD3(0, 0.005, 0)
            furnitureMarker?.isHidden = false
        }
        if lastSurface != landing.surface {
            lastSurface = landing.surface
            onStatus?("Robô \(landing.surface.title). Arraste pelo corpo para mover.")
        }
    }

    private func updateMonitorMasks(_ monitors: [RoomVoxelLayout.Box], camera: SCNNode) {
        protectedRects.removeAll(keepingCapacity: true)
        for (box, mask) in zip(monitors, masks) {
            let corners = box.corners.map { root.simdConvertPosition($0, to: nil) }
            let visible = corners.filter { camera.simdConvertPosition($0, from: nil).z < -0.05 }
            guard !visible.isEmpty else { mask.isHidden = true; continue }
            var rect = view.bounds
            if visible.count == corners.count {
                let points = visible.map { view.projectPoint(SCNVector3($0)) }
                guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                    mask.isHidden = true
                    continue
                }
                let xs = points.map(\.x), ys = points.map(\.y)
                if let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() {
                    rect = CGRect(x: CGFloat(minX), y: CGFloat(minY),
                                  width: CGFloat(maxX - minX), height: CGFloat(maxY - minY))
                        .insetBy(dx: -14, dy: -14).intersection(view.bounds)
                }
            }
            guard !rect.isEmpty else { mask.isHidden = true; continue }
            // Use the camera image already drawn by ARSCNView. A depth-only quad
            // reserves its pixels even when the character comes in front of the screen.
            let a = SIMD3<Float>(view.unprojectPoint(SCNVector3(Float(rect.minX), Float(rect.minY), 0.012)))
            let b = SIMD3<Float>(view.unprojectPoint(SCNVector3(Float(rect.maxX), Float(rect.minY), 0.012)))
            let c = SIMD3<Float>(view.unprojectPoint(SCNVector3(Float(rect.minX), Float(rect.maxY), 0.012)))
            let u = b - a, v = c - a, center = a + (u + v) / 2
            guard [center.x, center.y, center.z].allSatisfy(\.isFinite),
                  simd_length(u) > 0.00001, simd_length(v) > 0.00001 else { mask.isHidden = true; continue }
            mask.simdTransform = simd_float4x4(SIMD4(u, 0), SIMD4(v, 0),
                                               SIMD4(simd_cross(u, v), 0), SIMD4(center, 1))
            mask.isHidden = false
            protectedRects.append(rect)
        }
    }

    private static func buildTerrain(_ layout: RoomVoxelLayout) -> SCNNode {
        var mesh = RoomVoxelMesh()
        let pitch: Float = 0.19
        let low = layout.floor.min, high = layout.floor.max
        let columns = Int((high.x - low.x) / pitch), rows = Int((high.z - low.z) / pitch)
        for row in 0..<rows {
            for column in 0..<columns {
                let x = low.x + (Float(column) + 0.5) * pitch
                let z = low.z + (Float(row) + 0.5) * pitch
                let point = SIMD3(x, high.y, z)
                guard layout.support(at: point, radius: pitch / 2 + 0.035) == .floor else { continue }
                let ripple = sin(Float(row) * 0.62) * 1.4 + Float(columns) * 0.54
                let river = abs(Float(column) - ripple) < 0.85
                let shade = Float((column * 19 + row * 31) % 7) * 0.018
                let color: SIMD3<Float> = river ? SIMD3(0.05, 0.42 + shade, 0.63 + shade)
                    : SIMD3(0.16 + shade, 0.42 + shade, 0.27 + shade * 0.6)
                mesh.addBox(center: point + SIMD3(0, 0.013, 0),
                            size: SIMD3(pitch - 0.005, 0.024, pitch - 0.005), color: color)
            }
        }

        for wall in layout.walls {
            let thinX = wall.size.x < wall.size.z
            let length = thinX ? wall.size.z : wall.size.x
            if length < 0.20 { continue }
            let tile: Float = 0.25
            let count = Int(length / tile)
            let levels = Int(wall.size.y / tile)
            guard count <= 32, levels <= 12 else { continue }
            for i in 0..<levels {
                for j in 0..<count {
                    let along = -length / 2 + (Float(j) + 0.5) * tile
                    let altitude = -wall.size.y / 2 + (Float(i) + 0.5) * tile
                    var center = wall.center + (thinX ? SIMD3(0, altitude, along) : SIMD3(along, altitude, 0))
                    if thinX { center.x += (wall.center.x < layout.floor.center.x ? 1 : -1) * (wall.size.x / 2 + 0.017) }
                    else { center.z += (wall.center.z < layout.floor.center.z ? 1 : -1) * (wall.size.z / 2 + 0.017) }
                    guard !layout.obstacles.contains(where: {
                        $0.overlaps(center, radius: tile / 2 + 0.025) &&
                        center.y - tile / 2 < $0.max.y && center.y + tile / 2 > $0.min.y
                    }) else { continue }
                    let shade = Float((i * 13 + j * 29) % 9) * 0.015
                    let color = SIMD3<Float>(0.13 + shade, 0.31 + shade, 0.30 + shade)
                    mesh.addBox(center: center,
                                size: thinX ? SIMD3(0.028, tile - 0.009, tile - 0.009) : SIMD3(tile - 0.009, tile - 0.009, 0.028),
                                color: color)
                }
            }
        }
        let node = SCNNode(geometry: mesh.geometry())
        node.name = "RoomVoxelTerrain"
        return node
    }

    private static func buildCharacter() -> SCNGeometry {
        var mesh = RoomVoxelMesh()
        let gold = SIMD3<Float>(0.96, 0.60, 0.14)
        let blue = SIMD3<Float>(0.04, 0.31, 0.44)
        let bright = SIMD3<Float>(0.35, 0.91, 1)
        mesh.addBox(center: SIMD3(0, 0.105, 0), size: SIMD3(0.082, 0.092, 0.060), color: gold)
        mesh.addBox(center: SIMD3(0, 0.178, 0), size: SIMD3(0.099, 0.075, 0.080), color: blue)
        for side: Float in [-1, 1] {
            mesh.addBox(center: SIMD3(side * 0.023, 0.027, 0), size: SIMD3(0.030, 0.054, 0.051), color: blue)
            mesh.addBox(center: SIMD3(side * 0.054, 0.102, 0), size: SIMD3(0.022, 0.068, 0.041), color: gold)
            for face: Float in [-1, 1] {
                mesh.addBox(center: SIMD3(side * 0.021, 0.181, face * 0.041), size: SIMD3(0.018, 0.017, 0.004), color: bright)
            }
        }
        return mesh.geometry()
    }
}

private struct RoomVoxelMesh {
    private var positions: [SCNVector3] = []
    private var colors: [SIMD4<Float>] = []
    private var indices: [UInt32] = []

    mutating func addBox(center: SIMD3<Float>, size: SIMD3<Float>, color: SIMD3<Float>) {
        let l = center - size / 2, h = center + size / 2
        let vertices = [SCNVector3(l.x,l.y,l.z), SCNVector3(h.x,l.y,l.z),
                        SCNVector3(h.x,h.y,l.z), SCNVector3(l.x,h.y,l.z),
                        SCNVector3(l.x,l.y,h.z), SCNVector3(h.x,l.y,h.z),
                        SCNVector3(h.x,h.y,h.z), SCNVector3(l.x,h.y,h.z)]
        let faces = [[3,7,6,2], [0,1,5,4], [4,5,6,7], [1,0,3,2], [0,4,7,3], [5,1,2,6]]
        let light: [Float] = [1, 0.52, 0.78, 0.67, 0.88, 0.71]
        for (face, shade) in zip(faces, light) {
            let first = UInt32(positions.count)
            positions.append(contentsOf: face.map { vertices[$0] })
            colors.append(contentsOf: Array(repeating: SIMD4(color * shade, 1), count: 4))
            indices += [first, first + 1, first + 2, first, first + 2, first + 3]
        }
    }

    func geometry() -> SCNGeometry {
        let colorData = colors.withUnsafeBytes { Data($0) }
        let colorSource = SCNGeometrySource(data: colorData, semantic: .color, vectorCount: colors.count,
                                           usesFloatComponents: true, componentsPerVector: 4,
                                           bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), colorSource],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.white
        geometry.materials = [material]
        return geometry
    }
}

