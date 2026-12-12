import XCTest
@testable import JarvisPhone

final class Perception68Tests:XCTestCase {
    let signature=(0..<64).map{UInt8(($0*13)%240)}
    func row(_ label:String="laptop")->RealLifeDetection {
        RealLifeDetection(label:label,box:CGRect(x:0.2,y:0.2,width:0.4,height:0.3),confidence:0.9)
    }
    func testRememberReappearingObjectButNeverReturnOffscreenBox() {
        var memory=DetectionMemory68();let first=row()
        _=memory.recall([first],signatures:[first.id:signature],at:1)
        _=memory.recall([first],signatures:[first.id:signature],at:2)
        XCTAssertTrue(memory.recall([],signatures:[:],at:4).isEmpty)
        let other=row();let output=memory.recall([other],signatures:[other.id:signature],at:7)
        XCTAssertEqual(output.first?.id,first.id);XCTAssertTrue(output.first?.recalled68==true)
        XCTAssertNil(output.first?.plate);XCTAssertNil(output.first?.registration)
    }
    func testAmbiguousIdenticalObjectsNeverMergeAndPeopleNeverRemembered() {
        var memory=DetectionMemory68();let a=row(),b=row(),person=row("person")
        for time in [1.0,2.0] {_=memory.recall([a,b,person],signatures:[a.id:signature,b.id:signature,person.id:signature],at:time)}
        XCTAssertNil(memory.entries[person.id])
        let c=row();let output=memory.recall([c],signatures:[c.id:signature],at:6)
        XCTAssertEqual(output.first?.id,c.id);XCTAssertFalse(output.first?.recalled68==true)
    }
    func testFlatOrExpiredAppearanceCannotEstablishIdentity() {
        var memory=DetectionMemory68();let a=row();let flat=[UInt8](repeating:10,count:64)
        for time in [1.0,2.0] {_=memory.recall([a],signatures:[a.id:flat],at:time)}
        let b=row();XCTAssertEqual(memory.recall([b],signatures:[b.id:flat],at:4).first?.id,b.id)
        let c=row();XCTAssertEqual(memory.recall([c],signatures:[c.id:flat],at:130).first?.id,c.id)
        memory.clear();XCTAssertTrue(memory.entries.isEmpty)
    }
    func testMemoryBoundAndHandThermalBackpressure() {
        var memory=DetectionMemory68()
        for t in 0..<100 {let item=row();_=memory.recall([item],signatures:[item.id:signature],at:Double(t));memory.commit([item],at:Double(t))}
        XCTAssertLessThanOrEqual(memory.entries.count,64)
        var budget=PerceptionBudget68()
        XCTAssertGreaterThan(budget.interval(hands:true,requested:true,thermal:0),budget.interval(hands:false,requested:true,thermal:0))
        budget.observe(milliseconds:400)
        XCTAssertGreaterThanOrEqual(budget.interval(hands:true,requested:false,thermal:0),2)
        XCTAssertGreaterThanOrEqual(budget.interval(hands:false,requested:true,thermal:3),2)
        budget.observe(milliseconds:.nan);XCTAssertEqual(budget.cost,400)
    }
}
