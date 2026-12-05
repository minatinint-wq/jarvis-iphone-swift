import XCTest
import Vision
@testable import JarvisPhone

final class SpatialRemoteTests:XCTestCase {
    func testStickDeadZoneBoundsAndPauseDoNotLaunchCursor() {
        var p=SpatialRemotePointer()
        p.step(x:0.17,y:-0.17,dt:1);XCTAssertEqual(p.position,CGPoint(x:0.5,y:0.5))
        p.step(x:1,y:1,dt:60)
        XCTAssertEqual(p.position.x,0.5325,accuracy:0.0001)
        XCTAssertEqual(p.position.y,0.4675,accuracy:0.0001)
        for _ in 0..<500 { p.step(x:1,y:1,dt:0.05) }
        XCTAssertEqual(p.position,CGPoint(x:0.98,y:0.02))
        let before=p.position;p.move(dx:.nan,dy:1);p.step(x:1,y:1,dt:.infinity)
        XCTAssertEqual(p.position,before)
    }
    func testHeldButtonClicksOnceOnReleaseAndDisconnectCancelsIt() {
        var p=SpatialRemotePointer()
        XCTAssertFalse(p.button("a",pressed:true));XCTAssertFalse(p.button("a",pressed:true))
        XCTAssertTrue(p.button("a",pressed:false));XCTAssertFalse(p.button("a",pressed:false))
        XCTAssertFalse(p.button("a",pressed:true));p.cancel()
        XCTAssertFalse(p.button("a",pressed:false),"Disconnect must not send a delayed PC click")
        XCTAssertFalse(p.button("left",pressed:true));XCTAssertFalse(p.button("right",pressed:true))
        XCTAssertTrue(p.button("right",pressed:false));XCTAssertTrue(p.button("left",pressed:false))
    }
    @MainActor func testSignHandPreferencePersistsWithoutInventingAConnectedDevice() {
        let suite="jarvis-remote-test-"+UUID().uuidString,defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let remote=SpatialRemoteInput(defaults:defaults)
        XCTAssertTrue(remote.enabled);XCTAssertEqual(remote.signHand,.right)
        XCTAssertFalse(remote.active);XCTAssertFalse(remote.connected)
        XCTAssertTrue(remote.signHand.accepts(.right));XCTAssertFalse(remote.signHand.accepts(.left))
        XCTAssertFalse(remote.signHand.accepts(.unknown))
        remote.signHand = .left;remote.enabled=false
        let restored=SpatialRemoteInput(defaults:defaults)
        XCTAssertEqual(restored.signHand,.left);XCTAssertFalse(restored.enabled)
        remote.stop();XCTAssertFalse(remote.active)
    }
    @MainActor func testMediaKeyboardAloneDoesNotTakeOverTheHands() {
        XCTAssertFalse(SpatialRemoteInput.pointerReady(mouse:false,gamepad:false,keyboard:true,keyboardPointer:false),"Volume/play remote must keep free gestures")
        XCTAssertFalse(SpatialRemoteInput.pointerReady(mouse:false,gamepad:false,keyboard:false,keyboardPointer:true))
        XCTAssertTrue(SpatialRemoteInput.pointerReady(mouse:true,gamepad:false,keyboard:false,keyboardPointer:false))
        XCTAssertTrue(SpatialRemoteInput.pointerReady(mouse:false,gamepad:true,keyboard:true,keyboardPointer:false))
        XCTAssertTrue(SpatialRemoteInput.pointerReady(mouse:false,gamepad:false,keyboard:true,keyboardPointer:true))
        let suite="jarvis-remote-kbd-"+UUID().uuidString,defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let remote=SpatialRemoteInput(defaults:defaults)
        XCTAssertFalse(remote.keyboardPointer);remote.keyboardPointer=true
        XCTAssertTrue(SpatialRemoteInput(defaults:defaults).keyboardPointer)
        remote.stop()
    }
}
