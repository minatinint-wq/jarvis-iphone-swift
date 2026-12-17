import Foundation
import simd

struct RoomVoxelLayout: Decodable {
    struct Box: Decodable {
        let center: SIMD3<Float>
        let size: SIMD3<Float>

        var min: SIMD3<Float> { center - size / 2 }
        var max: SIMD3<Float> { center + size / 2 }

        func overlaps(_ point: SIMD3<Float>, radius: Float) -> Bool {
            point.x + radius > min.x && point.x - radius < max.x &&
            point.z + radius > min.z && point.z - radius < max.z
        }

        func containsFootprint(_ point: SIMD3<Float>, radius: Float) -> Bool {
            point.x - radius >= min.x && point.x + radius <= max.x &&
            point.z - radius >= min.z && point.z + radius <= max.z
        }

        var corners: [SIMD3<Float>] {
            [min.x, max.x].flatMap { x in
                [min.y, max.y].flatMap { y in [min.z, max.z].map { SIMD3(x, y, $0) } }
            }
        }

        var valid: Bool {
            [center.x, center.y, center.z, size.x, size.y, size.z].allSatisfy(\.isFinite) &&
                size.x > 0 && size.y > 0 && size.z > 0
        }
    }

    enum SurfaceKind: String, Decodable {
        case floor, desk, bed

        var title: String {
            switch self {
            case .floor: "no chão"
            case .desk: "na mesa"
            case .bed: "na cama"
            }
        }
    }

    struct Surface: Decodable {
        let kind: SurfaceKind
        let box: Box
    }

    let version: Int
    let sourceSHA256: String
    let captureTransform: [Float]
    let floor: Box
    let surfaces: [Surface]
    let obstacles: [Box]
    let walls: [Box]
    let monitors: [Box]
    let doorway: Box

    static let characterRadius: Float = 0.072
    static let characterHeight: Float = 0.22

    func matches(_ digest: String) -> Bool {
        version == 1 && sourceSHA256 == digest && captureTransform.count == 16 &&
        captureTransform.allSatisfy(\.isFinite) &&
        Set(surfaces.map(\.kind)) == [.desk, .bed] && surfaces.count == 2 &&
        !monitors.isEmpty && monitors.count <= 4 &&
        (surfaces.map(\.box) + obstacles + walls + monitors + [floor, doorway]).allSatisfy(\.valid) &&
        floor.size.x <= 8 && floor.size.z <= 8 && walls.count <= 12 && obstacles.count <= 32
    }

    func support(at point: SIMD3<Float>, radius: Float = characterRadius) -> SurfaceKind? {
        guard [point.x, point.y, point.z].allSatisfy(\.isFinite), radius > 0,
              floor.containsFootprint(point, radius: radius),
              !doorway.overlaps(point, radius: radius) else { return nil }

        for surface in surfaces where abs(point.y - surface.box.max.y) <= 0.11 {
            guard surface.box.containsFootprint(point, radius: radius) else { continue }
            guard !monitors.contains(where: { $0.overlaps(point, radius: radius + 0.02) }) else { return nil }
            guard !obstacles.contains(where: {
                $0.overlaps(point, radius: radius) && $0.max.y > point.y + 0.035 &&
                $0.min.y < point.y + Self.characterHeight
            }) else { return nil }
            return surface.kind
        }

        guard abs(point.y - floor.max.y) <= 0.08,
              !surfaces.contains(where: { $0.box.overlaps(point, radius: radius) }),
              !obstacles.contains(where: { $0.overlaps(point, radius: radius) }) else { return nil }
        return .floor
    }
}


/// An exported selection contains only the selected faces and their support
/// regions. Coordinates are in the authored room, in metres.
struct RoomVoxelSelection: Decodable {
    struct Area: Decodable {
        let kind: RoomVoxelLayout.SurfaceKind
        let box: RoomVoxelLayout.Box
    }

    static let maximumBytes = 4 * 1024 * 1024
    let version: Int
    let sourceSHA256: String
    let vertices: [SIMD3<Float>]
    let colors: [SIMD3<Float>]
    let indices: [UInt32]
    let areas: [Area]

    func matches(_ digest: String) -> Bool {
        guard version == 1, sourceSHA256 == digest,
              (3...30000).contains(vertices.count), colors.count == vertices.count,
              (3...45000).contains(indices.count), indices.count % 3 == 0,
              areas.count <= 900, areas.allSatisfy({ $0.box.valid && $0.box.size.x <= 0.65 && $0.box.size.z <= 0.65 }),
              indices.allSatisfy({ Int($0) < vertices.count }) else { return false }
        return vertices.allSatisfy {
            [abs($0.x), abs($0.y), abs($0.z)].allSatisfy { $0.isFinite && $0 <= 9 }
        } && colors.allSatisfy {
            [$0.x, $0.y, $0.z].allSatisfy { (0...1).contains($0) }
        }
    }

    func contains(_ point: SIMD3<Float>, on surface: RoomVoxelLayout.SurfaceKind, radius: Float) -> Bool {
        let supports = areas.filter { $0.kind == surface && abs(point.y - $0.box.max.y) <= 0.11 }
        let offsets: [SIMD2<Float>] = [.zero, SIMD2(-radius,-radius), SIMD2(radius,-radius),
                                      SIMD2(-radius,radius), SIMD2(radius,radius)]
        return offsets.allSatisfy { offset in
            let sample = point + SIMD3(offset.x, 0, offset.y)
            return supports.contains { $0.box.containsFootprint(sample, radius: 0) }
        }
    }
}
