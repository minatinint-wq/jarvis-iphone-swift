import XCTest
import ARKit
import Metal
import UIKit
import SwiftUI
@testable import JarvisPhone

enum JutsuFixture71 {
    static func hand(_ shape:JutsuPose71.Shape,offset:Double=0,scale:Double=1,rotation:Double=0,mirror:Bool=false)->[HandPoint71?] {
        var joints=[HandPoint71?](repeating:HandPoint71(0,0),count:21)
        joints[0] = .init(0,0)
        let bases=[5,9,13,17],xs=[-0.35,-0.1,0.15,0.4]
        for i in 0..<4 {
            let extended=shape == .open || shape == .pinch || (shape == .two && i<2) || (shape == .one && i==0)
            let b=bases[i],x=xs[i]
            joints[b] = .init(x,1)
            joints[b+1] = .init(x,extended ? 1.5:1.3)
            joints[b+2] = .init(x,extended ? 2:1)
            joints[b+3] = .init(x,extended ? 2.5:0.8)
        }
        joints[1] = .init(-0.5,0.3);joints[2] = .init(-0.7,0.7);joints[3] = .init(-0.8,1)
        joints[4] = shape == .pinch ? .init(-0.32,2.5):.init(-1,1.3)
        return joints.map{p in p.map{value in
            let x=mirror ? -value.x:value.x,y=value.y
            return .init((x*cos(rotation)-y*sin(rotation))*scale+offset,(x*sin(rotation)+y*cos(rotation))*scale)
        }}
    }
    static func hands(_ seal:JutsuSeal71,scale:Double=1,rotation:Double=0)->[[HandPoint71?]] {
        let shape:JutsuPose71.Shape
        switch seal {case .tiger:shape = .two;case .ram:shape = .one;case .dragon:shape = .pinch;case .horse:shape = .fist;case .bird,.snake:shape = .open}
        let separation=(seal == .bird ? 4:1.8)*0.75*scale
        return [hand(shape,offset:-separation/2,scale:scale,rotation:rotation),hand(shape,offset:separation/2,scale:scale,rotation:rotation,mirror:true)]
    }
    static func observation(_ seal:JutsuSeal71)->JutsuPose71.Observation {JutsuPose71.observe(hands(seal))}
    static func prepare(_ recipe:JutsuRecipe71,state:inout JutsuState71,time:inout Double)->[JutsuState71.Event] {
        var events:[JutsuState71.Event]=[]
        for seal in recipe.seals {
            for _ in 0..<4 {time+=0.1;events.append(state.update(observation(seal),time:time,blocked:false))}
        }
        return events
    }
}

