import XCTest
import CoreGraphics
import SwiftUI
import UIKit
@testable import JarvisPhone

final class RealLifeLibrasTests:XCTestCase {
    /// Kinematic test fixture, NOT a claim of camera recognition accuracy.
    private func gestureHand(_ gesture:RealLifeSimpleGesture)->[CGPoint?] {
        var p=[CGPoint](repeating:.zero,count:21);p[0]=CGPoint(x:0,y:1.3)
        let bases=[CGPoint(x:-0.55,y:0),CGPoint(x:0,y:-0.1),CGPoint(x:0.45,y:0),CGPoint(x:0.8,y:0.15)]
        let extended:[Bool]
        switch gesture {
        case .love,.rock:extended=[true,false,false,true]
        case .shaka:extended=[false,false,false,true]
        case .positive,.negative:extended=[false,false,false,false]
        case .peace:extended=[true,true,false,false]
        case .okay:extended=[false,true,true,true]
        case .stop:extended=[true,true,true,true]
        }
        for finger in 0..<4 {
            let m=5+finger*4,b=bases[finger];p[m]=b
            p[m+1]=CGPoint(x:b.x,y:b.y-0.40)
            p[m+2]=CGPoint(x:b.x,y:b.y+(extended[finger] ? -0.8 : 0.25))
            p[m+3]=CGPoint(x:b.x+(gesture == .peace && finger==0 ? -0.15 : 0),y:b.y+(extended[finger] ? -1.15 : 0.5))
        }
        p[1]=CGPoint(x:-0.5,y:0.8)
        if [.rock,.peace].contains(gesture) {
            p[2]=CGPoint(x:-0.55,y:0.6);p[3]=CGPoint(x:-0.30,y:0.30);p[4]=CGPoint(x:-0.25,y:0.05)
        } else if [.positive,.negative].contains(gesture) {
            let direction:CGFloat=gesture == .positive ? -1 : 1
            p[2]=CGPoint(x:-1.5,y:0.65);p[3]=CGPoint(x:-1.5,y:0.65+direction*0.7);p[4]=CGPoint(x:-1.5,y:0.65+direction*1.65)
        } else if gesture == .okay {
            p[2]=CGPoint(x:-0.95,y:0.7);p[3]=CGPoint(x:-0.8,y:0.6);p[4]=p[8]
        } else {
            p[2]=CGPoint(x:-0.95,y:0.55);p[3]=CGPoint(x:-1.45,y:0.3);p[4]=CGPoint(x:-1.95,y:0.05)
        }
        return p.map{CGPoint(x:$0.x*100+350,y:$0.y*100+300)}
    }

    func testSimpleGestureCatalogDistinguishesLoveFromRockAndAllEightShapes() {
        XCTAssertEqual(RealLifeSimpleGesture.allCases.count,8)
        for gesture in RealLifeSimpleGesture.allCases {
            XCTAssertEqual(RealLifeSimpleGesture.match(gestureHand(gesture)),gesture,gesture.rawValue)
        }
        XCTAssertNotEqual(RealLifeSimpleGesture.love.title,RealLifeSimpleGesture.rock.title)
    }

    func testSimpleGesturesAreScaleAndMirrorInvariantWithoutReversingThumbDirection() {
        for gesture in RealLifeSimpleGesture.allCases {
            for mirror:CGFloat in [-1,1] {
                let moved=gestureHand(gesture).map{$0.map{CGPoint(x:$0.x*mirror*1.8+40,y:$0.y*1.8-75)}}
                XCTAssertEqual(RealLifeSimpleGesture.match(moved),gesture)
            }
        }
        // A sideways thumb is not a yes/no response.
        let sideways=gestureHand(.positive).map{$0.map{CGPoint(x:-$0.y,y:$0.x)}}
        XCTAssertNil(RealLifeSimpleGesture.match(sideways))
    }

