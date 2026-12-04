import XCTest
import CoreGraphics
@testable import JarvisPhone

final class RealLifeLibrasTests:XCTestCase {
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