final class Jutsu71Tests:XCTestCase {
    func testCompactHUDOnlyShowsConfirmedSealsThenRecognizedPowerForEveryRecipe() {
        for recipe in JutsuRecipe71.all {
            var state=JutsuState71(),hud=JutsuHUD71(),time=1.0
            for (index,seal) in recipe.seals.enumerated() {
                for sample in 0..<4 {
                    time+=0.1
                    hud.update(state.update(JutsuFixture71.observation(seal),time:time,blocked:false))
                    if sample<3 {XCTAssertEqual(hud.seals.count,index)}
                }
                XCTAssertEqual(hud.sealText,"Selo: "+seal.title)
                XCTAssertEqual(hud.progressText,"\(index+1)/3")
                if index<2 {XCTAssertNil(hud.powerText)}
            }
            XCTAssertEqual(hud.phase,.prepared)
            XCTAssertEqual(hud.powerText,"Poder reconhecido: "+recipe.title)
            XCTAssertEqual(hud.guidance,"Abra as duas palmas para conjurar.")
            for _ in 0..<6 {time+=0.1;hud.update(state.update(JutsuFixture71.observation(.bird),time:time,blocked:false))}
            XCTAssertEqual(hud.phase,.cast)
            XCTAssertEqual(hud.powerText,"Conjurado: "+recipe.title)
        }
    }
    func testCompactHUDNeverKeepsARecognizedPowerAfterInterruptionMismatchOrExit() {
        for event in [JutsuState71.Event.reset,.mismatch,.exit] {
            var hud=JutsuHUD71();hud.update(.prepared(.fire));hud.update(event)
            XCTAssertNil(hud.powerText);XCTAssertNil(hud.sealText);XCTAssertEqual(hud.progressText,"0/3")
        }
        var hud=JutsuHUD71();hud.update(.prepared(.fire));let original=hud
        hud.update(.none);XCTAssertEqual(hud,original)
        hud.update(.progress([.snake]));XCTAssertNil(hud.powerText);XCTAssertEqual(hud.sealText,"Selo: Serpente")
    }
    @MainActor func testCompactHUDServiceClearsOnExitAndRejectsLateEvents() {
        let kit=MegaKitService70();var badge=JutsuHUD71();badge.update(.prepared(.fire))
        kit.ritualHUD71(badge);XCTAssertNil(kit.jutsuHUD71.powerText)
        kit.beginConjurations71();kit.ritualHUD71(badge)
        XCTAssertEqual(kit.jutsuHUD71.powerText,"Poder reconhecido: Fogo na mão")
        kit.select(.repulsor);XCTAssertEqual(kit.jutsuHUD71,JutsuHUD71())
        kit.ritualHUD71(badge);XCTAssertEqual(kit.jutsuHUD71,JutsuHUD71())
        kit.beginConjurations71();kit.ritualHUD71(badge);kit.suspend()
        XCTAssertEqual(kit.jutsuHUD71,JutsuHUD71())
    }
    @MainActor func testCompactHUDRendersReadableSmallBadgeForProgressAndReadyPower() throws {
        for (name,event) in [("SELO",JutsuState71.Event.progress([.horse,.snake])),("PODER",.prepared(.transform)),("CONJURADO",.cast(.fire))] {
            var state=JutsuHUD71();state.update(event)
            let renderer=ImageRenderer(content:JutsuFeedbackHUD71(state:state))
            renderer.proposedSize=ProposedViewSize(width:230,height:nil)
            renderer.scale=3
            let image=try XCTUnwrap(renderer.uiImage)
            XCTAssertLessThanOrEqual(image.size.width,230)
            XCTAssertLessThanOrEqual(image.size.height,150)
            XCTAssertGreaterThan(image.size.height,35)
            let attachment=XCTAttachment(image:image);attachment.name="JUTSU71-HUD-"+name;attachment.lifetime = .keepAlways;add(attachment)
        }
    }
    func testFourteenOriginalPowersHaveUniqueThreeSealRecipes() {
        XCTAssertEqual(JutsuRecipe71.all.count,14)
        XCTAssertEqual(Set(JutsuRecipe71.all.map{$0.power.rawValue}),Set(Power70.allCases.map(\.rawValue)))
        XCTAssertEqual(Set(JutsuRecipe71.all.map{$0.seals.map(\.rawValue).joined(separator:",")}).count,14)
        for recipe in JutsuRecipe71.all {XCTAssertEqual(recipe.seals.count,3);XCTAssertEqual(recipe.title,recipe.power.title)}
    }
    func testAllSixSealsRecognizeBothObservedHandsAtDifferentScalesAndRotations() {
        for seal in JutsuSeal71.allCases {for scale in [0.1,1,100] {for rotation in [-0.3,0,0.3] {
            XCTAssertEqual(JutsuPose71.observe(JutsuFixture71.hands(seal,scale:scale,rotation:rotation)).seal,seal,seal.rawValue)
        }}}
    }
    func testOnlyOneHandOrDifferentFingerShapesNeverCountAsASeal() {
        XCTAssertFalse(JutsuPose71.observe([JutsuFixture71.hand(.open)]).paired)
        XCTAssertNil(JutsuPose71.observe([JutsuFixture71.hand(.two),JutsuFixture71.hand(.one,offset:2)]).seal)
        var bad=JutsuFixture71.hand(.two);bad[8] = .init(.nan,0)
        XCTAssertFalse(JutsuPose71.observe([bad,JutsuFixture71.hand(.two,offset:2)]).paired)
    }
    func testObservedBentDIPCanConfirmAFoldButNeverAnExtendedFinger() {
        var fist=JutsuFixture71.hand(.fist),open=JutsuFixture71.hand(.open)
        for index in [8,12,16,20] {fist[index]=nil;open[index]=nil}
        XCTAssertEqual(JutsuPose71.hand(fist)?.shape,.fist)
        XCTAssertEqual(JutsuPose71.hand(open)?.shape,.unknown)
    }
    func testEveryRecipePreparesThenNeedsBothPalmsToCastExactlyOnce() {
        for recipe in JutsuRecipe71.all {
            var state=JutsuState71(),time=1.0
            let preparation=JutsuFixture71.prepare(recipe,state:&state,time:&time)
            XCTAssertTrue(preparation.contains(.prepared(recipe.power)),recipe.title)
            XCTAssertFalse(preparation.contains(.cast(recipe.power)))
            var casts=0
            for _ in 0..<15 {time+=0.1;if state.update(JutsuFixture71.observation(.bird),time:time,blocked:false) == .cast(recipe.power) {casts+=1}}
            XCTAssertEqual(casts,1,recipe.title)
        }
    }
    func testSingleUnstablePoseAndHeldRepeatedPoseCannotCompleteASequence() {
        var state=JutsuState71(),time=1.0
        for _ in 0..<30 {time+=0.1;let event=state.update(JutsuFixture71.observation(.horse),time:time,blocked:false);if case .cast=event {XCTFail("Held seal cast a power")}}
        XCTAssertEqual(state.prefix,[.horse]);XCTAssertNil(state.prepared)
        state.reset()
        for seal in [JutsuSeal71.horse,.snake,.tiger] {time+=0.1;_=state.update(JutsuFixture71.observation(seal),time:time,blocked:false)}
        XCTAssertNil(state.prepared)
    }
    func testNeutralObservedHandsRearmBirdAfterCastAndTrainingGuideCompletes() {
        var state=JutsuState71(),time=1.0;state.expected = .fire
        _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.fire),state:&state,time:&time)
        for _ in 0..<6 {time+=0.1;_=state.update(JutsuFixture71.observation(.bird),time:time,blocked:false)}
        XCTAssertNil(state.expected)
        for _ in 0..<15 {time+=0.1;_=state.update(.init(paired:true),time:time,blocked:false)}
        for _ in 0..<4 {time+=0.1;_=state.update(JutsuFixture71.observation(.bird),time:time,blocked:false)}
        XCTAssertEqual(state.prefix,[.bird])
    }
    func testWrongOrderDoesNotPrepareFireAndChosenGuideRestrictsTheSequence() {
        var state=JutsuState71(),time=1.0;state.expected = .fire
        _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.repulsor),state:&state,time:&time)
        XCTAssertNil(state.prepared)
        _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.fire),state:&state,time:&time)
        XCTAssertEqual(state.prepared,.fire)
    }
    func testOcclusionAfterPreparationCancelsInsteadOfFiringOnHandReturn() {
        var state=JutsuState71(),time=1.0
        _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.fire),state:&state,time:&time)
        time+=0.1;XCTAssertEqual(state.update(.init(),time:time,blocked:false),.reset)
        for _ in 0..<8 {time+=0.1;XCTAssertNotEqual(state.update(JutsuFixture71.observation(.bird),time:time,blocked:false),.cast(.fire))}
    }
    func testUIEntryAndNonmonotonicOrStaleSamplesCannotCast() {
        for fault in 0..<4 {
            var state=JutsuState71(),time=1.0
            _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.fire),state:&state,time:&time)
            let timestamp=fault==0 ? Double.nan:fault==1 ? time-1:fault==2 ? time+1:time+0.1
            XCTAssertEqual(state.update(JutsuFixture71.observation(.bird),time:timestamp,blocked:fault==3),.reset)
            XCTAssertNil(state.prepared)
        }
    }
    func testSeparatedFistsExitWithoutConfusingTheHorseSeal() {
        var state=JutsuState71(),time=1.0,exited=false
        let far=JutsuPose71.observe([JutsuFixture71.hand(.fist),JutsuFixture71.hand(.fist,offset:3)])
        XCTAssertTrue(far.farFists)
        for _ in 0..<17 {time+=0.1;if state.update(far,time:time,blocked:false) == .exit {exited=true}}
        XCTAssertTrue(exited)
        XCTAssertFalse(JutsuFixture71.observation(.horse).farFists)
    }
    func testJointSmoothingReducesStationaryJitterWithoutTrailingFastMotion() {
        var filter=JointSmoother71(),rawError=0.0,smoothError=0.0
        for index in 0..<120 {
            var joints=JutsuFixture71.hand(.open);let noise=index%2==0 ? 0.02:-0.02
            joints[8] = .init(-0.35+noise,2.5)
            let value=filter.update(joints,time:Double(index)/15)
            if index>10 {rawError+=noise*noise;smoothError+=pow((value[8]?.x ?? 100)+0.35,2)}
        }
        XCTAssertLessThan(smoothError,rawError*0.9)
        var moved=JutsuFixture71.hand(.open);moved[8] = .init(0.65,2.5)
        XCTAssertEqual(filter.update(moved,time:8.01)[8]?.x ?? 100,0.65,accuracy:0.02)
        moved[8]=nil;XCTAssertNil(filter.update(moved,time:8.08)[8])
    }
    func testSkeletonAssociatesSwappedDetectorHandsAndDoesNotInventMissingJoints() {
        var skeleton=HandSkeleton71()
        let a=JutsuFixture71.hand(.one,offset:-2),b=JutsuFixture71.hand(.open,offset:2)
        _=skeleton.update([a,b],time:1)
        let result=skeleton.update([b,a],time:1.08)
        XCTAssertEqual(result[0][8]?.x ?? 100,b[8]?.x ?? 0,accuracy:0.001)
        XCTAssertEqual(result[1][8]?.x ?? 100,a[8]?.x ?? 0,accuracy:0.001)
        var missing=a;missing[8]=nil
        XCTAssertNil(skeleton.update([missing],time:1.16)[0][8])
    }
    @MainActor func testProjectedMenuCanEnableJutsuAndChooseGuideWithoutSpokenInput() {
        let kit=MegaKitService70();var enabled=false,guide:Power70?
        kit.conjuration71={enabled=$0};kit.jutsuGuide71={guide=$0}
        XCTAssertTrue(kit.handle("abrir modo jutsu"));XCTAssertTrue(enabled);XCTAssertTrue(kit.conjuring71)
        XCTAssertTrue(kit.handle("jutsu guia fire"));XCTAssertEqual(guide,.fire)
        kit.stop();XCTAssertFalse(enabled);XCTAssertFalse(kit.conjuring71)
    }
    @MainActor func testExistingPowerSelectionAndPCUIStillTakePriority() {
        let view=ARSCNView(frame:CGRect(x:0,y:0,width:320,height:320));view.scene=SCNScene()
        let powers=PowerScene70(view:view);powers.setJutsu71(true)
        XCTAssertFalse(powers.hand(nil,blocked:true,stable:true));XCTAssertTrue(powers.jutsuEnabled71)
        powers.select(.repulsor);XCTAssertFalse(powers.jutsuEnabled71);XCTAssertEqual(powers.selected,.repulsor)
        powers.clear()
    }
    @MainActor func testChakraSealsRenderVisibleOnMetalWithBoundedGeometry() throws {
        let scene=SCNScene();scene.background.contents=UIColor.black
        let effect=JutsuScene71.seal(.fire);scene.rootNode.addChildNode(effect)
        XCTAssertEqual(effect.childNodes.count,2)
        let camera=SCNNode();camera.camera=SCNCamera();camera.camera?.zNear=0.01;camera.position=SCNVector3(0,0,0.65);scene.rootNode.addChildNode(camera)
        let renderer=SCNRenderer(device:try XCTUnwrap(MTLCreateSystemDefaultDevice()),options:nil);renderer.scene=scene;renderer.pointOfView=camera
        let image=renderer.snapshot(atTime:0.3,with:CGSize(width:640,height:640),antialiasingMode:.multisampling4X)
        let attachment=XCTAttachment(image:image);attachment.name="JUTSU71-REAL-METAL-SEAL";attachment.lifetime = .keepAlways;add(attachment)
        var bytes=[UInt8](repeating:0,count:64*64*4)
        bytes.withUnsafeMutableBytes{raw in let ctx=CGContext(data:raw.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:256,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue);ctx?.draw(image.cgImage!,in:CGRect(x:0,y:0,width:64,height:64))}
        var lit=0
        for i in stride(from:0,to:bytes.count,by:4) {if bytes[i]>40 || bytes[i+1]>40 || bytes[i+2]>40 {lit+=1}}
        XCTAssertGreaterThan(lit,20)
    }
}
