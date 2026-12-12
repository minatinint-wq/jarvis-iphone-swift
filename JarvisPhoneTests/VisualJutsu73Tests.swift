import XCTest
import CoreML
import CoreImage
import UIKit
import SwiftUI
@testable import JarvisPhone

final class VisualJutsu73Tests:XCTestCase {
    private func observed(_ seal:JutsuSeal73,score:Double=0.92,margin:Double=0.70,x:Double=0.25)->JutsuDetection73 {
        .init(seal:seal,score:score,margin:margin,rect:CGRect(x:x,y:0.25,width:0.3,height:0.35))
    }
    private func prepare(_ recipe:JutsuRecipe73,state:inout JutsuState73,time:inout Double)->[JutsuState73.Event] {
        var events:[JutsuState73.Event]=[]
        for seal in recipe.seals {for _ in 0..<4 {time+=0.125;events.append(state.update(observed(seal),palm:false,time:time,blocked:false))}}
        return events
    }
    func testModelClassIDsSkipCSVNoneAndRejectUnknownAndUnmappedOutputs() {
        XCTAssertEqual(JutsuSeal73.modelClass(0),.rat);XCTAssertEqual(JutsuSeal73.modelClass(2),.tiger)
        XCTAssertEqual(JutsuSeal73.modelClass(10),.dog);XCTAssertEqual(JutsuSeal73.modelClass(12),.clasp)
        XCTAssertEqual(JutsuSeal73.modelClass(14),.mizunoe)
        for n in [-1,13,15,16,100] {XCTAssertNil(JutsuSeal73.modelClass(n))}
        XCTAssertEqual(JutsuSeal73.allCases.count,14)
    }
    func testFourteenPowersHaveUniqueRecipesCoveringEveryRealSeal() {
        XCTAssertEqual(Set(JutsuRecipe73.all.map(\.power)),Set(Power70.allCases))
        XCTAssertEqual(Set(JutsuRecipe73.all.map{$0.seals.map(\.rawValue).joined(separator:",")}).count,14)
        XCTAssertEqual(Set(JutsuRecipe73.all.flatMap(\.seals)),Set(JutsuSeal73.allCases))
        XCTAssertTrue(JutsuRecipe73.all.allSatisfy{$0.seals.count==3})
        XCTAssertTrue(JutsuSeal73.bird.instructions.contains("não abra duas palmas"))
    }
    func testEveryImageSequencePreparesThenOnlyAnExplicitOpenPalmCastsOnce() {
        for recipe in JutsuRecipe73.all {
            var state=JutsuState73(),time=1.0,hud=JutsuHUD73()
            let events=prepare(recipe,state:&state,time:&time);events.forEach{hud.update($0)}
            XCTAssertTrue(events.contains(.prepared(recipe.power)));XCTAssertFalse(events.contains(.cast(recipe.power)))
            XCTAssertEqual(hud.phase,.prepared);XCTAssertEqual(hud.seals,recipe.seals)
            XCTAssertEqual(hud.powerText,"Poder reconhecido: "+recipe.power.title)
            XCTAssertEqual(hud.guidance,"Abra uma palma para conjurar.")
            var casts=0
            for _ in 0..<14 {time+=0.125;let event=state.update(nil,palm:true,time:time,blocked:false);hud.update(event);if event == .cast(recipe.power){casts+=1}}
            XCTAssertEqual(casts,1);XCTAssertEqual(hud.phase,.cast)
        }
    }
    func testOccludedFingerLandmarksAreNotRequiredToConfirmAnImageSeal() {
        var state=JutsuState73(),time=0.0
        // Only the image result enters. No fictitious pair of 21 joints exists.
        for _ in 0..<4 {time+=0.125;_=state.update(observed(.horse),palm:false,time:time,blocked:false)}
        XCTAssertEqual(state.prefix,[.horse])
    }
    func testHandLossUncertainFramesAndHeldSealsNeverCompleteOrCast() {
        var state=JutsuState73(),time=0.0
        for _ in 0..<25 {time+=0.125;_=state.update(observed(.horse),palm:false,time:time,blocked:false)}
        XCTAssertEqual(state.prefix,[.horse]);XCTAssertNil(state.prepared)
        for _ in 0..<6 {time+=0.125;_=state.update(nil,palm:false,time:time,blocked:false)}
        XCTAssertTrue(state.prefix.isEmpty)
        _=prepare(JutsuRecipe73.recipe(.fire),state:&state,time:&time)
        for _ in 0..<44 {time+=0.125;XCTAssertNotEqual(state.update(nil,palm:false,time:time,blocked:false),.cast(.fire))}
        XCTAssertNil(state.prepared);XCTAssertNil(state.active)
    }
    func testLowConfidenceSmallMarginAndJumpingBoxesDoNotCountAsASeal() {
        for input in [observed(.horse,score:0.4),observed(.horse,margin:0.08),observed(.horse,score:.nan)] {
            var state=JutsuState73()
            for i in 1...8 {_=state.update(input,palm:false,time:Double(i)*0.125,blocked:false)}
            XCTAssertTrue(state.prefix.isEmpty)
        }
        var state=JutsuState73()
        for i in 1...8 {_=state.update(observed(.horse,x:i%2==0 ? 0.1:0.6),palm:false,time:Double(i)*0.125,blocked:false)}
        XCTAssertTrue(state.prefix.isEmpty)
    }
    func testUIInterruptionBackwardTimestampLongGapAndExplicitResetClearReadiness() {
        for fault in 0..<4 {
            var state=JutsuState73(),time=1.0
            _=prepare(JutsuRecipe73.recipe(.fire),state:&state,time:&time)
            XCTAssertEqual(state.prepared,.fire)
            let next=fault==0 ? Double.nan:fault==1 ? time-1:fault==2 ? time+1:time+0.125
            XCTAssertEqual(state.update(nil,palm:true,time:next,blocked:fault==3),.reset)
            XCTAssertNil(state.prepared)
        }
    }
    func testWrongSealDoesNotBecomeTheExpectedSealByRecipeBias() {
        var state=JutsuState73(),time=0.0;state.expected = .fire
        for _ in 0..<4 {time+=0.125;_=state.update(observed(.horse),palm:false,time:time,blocked:false)}
        var events:[JutsuState73.Event]=[]
        for _ in 0..<4 {time+=0.125;events.append(state.update(observed(.dog),palm:false,time:time,blocked:false))}
        XCTAssertTrue(events.contains(.mismatch));XCTAssertNil(state.prepared);XCTAssertTrue(state.prefix.isEmpty)
    }
    func testUnknownHighestDetectionCannotFallBackToAWeakerKnownClass() {
        var raw=[Float](repeating:0,count:3549*21)
        func box(_ position:Int,_ id:Int,_ score:Float) {
            let p=position*21;raw[p]=12;raw[p+1]=12;raw[p+2]=log(12);raw[p+3]=log(12);raw[p+4]=1;raw[p+5+id]=score
        }
        box(0,2,0.85)
        XCTAssertEqual(JutsuOutput73.decode(raw,imageSize:CGSize(width:416,height:416))?.seal,.tiger)
        box(1,13,0.99)
        XCTAssertNil(JutsuOutput73.decode(raw,imageSize:CGSize(width:416,height:416)))
        XCTAssertNil(JutsuOutput73.decode([],imageSize:CGSize(width:416,height:416)))
        XCTAssertNil(JutsuOutput73.decode(raw,imageSize:.zero))
    }
    func testDecoderMatchesPinnedRawYOLOXGridBoxAndConfidenceContract() throws {
        var raw=[Float](repeating:0,count:3549*21)
        raw[0]=13;raw[1]=13;raw[2]=log(13);raw[3]=log(13);raw[4]=0.9;raw[7]=0.95
        let d=try XCTUnwrap(JutsuOutput73.decode(raw,imageSize:CGSize(width:416,height:416)))
        XCTAssertEqual(d.seal,.tiger);XCTAssertEqual(d.score,0.855,accuracy:0.0001)
        XCTAssertEqual(d.rect.midX,0.25,accuracy:0.0001);XCTAssertEqual(d.rect.width,0.25,accuracy:0.0001)
    }
    func testInputIsBGRUnnormalizedAndPaddingIsBottomAndRight() throws {
        let bytes:[UInt8]=[255,0,0,255,255,0,0,255]
        let provider=try XCTUnwrap(CGDataProvider(data:Data(bytes) as CFData))
        let image=try XCTUnwrap(CGImage(width:2,height:1,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:8,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent))
        let array=try JutsuImageProcessor73.input(image)
        XCTAssertEqual(array[[0,0,0,0]].floatValue,0)
        XCTAssertEqual(array[[0,2,0,0]].floatValue,255)
        XCTAssertEqual(array[[0,0,415,0]].floatValue,114)
        XCTAssertEqual(array[[0,2,415,0]].floatValue,114)
    }
    func testCompiledCoreMLActuallyRecognizesEveryPinnedReferencePhotograph() throws {
        let processor=JutsuImageProcessor73()
        for seal in JutsuSeal73.allCases {
            let path=try XCTUnwrap(Bundle.main.url(forResource:"Jutsu73Reference-"+seal.rawValue,withExtension:"jpg"))
            let image=try XCTUnwrap(UIImage(contentsOfFile:path.path)?.cgImage)
            let result=try XCTUnwrap(processor.predict(image),seal.rawValue)
            XCTAssertEqual(result.seal,seal,seal.rawValue)
        }
        // These are upstream reference images (possible training overlap), not an independent accuracy claim.
    }
    func testInputPreservesTopAndBottomInsteadOfMirroringTheHandPose() throws {
        let pixels:[UInt8]=[255,0,0,255,255,0,0,255,0,0,255,255,0,0,255,255]
        let provider=try XCTUnwrap(CGDataProvider(data:Data(pixels) as CFData))
        let image=try XCTUnwrap(CGImage(width:2,height:2,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:8,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent))
        let input=try JutsuImageProcessor73.input(image)
        XCTAssertEqual(input[[0,2,0,0]].floatValue,255)
        XCTAssertEqual(input[[0,0,0,0]].floatValue,0)
        XCTAssertEqual(input[[0,2,415,0]].floatValue,0)
        XCTAssertEqual(input[[0,0,415,0]].floatValue,255)
    }
    func testSharedCameraPixelBufferPathRecognizesTheSameTigerPose() throws {
        let path=try XCTUnwrap(Bundle.main.url(forResource:"Jutsu73Reference-tiger",withExtension:"jpg"))
        let image=try XCTUnwrap(UIImage(contentsOfFile:path.path)?.cgImage)
        var value:CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil,image.width,image.height,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&value),kCVReturnSuccess)
        let pixels=try XCTUnwrap(value);CVPixelBufferLockBaseAddress(pixels,[])
        let info=CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue
        let bitmap=try XCTUnwrap(CGContext(data:CVPixelBufferGetBaseAddress(pixels),width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixels),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info))
        bitmap.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));CVPixelBufferUnlockBaseAddress(pixels,[])
        XCTAssertEqual(try JutsuImageProcessor73().predict(pixels,orientation:.up)?.seal,.tiger)
    }
    func testCompiledCoreMLDoesNotDetectASealInAPlainGrayImage() throws {
        let pixels=[UInt8](repeating:114,count:64*64*4)
        let provider=try XCTUnwrap(CGDataProvider(data:Data(pixels) as CFData))
        let image=try XCTUnwrap(CGImage(width:64,height:64,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:64*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent))
        XCTAssertNil(try JutsuImageProcessor73().predict(image))
    }
    @MainActor func testHUDShowsConfirmedVisualSealAndOnePalmLaunchInBothExistingEyeOverlays() throws {
        let state=JutsuHUD73(seals:JutsuRecipe73.recipe(.fire).seals,power:.fire,phase:.prepared)
        let renderer=ImageRenderer(content:HStack(spacing:24){JutsuFeedbackHUD73(state:state);JutsuFeedbackHUD73(state:state)}.padding(12).background(.black))
        renderer.scale=3;let image=try XCTUnwrap(renderer.uiImage)
        let attachment=XCTAttachment(image:image);attachment.name="JUTSU73-DUAL-HUD";attachment.lifetime = .keepAlways;add(attachment)
    }
    @MainActor func testServiceRoutesRealSealGuidesAndIgnoresLateHUDUpdatesAfterExit() {
        let kit=MegaKitService70();kit.beginConjurations71()
        XCTAssertTrue(kit.status.contains("encaixadas"));XCTAssertTrue(kit.handle("jutsu selo dog"))
        XCTAssertTrue(kit.status.contains("punho"))
        let ready=JutsuHUD73(seals:[.horse,.snake,.tiger],power:.fire,phase:.prepared)
        kit.ritualHUD73(ready);XCTAssertEqual(kit.jutsuHUD73,ready)
        kit.stop();kit.ritualHUD73(ready);XCTAssertEqual(kit.jutsuHUD73,JutsuHUD73())
    }
}
