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
    private var dual70=false
    private var chargeOrigin70:SIMD3<Float>?
    private var lastSample:SpatialHandSample?
    private var effects:[(SCNNode,Double)]=[]
    private var anchors:[ARAnchor]=[]
    private var lastFrame:Double=0
    private let movable70=NSHashTable<SCNNode>.weakObjects()
    private var models70:[SCNNode]=[]
    private weak var panorama70:SCNNode?
    private weak var game70:SCNNode?
    private var pins70:[SCNNode]=[]
    private var score70=0
    private var knocked70=Set<ObjectIdentifier>()
    private(set) var selected:Power70?
    private(set) var jutsuEnabled71=false
    private var jutsu71=JutsuState71()
    private var jutsuHUD71=JutsuHUD71()
    private var visualState73=JutsuState73()
    private var visualHUD73=JutsuHUD73()
    private var palm73:CGPoint?,palmTime73 = -Double.infinity
    private var farFists73=false
    var onJutsuHUD73:((JutsuHUD73)->Void)?
    private var chakra71:SCNNode?
    private var jutsuOrigin71:SIMD3<Float>?
    var onJutsu71:((Power70?,String,Bool)->Void)?
    var onJutsuHUD71:((JutsuHUD71)->Void)?
    var feedback:((String)->Void)?
    var hitGame70:((CGPoint)->Void)?
    init(view:ARSCNView) {self.view=view;root.name="MegaKit70";view.scene.rootNode.addChildNode(root)}
    #if DEBUG
    func palmPreview70(_ power:Power70)->SCNNode {let n=SCNNode();decorate(n,power:power);return n}
    #endif
    func select(_ power:Power70?) {
        publishJutsuHUD71(.exit)
        jutsuEnabled71=false;jutsu71.reset();chakra71?.removeFromParentNode();chakra71=nil;jutsuOrigin71=nil
        suspend();selected=power
        if let power {feedback?(power.title+". "+power.instructions)}
    }
    func suspend() {
        let visualEngaged=visualState73.prepared != nil || !visualState73.prefix.isEmpty || visualState73.active != nil
        visualState73.reset();palm73=nil;palmTime73 = -.infinity;farFists73=false
        if visualEngaged {visualHUD73.update(.reset);onJutsuHUD73?(visualHUD73)}
        publishJutsuHUD71(.reset)
        if jutsuEnabled71 {
            let engaged=selected != nil || !jutsu71.prefix.isEmpty || jutsu71.prepared != nil || chakra71 != nil
            jutsu71.reset();selected=nil;chakra71?.removeFromParentNode();chakra71=nil;jutsuOrigin71=nil
            if engaged {onJutsu71?(nil,"Sequência interrompida. Mostre as duas mãos para recomeçar.",true)}
        }
        gesture.reset();dual70=false;chargeOrigin70=nil;lastSample=nil;palm?.removeFromParentNode();palm=nil
        if let held {held.physicsBody?.type = .dynamic};held=nil
    }
    func clear() {
        suspend();selected=nil;jutsuEnabled71=false
        for anchor in anchors {view?.session.remove(anchor:anchor)}
        anchors=[];root.childNodes.forEach{$0.removeFromParentNode()};effects=[];models70=[];pins70=[];movable70.removeAllObjects()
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
        while effects.count>=24 {let old=effects.removeFirst();old.0.removeFromParentNode()}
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
    private func footprint(_ hit:ARRaycastResult,radius:Float)->Bool {
        guard let plane=hit.anchor as? ARPlaneAnchor else{return false}
        let polygon=plane.geometry.boundaryVertices.map{SIMD2<Float>($0.x,$0.z)}
        let inverse=simd_inverse(plane.transform)
        for x in [-radius,radius] {for z in [-radius,radius] {
            let world=hit.worldTransform*SIMD4<Float>(x,0,z,1),local=inverse*world
            guard Self.inside70(SIMD2(local.x,local.z),polygon:polygon) else{return false}
        }}
        return true
    }
    static func inside70(_ point:SIMD2<Float>,polygon:[SIMD2<Float>])->Bool {
        guard polygon.count>=3,point.x.isFinite,point.y.isFinite else{return false}
        var result=false,j=polygon.count-1
        for i in polygon.indices {
            let a=polygon[i],b=polygon[j]
            if (a.y>point.y) != (b.y>point.y),point.x<(b.x-a.x)*(point.y-a.y)/(b.y-a.y)+a.x {result.toggle()}
            j=i
        }
        return result
    }
    @discardableResult func hand(_ sample:SpatialHandSample?,blocked:Bool,stable:Bool)->Bool {
        if jutsuEnabled71 {
            if blocked || !stable {suspend();return false}
            guard sample != nil,visualState73.active != nil else{palm?.isHidden=true;return true}
        }
        guard let power=selected else {return false}
        guard !blocked,stable,let sample,var p=position(sample) else {suspend();return false}
        if (power == .energy || power == .bow),let pair=sample.dualPinch,pair.count==2 {
            let middle=CGPoint(x:(pair[0].x+pair[1].x)/2,y:(pair[0].y+pair[1].y)/2)
            if let (eye,d)=ray(middle) {p=eye+d*min(0.9,max(0.25,simd_distance(eye,p)))}
        }
        lastSample=sample
        if jutsuEnabled71,let center=jutsuOrigin71 {p=center}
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
        if jutsuEnabled71 {return true}
        var ratio=sample.ratio
        if power == .energy || power == .bow {
            let pair=sample.observedPinchRatios70
            let two=pair.count==2 && pair.allSatisfy{$0.isFinite}
            if two != dual70 {gesture.reset();dual70=two}
            if two {ratio=pair.max() ?? .nan}
        }
        let fired=gesture.update(ratio:ratio,time:sample.time,blocked:false)
        if gesture.charging {chargeOrigin70=p}
        if fired {cast(point:sample.point,origin:chargeOrigin70 ?? p,power:power);chargeOrigin70=nil}
        return true
    }
    private func decorate(_ node:SCNNode,power:Power70) {
        switch power {
        case .shield:
            for (i,r) in [0.10,0.18,0.25].enumerated() {
                let hoop=ring(r,.systemOrange);hoop.eulerAngles.x = .pi/2;node.addChildNode(hoop)
                hoop.runAction(.repeatForever(.rotateBy(x:0,y:0,z:i%2==0 ? .pi:-Double.pi,duration:3+Double(i))))
            }
            let pane=SCNShape(path:UIBezierPath(ovalIn:CGRect(x:-0.22,y:-0.22,width:0.44,height:0.44)),extrusionDepth:0.001);pane.firstMaterial=material(UIColor.systemOrange.withAlphaComponent(0.06));pane.firstMaterial?.writesToDepthBuffer=false;node.addChildNode(SCNNode(geometry:pane))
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
            let path=UIBezierPath();path.addArc(withCenter:.zero,radius:0.18,startAngle:-.pi/2,endAngle:.pi/2,clockwise:true)
            let stroked=path.cgPath.copy(strokingWithWidth:0.006,lineCap:.round,lineJoin:.round,miterLimit:1)
            let shape=SCNShape(path:UIBezierPath(cgPath:stroked),extrusionDepth:0.004);shape.firstMaterial=material(.cyan)
            let bow=SCNNode(geometry:shape);bow.scale=SCNVector3(0.5,1,1);node.addChildNode(bow)
            node.addChildNode(line(SIMD3(0,-0.18,0),SIMD3(0,0.18,0),color:.white,radius:0.001))
        case .fire:
            node.addChildNode(ball(0.025,.systemRed))
            let fire=SCNParticleSystem();fire.birthRate=60;fire.particleLifeSpan=0.45;fire.particleSize=0.018
            fire.particleColor = UIColor.orange;fire.emitterShape=SCNSphere(radius:0.02);fire.particleVelocity=0.16;fire.spreadingAngle=28;fire.acceleration=SCNVector3(0,0.3,0);fire.blendMode = .additive
            fire.particleImage=UIGraphicsImageRenderer(size:CGSize(width:32,height:32)).image{ctx in
                let colors=[UIColor.yellow.cgColor,UIColor.orange.withAlphaComponent(0.8).cgColor,UIColor.red.withAlphaComponent(0).cgColor] as CFArray
                if let g=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.35,1]) {ctx.cgContext.drawRadialGradient(g,startCenter:CGPoint(x:16,y:16),startRadius:0,endCenter:CGPoint(x:16,y:16),endRadius:16,options:[])}
            }
            node.addParticleSystem(fire)
        default:
            node.addChildNode(ball(power == .fire ? 0.045:0.065,power == .fire ? .systemOrange:.cyan))
            let orbit=ring(0.085,power == .fire ? .systemRed:.systemBlue);node.addChildNode(orbit)
            orbit.runAction(.repeatForever(.rotateBy(x:.pi,y:.pi,z:0,duration:2)))
        }
    }
    func castVoice() {
        if jutsuEnabled71 {feedback?("No modo Jutsu, complete os selos encaixados e abra uma palma para conjurar.");return}
        guard let power=selected,let view else {feedback?("Selecione um poder no Mega Kit.");return}
        guard case .normal?=view.session.currentFrame?.camera.trackingState else {feedback?("Aguarde a câmera estabilizar para lançar.");return}
        let point=lastSample?.point ?? CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        guard let (eye,d)=ray(point) else {return}
        cast(point:point,origin:lastSample.flatMap(position) ?? eye+d*0.4,power:power)
    }
    func setJutsu71(_ enabled:Bool) {
        jutsuEnabled71=false;suspend();selected=nil;jutsu71=JutsuState71();chakra71?.removeFromParentNode();chakra71=nil;jutsuOrigin71=nil
        jutsuEnabled71=enabled
        publishJutsuHUD71(.exit)
        visualState73=JutsuState73();visualHUD73=JutsuHUD73();palm73=nil;palmTime73 = -.infinity;farFists73=false
        onJutsuHUD73?(visualHUD73)
    }
    func guideJutsu71(_ power:Power70) {
        jutsu71.reset();jutsu71.expected=power;publishJutsuHUD71(.exit)
        visualState73.reset();visualState73.expected=power;visualHUD73=JutsuHUD73();onJutsuHUD73?(visualHUD73)
    }
    private func publishJutsuHUD71(_ event:JutsuState71.Event) {
        var next=jutsuHUD71;next.update(event)
        guard next != jutsuHUD71 else{return}
        jutsuHUD71=next;onJutsuHUD71?(next)
    }
    func pairedJutsu71(_ hands:[[CGPoint?]],time:Double,blocked:Bool) {
        // Landmarks are only the explicit palm-release/exit channel now. Image
        // classification has its own observations and must not require 2 detected hands.
        guard jutsuEnabled71 else{return}
        palm73=nil;farFists73=false;palmTime73=time
        guard !blocked else{return}
        let raw=hands.map{$0.map{$0.map{HandPoint71(Double($0.x),Double($0.y))}}}
        if let open=raw.compactMap(JutsuPose71.hand).first(where:{$0.shape == .open}) {palm73=CGPoint(x:open.center.x,y:open.center.y)}
        farFists73=JutsuPose71.observe(raw).farFists
    }
    // Retained as a regression reference; the live controller never calls this path.
    private func legacyPairedJutsu71(_ hands:[[CGPoint?]],time:Double,blocked:Bool) {
        guard jutsuEnabled71,let view else{return}
        let stable:Bool
        if case .normal?=view.session.currentFrame?.camera.trackingState {stable=true} else{stable=false}
        let raw=hands.map{$0.map{$0.map{HandPoint71(Double($0.x),Double($0.y))}}}
        let observation=JutsuPose71.observe(raw)
        let engaged=selected != nil || !jutsu71.prefix.isEmpty || jutsu71.prepared != nil || chakra71 != nil
        let event=jutsu71.update(observation,time:time,blocked:blocked || !stable)
        publishJutsuHUD71(event)
        if observation.paired,!blocked,stable {
            let centers=hands.flatMap{joints->[CGPoint] in [0,5,9,13,17].compactMap{joints.indices.contains($0) ? joints[$0]:nil}}
            if !centers.isEmpty {
                let point=CGPoint(x:centers.map(\.x).reduce(0,+)/CGFloat(centers.count),y:centers.map(\.y).reduce(0,+)/CGFloat(centers.count))
                if let (eye,direction)=ray(point) {jutsuOrigin71=eye+direction*0.55}
            }
        } else {jutsuOrigin71=nil}
        if let center=jutsuOrigin71,let camera=view.session.currentFrame?.camera.transform {chakra71?.simdPosition=center;chakra71?.simdOrientation=simd_quatf(camera)}
        switch event {
        case .none:break
        case .progress(let seals):
            let completed=seals.map(\.title).joined(separator:" → ")
            let matching=JutsuRecipe71.all.filter{Array($0.seals.prefix(seals.count))==seals}
            let next=Array(Set(matching.compactMap{$0.seals.count>seals.count ? $0.seals[seals.count].title:nil})).sorted().joined(separator:" / ")
            onJutsu71?(selected,"\(seals.count)/3 · "+completed+". Próximo: "+next,true)
        case .prepared(let power):
            selected=power;gesture.reset();palm?.removeFromParentNode();palm=nil;chakra71?.removeFromParentNode()
            let seal=JutsuScene71.seal(power);chakra71=seal;root.addChildNode(seal)
            if let center=jutsuOrigin71,let camera=view.session.currentFrame?.camera.transform {seal.simdPosition=center;seal.simdOrientation=simd_quatf(camera)}
            onJutsu71?(power,"Selos completos. Mostre as duas palmas por um instante para conjurar.",true)
        case .cast(let power):
            guard let center=jutsuOrigin71 else{suspend();return}
            chakra71?.runAction(.sequence([.scale(to:1.18,duration:0.18),.fadeOut(duration:0.45),.removeFromParentNode()]))
            if ![Power70.shield,.telekinesis].contains(power) {cast(point:CGPoint(x:view.bounds.midX,y:view.bounds.midY),origin:center,power:power)}
            else {UISound69.shared.play(.command)}
            onJutsu71?(power,JutsuRecipe71.recipe(power).title+" conjurado. Faça outra sequência para trocar de jutsu.",true)
        case .reset:
            selected=nil;gesture.reset();palm?.removeFromParentNode();palm=nil;chakra71?.removeFromParentNode();chakra71=nil
            if engaged {onJutsu71?(nil,"Sequência reiniciada. Mantenha os selos com as duas mãos visíveis.",true)}
        case .exit:
            setJutsu71(false);onJutsu71?(nil,"Modo Jutsu desligado. Gestos normais liberados.",false)
        case .mismatch:onJutsu71?(selected,"Esse selo não inicia a sequência escolhida. Consulte o catálogo de jutsus.",true)
        }
    }
    func visualJutsu73(_ result:JutsuDetectorResult73,blocked:Bool) {
        guard jutsuEnabled71,let view else{return}
        if result.failed {
            suspend();visualHUD73=JutsuHUD73(phase:.unavailable)
            onJutsuHUD73?(visualHUD73);return
        }
        let freshPalm=result.time-palmTime73 > -0.15 && result.time-palmTime73<0.30
        let point=freshPalm ? palm73: nil
        let event=visualState73.update(result.detection,palm:point != nil,farFists:freshPalm && farFists73,time:result.time,blocked:blocked)
        visualHUD73.update(event)
        if event == .mismatch,let d=result.detection {visualHUD73.observed=d.seal.title;visualHUD73.observedScore=d.score}
        onJutsuHUD73?(visualHUD73)
        if !blocked,let p=point ?? result.point,let (eye,direction)=ray(p) {jutsuOrigin71=eye+direction*0.55}
        if let origin=jutsuOrigin71,let camera=view.session.currentFrame?.camera.transform {chakra71?.simdPosition=origin;chakra71?.simdOrientation=simd_quatf(camera)}
        switch event {
        case .none:break
        case .progress(let seals):onJutsu71?(selected,"\(seals.count)/3 · "+seals.map(\.title).joined(separator:" → "),true)
        case .prepared(let power):
            selected=power;gesture.reset();palm?.removeFromParentNode();palm=nil;chakra71?.removeFromParentNode()
            let seal=JutsuScene71.seal(power);chakra71=seal;root.addChildNode(seal)
            if let origin=jutsuOrigin71,let camera=view.session.currentFrame?.camera.transform {seal.simdPosition=origin;seal.simdOrientation=simd_quatf(camera)}
            onJutsu71?(power,"Selos completos. Abra uma palma para conjurar.",true)
        case .cast(let power):
            guard let origin=jutsuOrigin71,let point else{suspend();return}
            chakra71?.runAction(.sequence([.scale(to:1.18,duration:0.18),.fadeOut(duration:0.45),.removeFromParentNode()]))
            if ![Power70.shield,.telekinesis].contains(power) {cast(point:point,origin:origin,power:power)} else{UISound69.shared.play(.command)}
            onJutsu71?(power,power.title+" conjurado. Faça outra sequência para trocar.",true)
        case .reset:
            selected=nil;gesture.reset();palm?.removeFromParentNode();palm=nil;chakra71?.removeFromParentNode();chakra71=nil;jutsuOrigin71=nil
        case .exit:setJutsu71(false);onJutsu71?(nil,"Modo Jutsu desligado. Gestos normais liberados.",false)
        case .mismatch:selected=nil;chakra71?.removeFromParentNode();chakra71=nil
        }
    }
    private func cast(point:CGPoint,origin:SIMD3<Float>,power:Power70) {
        guard let view,let (_,direction)=ray(point) else {return}
        let hit=surface(point,horizontal:power == .build)
        if [.ice,.build,.transform,.rift].contains(power),hit==nil {
            feedback?(power == .build ? "Mostre um trecho livre do piso reconhecido.":"Aponte para uma superfície já reconhecida.");return
        }
        if power == .build,let hit,!footprint(hit,radius:0.16) {feedback?("A coluna precisa de 32 centímetros livres nessa superfície.");return}
        let column=hit?.worldTransform.columns.3
        var target=column.map{SIMD3($0.x,$0.y,$0.z)} ?? origin+direction*1.8
        // A virtual object's surface wins over a wall behind it.
        if let h=view.scene.rootNode.hitTestWithSegment(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(target.x,target.y,target.z),options:[SCNHitTestOption.categoryBitMask.rawValue:(1<<14)|16|64,SCNHitTestOption.searchMode.rawValue:SCNHitTestSearchMode.closest.rawValue]).first {
            target=SIMD3(h.worldCoordinates.x,h.worldCoordinates.y,h.worldCoordinates.z)
            h.node.physicsBody?.applyForce(SCNVector3(direction.x*0.5,direction.y*0.5,direction.z*0.5),asImpulse:true)
        }
        UISound69.shared.play(.command)
        hitGame70?(point)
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
            if power == .transform {
                for i in 0..<9 {
                    let tile=SCNBox(width:0.075,height:0.008,length:0.075,chamferRadius:0.003);tile.firstMaterial=material(.darkGray,glow:false);tile.firstMaterial?.metalness.contents=0.9
                    let n=SCNNode(geometry:tile);n.position=SCNVector3(Float(i%3-1)*0.08,0.01,Float(i/3-1)*0.08);patch.addChildNode(n)
                    let trace=SCNNode(geometry:SCNBox(width:0.05,height:0.002,length:0.002,chamferRadius:0));trace.geometry?.firstMaterial=material(.cyan);trace.position.y=0.005;n.addChildNode(trace)
                    n.scale=SCNVector3(0.01,0.01,0.01);n.runAction(.sequence([.wait(duration:Double(i)*0.06),.scale(to:1,duration:0.3)]))
                }
                retain(patch,seconds:15,anchored:true);return
            }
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
            for node in movable70.allObjects {
                let d=node.simdWorldPosition-origin;if simd_length(d)<2 {node.physicsBody?.applyForce(SCNVector3(d.x*0.4,0.2,d.z*0.4),asImpulse:true)}
            }
        case .swarm:
            for i in 0..<8 {projectile(from:origin+SIMD3(Float(i%3)*0.03,Float(i/3)*0.03,0),to:target,radius:0.012,color:.cyan,delay:Double(i)*0.035)}
        default:projectile(from:origin,to:target,radius:power == .energy ? 0.09:power == .fire ? 0.045:0.022,color:power == .fire ? .systemOrange:.cyan,arrow:power == .bow)
        }
    }
    private func projectile(from:SIMD3<Float>,to:SIMD3<Float>,radius:CGFloat,color:UIColor,delay:Double=0,arrow:Bool=false) {
        let delta=to-from,direction=simd_length(delta)>0.001 ? simd_normalize(delta):SIMD3<Float>(0,0,-1)
        let end=to-direction*(arrow ? 0.14:Float(radius))
        let n:SCNNode
        if arrow {
            n=SCNNode();n.addChildNode(line(SIMD3(0,-0.12,0),SIMD3(0,0.12,0),color:color,radius:0.003))
            let tip=SCNCone(topRadius:0,bottomRadius:0.014,height:0.035);tip.firstMaterial=material(color)
            let head=SCNNode(geometry:tip);head.position.y=0.125;n.addChildNode(head);n.simdOrientation=simd_quatf(from:SIMD3(0,1,0),to:direction)
        } else {n=ball(radius,color)}
        n.simdPosition=from
        retain(n,seconds:1.2+delay)
        n.runAction(.sequence([.wait(duration:delay),.move(to:SCNVector3(end.x,end.y,end.z),duration:0.22),.scale(to:arrow ? 1:2.5,duration:0.15),.fadeOut(duration:0.18)]))
    }
    private func telekinesis(_ sample:SpatialHandSample)->Bool {
        guard let view,let (eye,d)=ray(sample.point) else {return true}
        if sample.ratio.isFinite && sample.ratio<0.28 {
            if held==nil {
                if let hit=view.hitTest(sample.point,options:[SCNHitTestOption.categoryBitMask:1<<14]).first {
                    var node:SCNNode?=hit.node
                    while let candidate=node,candidate !== root {
                        if movable70.contains(candidate) {held=candidate;heldDepth=min(2,max(0.3,simd_distance(eye,candidate.simdWorldPosition)));candidate.physicsBody?.type = .kinematic;break}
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
        models70.removeAll{$0.parent==nil}
        if game70?.parent != nil {
            for pin in pins70 where abs(pin.presentation.simdWorldTransform.columns.1.y)<0.65 {knocked70.insert(ObjectIdentifier(pin))}
            let count=knocked70.count
            if count != score70 {score70=count;feedback?("Alvos derrubados: \(count)/\(pins70.count).")}
        } else {pins70=[]}
        let alive=Set(root.childNodes.compactMap{node->UUID? in guard let name=node.name,name.hasPrefix("MegaEffect70:") else {return nil};return UUID(uuidString:String(name.dropFirst(13)))})
        for a in anchors where !alive.contains(a.identifier) {view?.session.remove(anchor:a)}
        anchors.removeAll{!alive.contains($0.identifier)}
    }
    func showGeometry(_ node:SCNNode,at pose:simd_float4x4,seconds:Double=120,movable:Bool=true) {
        if node.name=="Panorama70" {
            if let old=panorama70 {old.removeFromParentNode();effects.removeAll{$0.0===old}}
            panorama70=node
        } else if movable {
            while models70.count>=3 {let old=models70.removeFirst();old.removeFromParentNode();effects.removeAll{$0.0===old}}
            models70.append(node)
        }
        node.simdTransform=pose
        if movable {
            movable70.add(node);node.enumerateChildNodes{n,_ in n.categoryBitMask=1<<14};node.categoryBitMask=1<<14
            let fill=SCNNode();fill.light=SCNLight();fill.light?.type = .ambient;fill.light?.intensity=350;fill.light?.categoryBitMask=1<<14;node.addChildNode(fill)
            let key=SCNNode();key.light=SCNLight();key.light?.type = .omni;key.light?.intensity=700;key.light?.categoryBitMask=1<<14;key.light?.attenuationEndDistance=3;key.position=SCNVector3(0.4,0.8,0.7);node.addChildNode(key)
        }
        retain(node,seconds:seconds,anchored:!movable)
    }
    func game() {
        guard let view,let hit=surface(CGPoint(x:view.bounds.midX,y:view.bounds.height*0.65),horizontal:true),footprint(hit,radius:0.30) else {feedback?("Mostre uma superfície horizontal reconhecida com 60 centímetros livres para os alvos.");return}
        if let old=game70 {old.removeFromParentNode();effects.removeAll{$0.0===old}}
        pins70=[];score70=0;knocked70=[]
        let game=SCNNode();game70=game;game.simdTransform=hit.worldTransform
        let base=SCNNode(geometry:SCNBox(width:0.6,height:0.03,length:0.6,chamferRadius:0.01));base.geometry?.firstMaterial=material(.darkGray,glow:false);base.position.y = -0.02;base.physicsBody=SCNPhysicsBody(type:.static,shape:nil);game.addChildNode(base)
        for i in 0..<6 {
            let mesh=SCNCapsule(capRadius:0.025,height:0.12);mesh.radialSegmentCount=8;mesh.firstMaterial=material(i%2==0 ? .cyan:.systemOrange)
            let pin=SCNNode(geometry:mesh);pin.position=SCNVector3(Float(i%3)*0.14-0.14,0.09,Float(i/3)*0.14-0.08);pin.physicsBody=SCNPhysicsBody(type:.dynamic,shape:nil);pin.physicsBody?.mass=0.12;pin.categoryBitMask=1<<14;movable70.add(pin);game.addChildNode(pin);pins70.append(pin)
        }
        retain(game,seconds:120,anchored:true);feedback?("Alvos prontos. Use repulsor para derrubar ou telecinese para pegar.")
    }
}
