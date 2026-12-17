import XCTest
@testable import JarvisPhone

final class RoomVoxelTests: XCTestCase {
    private func fixture() throws -> RoomVoxelLayout {
        let json = """
        {"version":1,"sourceSHA256":"test-map","captureTransform":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],
        "floor":{"center":[2,-0.05,2],"size":[4,0.10,4]},
        "surfaces":[
          {"kind":"desk","box":{"center":[1,0.73,0.6],"size":[1.5,0.08,0.8]}},
          {"kind":"bed","box":{"center":[2.9,0.43,2.9],"size":[1.6,0.14,1.8]}}],
        "obstacles":[{"center":[3.6,0.8,0.55],"size":[0.6,1.6,0.9]}],
        "walls":[],"monitors":[{"center":[1,1,0.35],"size":[0.62,0.48,0.16]}],
        "doorway":{"center":[0.1,1,1.4],"size":[0.44,2,0.8]}}
        """
        return try JSONDecoder().decode(RoomVoxelLayout.self, from: Data(json.utf8))
    }

    func testPrivateLayoutOnlyLoadsForMatchingScan() throws {
        let layout = try fixture()
        XCTAssertTrue(layout.matches("test-map"))
        XCTAssertFalse(layout.matches("different-map"))
    }

    func testDeskBedAndFloorRequireHeightAndFullFootprint() throws {
        let layout = try fixture()
        XCTAssertEqual(layout.support(at: SIMD3(1.46, 0.77, 0.78)), .desk)
        XCTAssertEqual(layout.support(at: SIMD3(2.9, 0.5, 3.0)), .bed)
        XCTAssertEqual(layout.support(at: SIMD3(1.22, 0.0, 2.0)), .floor)
        XCTAssertNil(layout.support(at: SIMD3(1.72, 0.77, 0.80)))
        XCTAssertNil(layout.support(at: SIMD3(2.9, 0.50, 3.78)))
        XCTAssertNil(layout.support(at: SIMD3(2.9, 0.85, 3.1)))
    }

    func testMonitorFurnitureAndDoorwayExcludePlacement() throws {
        let layout = try fixture()
        XCTAssertNil(layout.support(at: SIMD3(1, 0.77, 0.42)))
        XCTAssertNil(layout.support(at: SIMD3(1, 0, 0.65)))
        XCTAssertNil(layout.support(at: SIMD3(2.9, 0, 3.1)))
        XCTAssertNil(layout.support(at: SIMD3(3.6, 0, 0.55)))
        XCTAssertNil(layout.support(at: SIMD3(0.25, 0, 1.41)))
    }
}

