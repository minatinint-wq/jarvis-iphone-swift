import ARKit
import SceneKit
import UIKit

@MainActor final class PowerScene70 {
    private weak var view:ARSCNView?
    private let root=SCNNode()
    private var palm:SCNNode?
    private var held:SCNNode?
    private var heldDepth:Float=0.7
    private var gesture=PowerGesture70()
    private var lastSample:SpatialHandSample?
    private var effects:[(SCNNode,Double)]=[]
    private var anchors:[ARAnchor]=[]
    private var lastFrame:Double=0
    private(set) var selected:Power70?
    var feedback:((String)->Void)?
    init(view:ARSCNView) {self.view=view;root.name="MegaKit70";view.scene.rootNode.addChildNode(root)}
    func select(_ power:Power70?) {
        suspend();selected=power
        if let power {feedback?(power.title+". "+power.instructions)}
    }
    func suspend() {
        gesture.reset();lastSample=nil;palm?.removeFromParentNode();palm=nil
        if let held {held.physicsBody?.type = .dynamic};held=nil
    }
    func clear() {
        suspend();selected=nil
        for anchor in anchors {view?.session.remove(anchor:anchor)}
        anchors=[];root.childNodes.forEach{$0.removeFromParentNode()};effects=[]
    }
    private func material(_ color:UIColor,glow:Bool=true)->SCNMaterial {
        let m=SCNMaterial();m.diffuse.contents=color;m.emission.contents=glow ? color.withAlphaComponent(0.45):UIColor.black
        m.lightingModel=glow ? .constant:.physicallyBased;m.roughness.contents=0.35;m.metalness.contents=glow ? 0:0.7
        m.isDoubleSided=true;return m
    }
    private func ball(_ radius:CGFloat,_ color:UIColor)->SCNNode {
        let mesh=SCNSphere(radius:radius);mesh.segmentCount=16;mesh.firstMaterial=material(color)
        return SCNNode(geometry:mesh)
    }
    private func ring(_ radius:CGFloat,_ color:UIColor)->SCNNode {
        let shape=SCNTorus(ringRadius:radius,pipeRadius:0.004);shape.ringSegmentCount=40;shape.pipeSegmentCount=6;shape.firstMaterial=material(color)
        return SCNNode(geometry:shape)
    }
    private func line(_ a:SIMD3<Float>,_ b:SIMD3<Float>,color:UIColor,radius:CGFloat=0.004)->SCNNode {
        let d=b-a,length=simd_length(d),shape=SCNCylinder(radius:radius,height:CGFloat(max(0.001,length)))
        shape.radialSegmentCount=6;shape.firstMaterial=material(color)
        let n=SCNNode(geometry:shape);n.simdPosition=(a+b)/2
        if length>0.001 {n.simdOrientation=simd_quatf(from:SIMD3(0,1,0),to:d/length)}
        return n
    }
    private func retain(_ n:SCNNode,seconds:Double,anchored:Bool=false) {
        guard let view else {return}
        while effects.count>=48 {let old=effects.removeFirst();old.0.removeFromParentNode()}
        root.addChildNode(n);effects.append((n,ProcessInfo.processInfo.systemUptime+seconds))
        if anchored,anchors.count<16 {
            let a=ARAnchor(name:"MegaEffect70",transform:n.simdTransform);anchors.append(a);view.session.add(anchor:a)
            n.name="MegaEffect70:"+a.identifier.uuidString
        }
        n.runAction(.sequence([.wait(duration:max(0,seconds-0.5)),.fadeOut(duration:0.5),.removeFromParentNode()]))
    }
    func update(_ anchor:ARAnchor) {
        if let n=root.childNode(withName:"MegaEffect70:"+anchor.identifier.uuidString,recursively:false) {n.simdTransform=anchor.transform}
    }
    private func ray(_ point:CGPoint)->(SIMD3<Float>,SIMD3<Float>)? {
        guard let view,let frame=view.session.currentFrame else {return nil}
        let t=frame.camera.transform.columns.3,eye=SIMD3(t.x,t.y,t.z)
        let p=view.unprojectPoint(SCNVector3(Float(point.x),Float(point.y),0.95)),d=SIMD3(p.x,p.y,p.z)-eye
        guard simd_length(d)>0.001 else {return nil}
        return (eye,simd_normalize(d))
    }
    private func position(_ sample:SpatialHandSample)->SIMD3<Float>? {
        guard let (eye,d)=ray(sample.palmPoint ?? sample.point) else {return nil}
        if let p=sample.palmWorld,simd_distance(p,eye)>0.15,simd_distance(p,eye)<1.6 {return p}
        return eye+d*0.5
    }
    private func surface(_ point:CGPoint,horizontal:Bool=false)->ARRaycastResult? {
        guard let view,let q=view.raycastQuery(from:point,allowing:.existingPlaneGeometry,alignment:horizontal ? .horizontal:.any),let eye=ray(point)?.0 else {return nil}
        return view.session.raycast(q).first {h in
            let p=h.worldTransform.columns.3,dist=simd_distance(eye,SIMD3(p.x,p.y,p.z))
            return dist>0.25 && dist<5
        }
    }
    @discardableResult func hand(_ sample:SpatialHandSample?,blocked:Bool,stable:Bool)->Bool {
        guard let power=selected else {return false}
        guard !blocked,stable,let sample,let p=position(sample) else {suspend();return false}
        lastSample=sample
        if power == .telekinesis {return telekinesis(sample)}
        if [.shield,.fire,.swarm,.whip,.bow,.energy].contains(power) {
            if palm==nil {let n=SCNNode();root.addChildNode(n);palm=n;decorate(n,power:power)}
            palm?.simdPosition=p
            if let camera=view?.session.currentFrame?.camera.transform {
                palm?.simdOrientation=simd_quatf(camera)
            }
            palm?.isHidden = !sample.openPalm && !gesture.charging && sample.ratio>0.52 && power != .bow
            let span=sample.dualPinch.flatMap{$0.count==2 ? hypot($0[0].x-$0[1].x,$0[0].y-$0[1].y):nil}
            let scale=span.map{Float(min(2,max(0.5,$0/180)))} ?? (gesture.charging ? 1.25:0.75)
            palm?.simdScale=SIMD3(repeating:scale)
        }
        let fired=gesture.update(ratio:sample.ratio,time:sample.time,blocked:false)
        if fired {cast(point:sample.point,origin:p,power:power)}
        return true
    }
    private func decorate(_ node:SCNNode,power:Power70) {
        switch power {
        case .shield:
            for (i,r) in [0.10,0.18,0.25].enumerated() {
                let hoop=ring(r,.systemOrange);hoop.eulerAngles.x = .pi/2;node.addChildNode(hoop)
                hoop.runAction(.repeatForever(.rotateBy(x:0,y:0,z:i%2==0 ? .pi:-Double.pi,duration:3+Double(i))))
            }
            let pane=SCNPlane(width:0.45,height:0.45);pane.firstMaterial=material(UIColor.systemOrange.withAlphaComponent(0.06));node.addChildNode(SCNNode(geometry:pane))
        case .swarm:
            for i in 0..<12 {
                let pivot=SCNNode(),drone=SCNNode(geometry:SCNBox(width:0.025,height:0.012,length:0.02,chamferRadius:0.004))
                drone.geometry?.firstMaterial=material(.cyan);drone.position=SCNVector3(0.1+Float(i%3)*0.04,Float(i%4)*0.025,0)
                pivot.eulerAngles.y=Float(i)*0.52;pivot.addChildNode(drone);node.addChildNode(pivot)
                pivot.runAction(.repeatForever(.rotateBy(x:0,y:.pi*2,z:0,duration:2+Double(i%3))))
            }
        case .whip:
            for i in 0..<12 {let n=ball(0.009,.cyan);n.position=SCNVector3(Float(i)*0.018,sin(Float(i)*0.6)*0.035,0);node.addChildNode(n)}
        case .bow:
            let bow=ring(0.18,.cyan);bow.eulerAngles.z = .pi/2;bow.scale=SCNVector3(0.45,1,1);node.addChildNode(bow)
            node.addChildNode(line(SIMD3(0,-0.18,0),SIMD3(0,0.18,0),color:.white,radius:0.001))
        default:
            node.addChildNode(ball(power == .fire ? 0.045:0.065,power == .fire ? .systemOrange:.cyan))
            let orbit=ring(0.085,power == .fire ? .systemRed:.systemBlue);node.addChildNode(orbit)
            orbit.runAction(.repeatForever(.rotateBy(x:.pi,y:.pi,z:0,duration:2)))
        }
    }
    func castVoice() {
        guard let power=selected,let view else {feedback?("Selecione um poder no Mega Kit.");return}
        guard case .normal?=view.session.currentFrame?.camera.trackingState else {feedback?("Aguarde a câmera estabilizar para lançar.");return}
        let point=lastSample?.point ?? CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        guard let (eye,d)=ray(point) else {return}
        cast(point:point,origin:lastSample.flatMap(position) ?? eye+d*0.4,power:power)
    }
    private func cast(point:CGPoint,origin:SIMD3<Float>,power:Power70) {
        guard let view,let (_,direction)=ray(point) else {return}
        let hit=surface(point,horizontal:power == .build)
        if [.ice,.build,.transform,.rift].contains(power),hit==nil {
            feedback?(power == .build ? "Mostre um trecho livre do piso reconhecido.":"Aponte para uma superfície já reconhecida.");return
        }
        let column=hit?.worldTransform.columns.3
        var target=column.map{SIMD3($0.x,$0.y,$0.z)} ?? origin+direction*1.8
        // A virtual object's surface wins over a wall behind it.
        if let h=view.scene.rootNode.hitTestWithSegment(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(target.x,target.y,target.z),options:[SCNHitTestOption.categoryBitMask:1<<14,SCNHitTestOption.searchMode:SCNHitTestSearchMode.closest.rawValue]).first {
            target=SIMD3(h.worldCoordinates.x,h.worldCoordinates.y,h.worldCoordinates.z)
            h.node.physicsBody?.applyForce(SCNVector3(direction.x*0.5,direction.y*0.5,direction.z*0.5),asImpulse:true)
        }
        UISound69.shared.play(.command)
        if let audio=SCNAudioSource(fileNamed:"power70-"+power.rawValue+".wav") {
            audio.volume=0.12;audio.isPositional=true;audio.load()
            let source=SCNNode();source.simdPosition=origin;retain(source,seconds:1.2);source.addAudioPlayer(SCNAudioPlayer(source:audio))
        }
        switch power {
        case .lightning,.whip:
            let n=SCNNode();for i in 0..<12 {
                let a=Float(i)/12,b=Float(i+1)/12
                let jitter=SIMD3<Float>(sin(Float(i)*4.1)*0.035,cos(Float(i)*2.8)*0.035,0)
                n.addChildNode(line(origin+(target-origin)*a+jitter,origin+(target-origin)*b,color:.cyan,radius:0.003))
            };retain(n,seconds:0.35)
        case .shield:break
        case .telekinesis:feedback?(power.instructions)
        case .ice,.transform:
            guard let hit else {return};let patch=SCNNode();patch.simdTransform=hit.worldTransform
            for i in 0..<12 {
                let angle=Float(i)*2.399,r=Float(i%4)*0.05
                let shape=SCNCone(topRadius:0,bottomRadius:0.025,height:power == .ice ? 0.10:0.035);shape.radialSegmentCount=5
                shape.firstMaterial=material(power == .ice ? .systemTeal:.systemPurple)
                let crystal=SCNNode(geometry:shape);crystal.position=SCNVector3(cos(angle)*r,0.025,sin(angle)*r);patch.addChildNode(crystal)
                crystal.scale=SCNVector3(0.01,0.01,0.01);crystal.runAction(.sequence([.wait(duration:Double(i)*0.035),.scale(to:1,duration:0.4)]))
            };retain(patch,seconds:15,anchored:true)
        case .rift:
            guard let hit else {return};let rift=SCNNode();rift.simdTransform=hit.worldTransform
            let opening=SCNShape(path:UIBezierPath(ovalIn:CGRect(x:-0.13,y:-0.23,width:0.26,height:0.46)),extrusionDepth:0.002)
            let portalMaterial=material(.systemIndigo)
            if let image=UIImage(named:"Mega70_portal.jpg") {portalMaterial.diffuse.contents=image;portalMaterial.emission.contents=UIColor.darkGray}
            opening.firstMaterial=portalMaterial
            let window=SCNNode(geometry:opening);window.eulerAngles.x = -.pi/2;window.position.y=0.008;rift.addChildNode(window)
            let hoop=ring(0.23,.systemPurple);hoop.scale=SCNVector3(0.55,1,1);rift.addChildNode(hoop)
            for i in 0..<16 {let spark=ball(0.009,.cyan);spark.position=SCNVector3(cos(Float(i) * .pi/8)*0.13,0,sin(Float(i) * .pi/8)*0.24);rift.addChildNode(spark)}
            retain(rift,seconds:20,anchored:true)
        case .build:
            guard let hit else {return};let tower=SCNNode();tower.simdTransform=hit.worldTransform
            for i in 0..<6 {let shape=SCNBox(width:0.22,height:0.07,length:0.22,chamferRadius:0.008);shape.firstMaterial=material(i%2==0 ? .darkGray:.cyan,glow:i%2 != 0)
                let part=SCNNode(geometry:shape);part.position.y=Float(i)*0.075+0.035;tower.addChildNode(part);part.opacity=0;part.runAction(.sequence([.wait(duration:Double(i)*0.1),.fadeIn(duration:0.25)]))
            };retain(tower,seconds:30,anchored:true)
        case .shockwave:
            let n=ring(0.08,.cyan);n.simdPosition=origin;n.eulerAngles.x = .pi/2
            retain(n,seconds:1);n.runAction(.group([.scale(to:12,duration:0.9),.move(to:SCNVector3(target.x,target.y,target.z),duration:0.9)]))
            for node in root.childNodes where node.userData?["movable70"] as? Bool == true {
                let d=node.simdWorldPosition-origin;if simd_length(d)<2 {node.physicsBody?.applyForce(SCNVector3(d.x*0.4,0.2,d.z*0.4),asImpulse:true)}
            }
        case .swarm:
            for i in 0..<8 {projectile(from:origin+SIMD3(Float(i%3)*0.03,Float(i/3)*0.03,0),to:target,radius:0.012,color:.cyan,delay:Double(i)*0.035)}
        default:projectile(from:origin,to:target,radius:power == .energy ? 0.09:power == .fire ? 0.045:0.022,color:power == .fire ? .systemOrange:.cyan)
        }
    }
    private func projectile(from:SIMD3<Float>,to:SIMD3<Float>,radius:CGFloat,color:UIColor,delay:Double=0) {
        let n=ball(radius,color);n.simdPosition=from
        retain(n,seconds:1.2+delay)
        n.runAction(.sequence([.wait(duration:delay),.move(to:SCNVector3(to.x,to.y,to.z),duration:0.22),.scale(to:2.5,duration:0.15),.fadeOut(duration:0.18)]))
    }
    private func telekinesis(_ sample:SpatialHandSample)->Bool {
        guard let view,let (eye,d)=ray(sample.point) else {return true}
        if sample.ratio.isFinite && sample.ratio<0.28 {
            if held==nil {
                if let hit=view.hitTest(sample.point,options:[SCNHitTestOption.categoryBitMask:1<<14]).first {
                    var node:SCNNode?=hit.node
                    while let candidate=node,candidate !== root {
                        if candidate.userData?["movable70"] as? Bool == true {held=candidate;heldDepth=min(2,max(0.3,simd_distance(eye,candidate.simdWorldPosition)));candidate.physicsBody?.type = .kinematic;break}
                        node=candidate.parent
                    }
                }
            }
            if let held {held.simdWorldPosition=held.simdWorldPosition+(eye+d*heldDepth-held.simdWorldPosition)*0.35}
        } else if sample.ratio>0.52 {if let held {held.physicsBody?.type = .dynamic};held=nil}
        return true
    }
    func frame(time:Double,stable:Bool) {
        guard time-lastFrame>0.03 else {return};lastFrame=time
        if !stable {suspend()}
        let now=ProcessInfo.processInfo.systemUptime
        effects.removeAll{item in if item.1<now {item.0.removeFromParentNode();return true};return false}
        let alive=Set(root.childNodes.compactMap{node->UUID? in guard let name=node.name,name.hasPrefix("MegaEffect70:") else {return nil};return UUID(uuidString:String(name.dropFirst(13)))})
        for a in anchors where !alive.contains(a.identifier) {view?.session.remove(anchor:a)}
        anchors.removeAll{!alive.contains($0.identifier)}
    }
    func showGeometry(_ node:SCNNode,at pose:simd_float4x4,seconds:Double=120,movable:Bool=true) {
        node.simdTransform=pose
        if movable {node.userData=["movable70":true];node.enumerateChildNodes{n,_ in n.categoryBitMask=1<<14};node.categoryBitMask=1<<14}
        retain(node,seconds:seconds,anchored:!movable)
    }
    func game() {
        guard let view,let hit=surface(CGPoint(x:view.bounds.midX,y:view.bounds.height*0.65),horizontal:true) else {feedback?("Mostre um trecho livre do chão para montar os alvos.");return}
        let game=SCNNode();game.simdTransform=hit.worldTransform
        let base=SCNNode(geometry:SCNBox(width:0.8,height:0.03,length:0.8,chamferRadius:0.01));base.geometry?.firstMaterial=material(.darkGray,glow:false);base.position.y = -0.02;base.physicsBody=SCNPhysicsBody(type:.static,shape:nil);game.addChildNode(base)
        for i in 0..<6 {
            let mesh=SCNCapsule(capRadius:0.025,height:0.12);mesh.radialSegmentCount=8;mesh.firstMaterial=material(i%2==0 ? .cyan:.systemOrange)
            let pin=SCNNode(geometry:mesh);pin.position=SCNVector3(Float(i%3)*0.14-0.14,0.09,Float(i/3)*0.14-0.08);pin.physicsBody=SCNPhysicsBody(type:.dynamic,shape:nil);pin.physicsBody?.mass=0.12;pin.categoryBitMask=1<<14;pin.userData=["movable70":true];game.addChildNode(pin)
        }
        retain(game,seconds:120,anchored:true);feedback?("Alvos prontos. Use repulsor para derrubar ou telecinese para pegar.")
    }
}
