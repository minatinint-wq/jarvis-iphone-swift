import XCTest
import ARKit
@testable import JarvisPhone

@MainActor final class RoomReference68Tests:XCTestCase {
    func testCorrectionMapsObservedReferenceIntoSavedCoordinates() {
        var saved=matrix_identity_float4x4;saved.columns.3=SIMD4(1,1.2,-2,1)
        let angle:Float=0.7
        var origin=simd_float4x4(simd_quatf(angle:angle,axis:SIMD3(0,1,0)))
        origin.columns.3=SIMD4(2,0,-1,1)
        let observed=origin*saved
        let correction=RoomReference68.correction(observed:observed,saved:saved)!
        let restored=simd_inverse(correction)*observed
        for i in 0..<4 {for j in 0..<4 {XCTAssertEqual(restored[i][j],saved[i][j],accuracy:0.0001)}}
    }
    func testRejectMalformedAndUnboundedTransform() {
        XCTAssertNil(RoomReference68.pose([1,2,3]))
        XCTAssertNil(RoomReference68.pose([Float](repeating:.nan,count:16)))
        var far=matrix_identity_float4x4;far.columns.3.x=50
        XCTAssertNil(RoomReference68.correction(observed:far,saved:matrix_identity_float4x4))
    }
    func testAbsentReferenceDoesNotStartOrGuessRoomPose() {
        let reference=RoomReference68()
        XCTAssertFalse(reference.startSearch(at:0));XCTAssertFalse(reference.searching)
        XCTAssertFalse(reference.tick(at:30))
    }
}