    func testGestureConsensusNeedsThreeFramesAndTwoHundredMillisecondsAndRearmsAfterRelease() {
        var reader=RealLifeGestureRecognizer();let hand=gestureHand(.love)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:0).label)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:0.1).label)
        let found=reader.consume(hands:[hand],timestamp:0.21)
        XCTAssertEqual(found.label,"Eu te amo");XCTAssertEqual(found.category,.gesture);XCTAssertTrue(found.isNew)
        XCTAssertFalse(reader.consume(hands:[hand],timestamp:0.24).isNew)
        _=reader.consume(hands:[],timestamp:0.25)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:0.26).label)
        _=reader.consume(hands:[hand],timestamp:0.36)
        XCTAssertTrue(reader.consume(hands:[hand],timestamp:0.47).isNew)
    }

    func testGesturesRejectCroppedDegenerateAndTwoHandsAndDoNotBridgeAFrameGap() {
        let hand=gestureHand(.rock)
        var missing=hand;missing[4]=nil
        var bad=hand;bad[8]=CGPoint(x:CGFloat.nan,y:0)
        for input in [missing,bad,[CGPoint?](repeating:.zero,count:21),Array(hand.prefix(20))] {
            XCTAssertNil(RealLifeSimpleGesture.match(input))
        }
        var reader=RealLifeGestureRecognizer()
        XCTAssertNil(reader.consume(hands:[hand,hand],timestamp:0).label)
        _=reader.consume(hands:[hand],timestamp:1);_=reader.consume(hands:[hand],timestamp:1.1)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:1.8).label)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:1.7).label)
        XCTAssertNil(reader.consume(hands:[hand],timestamp:.nan).label)
    }

    func testCombinedGesturesWorkWithoutAlphabetModelAndKeepLettersExplicit() throws {
        var noModel=RealLifeSignReader(model:nil);let gesture=gestureHand(.love)
        _=noModel.consume(hands:[gesture],timestamp:0,profile:.combined)
        _=noModel.consume(hands:[gesture],timestamp:0.1,profile:.combined)
        XCTAssertEqual(noModel.consume(hands:[gesture],timestamp:0.21,profile:.combined).label,"Eu te amo")
        let m=try model(),raw=try hand("V",model:m)
        var reader=RealLifeSignReader(model:m)
        _=reader.consume(hands:[raw],timestamp:0,profile:.letters)
        _=reader.consume(hands:[raw],timestamp:0.1,profile:.letters)
        let letter=reader.consume(hands:[raw],timestamp:0.21,profile:.letters)
        XCTAssertEqual(letter.label,"V");XCTAssertEqual(letter.category,.letter)
        XCTAssertNil(reader.consume(hands:[gesture],timestamp:0.22,profile:.gestures).label,"A profile switch must begin a new consensus")
    }

    @MainActor func testGestureProfileAndHistoryStayLocalAndReuseTheLibrasWorkspace() async throws {
        let engine=RealLifeEngine();engine.setMode(.libras)
        XCTAssertEqual(engine.signProfile,.combined)
        XCTAssertEqual(engine.handleAction("modo palavras"),"Reconhecimento: Gestos.")
        XCTAssertEqual(engine.mode,.libras);XCTAssertEqual(engine.signProfile,.gestures)
        let hand=gestureHand(.positive)
        for time in [0.0,0.1,0.21,0.24] {
            engine.landmarks([hand],time:time)
            try await Task.sleep(for:.milliseconds(35))
        }
        XCTAssertEqual(engine.sign?.label,"Positivo");XCTAssertEqual(engine.signHistory,["Positivo"])
        let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous=scene.windows.first(where: \.isKeyWindow)
        let window=UIWindow(windowScene:scene);window.frame=CGRect(x:0,y:0,width:390,height:844)
        let assistant=RemoteAssistant()
        let host=UIHostingController(rootView:RealLifeOverlay(engine:engine,assistant:assistant,headset:false,clean:false).background(Color.black))
        window.rootViewController=host;window.makeKeyAndVisible()
        defer { window.isHidden=true;previous?.makeKeyAndVisible() }
        try await Task.sleep(for:.milliseconds(250))
        host.view.layoutIfNeeded()
        let image=UIGraphicsImageRenderer(size:window.bounds.size).image { _ in host.view.drawHierarchy(in:window.bounds,afterScreenUpdates:true) }
        let attachment=XCTAttachment(image:image);attachment.name="VidaReal-49-gestos-positivo";attachment.lifetime = .keepAlways;add(attachment)
        engine.setSignProfile(.letters);XCTAssertNil(engine.sign)
        engine.clearSignHistory();XCTAssertTrue(engine.signHistory.isEmpty)
        engine.stop()
    }
    private func model() throws -> RealLifeLibrasModel { try RealLifeLibrasModel.load() }
    private func hand(_ letter:String,model:RealLifeLibrasModel) throws -> [CGPoint?] {
        let pose=try XCTUnwrap(model.poses.first{$0.letter==letter})
        return pose.points.map{CGPoint(x:$0[0]*90+200,y:$0[1]*90+200)}
    }

    func testLibrasModelHasLicensedLearnedStaticClassesAndRealPoses() throws {
        let m=try model();try m.validate()
        XCTAssertEqual(m.language,"bzs") // ISO 639-3: Brazilian Sign Language.
        XCTAssertEqual(m.labels,Array("ABCDEILMNORSUVW").map(String.init))
        XCTAssertEqual(m.source.license,"MIT")
        XCTAssertEqual(m.source.commit,"71fe7281ffc03045f27c0131ece3ccae1813d6b3")
        XCTAssertEqual(m.layers.map(\.inputCount),[42,64,32])
        XCTAssertEqual(m.layers.map(\.outputCount),[64,32,15])
        XCTAssertEqual(m.poses.count,15)
        for pose in m.poses {
            XCTAssertEqual(pose.points.count,21)
            XCTAssertTrue(pose.sample.hasPrefix(pose.letter+"/"))
            let f=try XCTUnwrap(RealLifeLibrasModel.features(pose.points.map{CGPoint(x:$0[0],y:$0[1])}))
            for (a,b) in zip(f,pose.sampleFeature) { XCTAssertEqual(a,b,accuracy:0.000005) }
        }
    }

    func testLibrasFeaturesSurviveTranslationScaleRotationAndMirroredHand() throws {
        let m=try model(),raw=try hand("L",model:m)
        let original=try XCTUnwrap(RealLifeLibrasModel.features(raw))
        for mirror:CGFloat in [-1,1] {
            let angle:CGFloat=0.71,c=cos(angle),s=sin(angle)
            let moved=raw.map{point -> CGPoint? in
                guard let point else { return nil }
                let x=point.x*mirror*2.3,y=point.y*2.3
                return CGPoint(x:x*c-y*s+400,y:x*s+y*c-250)
            }
            let f=try XCTUnwrap(RealLifeLibrasModel.features(moved))
            for (a,b) in zip(original,f) { XCTAssertEqual(a,b,accuracy:0.000001) }
        }
        XCTAssertNil(RealLifeLibrasModel.features([CGPoint?](repeating:CGPoint.zero,count:21)))
        var missing=raw;missing[4]=nil;XCTAssertNil(RealLifeLibrasModel.features(missing))
    }

    func testLibrasConfirmsARealSampleAfter200MillisecondsAndEmitsOnce() throws {
        let m=try model(),raw=try hand("L",model:m)
        var reader=RealLifeLibrasRecognizer(model:m)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:0).label)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:0.1).label)
        let result=reader.consume(hands:[raw],timestamp:0.21)
        XCTAssertEqual(result.label,"L");XCTAssertTrue(result.isNew)
        XCTAssertGreaterThanOrEqual(result.confidence,m.thresholds.probability)
        XCTAssertEqual(result.progress,1)
        XCTAssertEqual(reader.consume(hands:[raw],timestamp:0.28).label,"L")
        XCTAssertFalse(reader.consume(hands:[raw],timestamp:0.35).isNew)
        XCTAssertNil(reader.consume(hands:[],timestamp:0.4).label)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:0.45).label)
        _=reader.consume(hands:[raw],timestamp:0.55)
        XCTAssertTrue(reader.consume(hands:[raw],timestamp:0.67).isNew)
    }

    func testLibrasNeverInventsLettersForMissingOrAmbiguousHandData() throws {
        let m=try model(),raw=try hand("L",model:m)
        var reader=RealLifeLibrasRecognizer(model:m)
        XCTAssertNil(reader.consume(hands:[raw,raw],timestamp:0).label)
        XCTAssertNil(reader.consume(hands:[],timestamp:0.1).label)
        var bad=raw;bad[8]=CGPoint(x:CGFloat.nan,y:0)
        XCTAssertNil(reader.consume(hands:[bad],timestamp:0.2).label)
        let line=(0..<21).map{Optional(CGPoint(x:Double($0)*8,y:Double($0)*8))}
        for time in [0.3,0.4,0.51] { XCTAssertNil(reader.consume(hands:[line],timestamp:time).label) }
        var unavailable=RealLifeLibrasRecognizer(model:nil)
        let result=unavailable.consume(hands:[raw],timestamp:1)
        XCTAssertNil(result.label);XCTAssertTrue(result.status.contains("não incluído"))
    }

    func testLibrasDoesNotConfirmAcrossAFrameGapOrReversedClock() throws {
        let m=try model(),raw=try hand("L",model:m)
        var reader=RealLifeLibrasRecognizer(model:m)
        _=reader.consume(hands:[raw],timestamp:1)
        _=reader.consume(hands:[raw],timestamp:1.1)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:1.8).label)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:1.7).label)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:.nan).label)
        XCTAssertNil(reader.consume(hands:[raw],timestamp:2).label)
    }

    func testLibrasSigningSpellsOnlyValidatedLettersAndDoesNotFoldDynamicCedilla() throws {
        let plan=RealLifeSigningPlan(text:"Olá, João! Ç",model:try model())
        XCTAssertEqual(plan.tokens.filter{$0.pose != nil}.map(\.text),["O","L","A","O","A","O"])
        XCTAssertEqual(plan.unsupported,["J","Ç"])
        XCTAssertNil(plan.tokens.first{$0.text=="J"}?.pose)
        XCTAssertNil(plan.tokens.first{$0.text=="Ç"}?.pose)
        let limited=RealLifeSigningPlan(text:String(repeating:"A",count:500),model:try model())
        XCTAssertEqual(limited.tokens.count,120)
    }

    func testLibrasModelRejectsCorruptWeightsRatherThanCrashingInference() throws {
        let url=try XCTUnwrap(Bundle.main.url(forResource:"RealLifeLibrasModel",withExtension:"json"))
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
        var layers=try XCTUnwrap(json["layers"] as? [[String:Any]])
        layers[0]["weights"]=[0.0];json["layers"]=layers
        XCTAssertThrowsError(try RealLifeLibrasModel.decode(JSONSerialization.data(withJSONObject:json)))
    }
}
