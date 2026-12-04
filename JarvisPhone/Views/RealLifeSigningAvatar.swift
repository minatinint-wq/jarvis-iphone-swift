import SwiftUI
import SceneKit
import simd

/// Articulated hand reconstructed from real landmark samples. Spells only the
/// supported static letters; it does not claim to translate Portuguese grammar.
@MainActor struct RealLifeSigningAvatar: View {
    let text:String
    @State private var current:RealLifeLibrasModel.Pose?
    @State private var letter=""
    @State private var message="Soletração com 15 letras estáticas."
    private var plan:RealLifeSigningPlan { RealLifeSigningPlan(text:text) }

    var body:some View {
        VStack(spacing:5) {
            HStack {
                Label("Mão 3D · datilologia",systemImage:"hand.raised")
                Spacer();Text(letter).font(.title3.monospaced().bold())
            }.font(.caption.weight(.semibold))
            RealLifeHandPoseSurface(pose:current)
                .frame(minWidth:140,minHeight:150,maxHeight:210)
                .accessibilityLabel(current == nil ? message : "Soletrando a letra "+letter)
            Text(message).font(.caption2).foregroundStyle(.secondary)
            if !plan.unsupported.isEmpty {
                Text("Ainda sem movimento validado: "+plan.unsupported.joined(separator:", "))
                    .font(.caption2).foregroundStyle(.orange).lineLimit(3)
            }
            Text("UNIVALI · MIT. Soletra letras; não traduz frases em Libras.")
                .font(.system(size:9)).foregroundStyle(.secondary)
        }
        .task(id:text) {
            current=nil;letter=""
            guard RealLifeLibrasModel.bundled != nil else {
                message=RealLifeLibrasModel.ModelError.missing.localizedDescription;return
            }
            let sequence=plan.tokens
            guard !sequence.isEmpty else { message="Fale ou escreva para testar a soletração.";return }
            for token in sequence {
                guard !Task.isCancelled else { return }
                letter=token.text;current=token.pose
                message=token.text==" " ? "Intervalo entre palavras." : token.pose != nil ? "Letra "+token.text+" · pose de amostra real." : "Letra "+token.text+" ainda não suportada."
                do { try await Task.sleep(for:.milliseconds(token.text==" " ? 350 : 850)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            message="Soletração concluída. As letras sem suporte não foram inventadas."
        }
    }
}

@MainActor private struct RealLifeHandPoseSurface:UIViewRepresentable {
    let pose:RealLifeLibrasModel.Pose?
    func makeCoordinator()->Coordinator { Coordinator() }
    func makeUIView(context:Context)->SCNView {
        let view=SCNView(frame:.zero)
        view.scene=context.coordinator.scene;view.pointOfView=context.coordinator.camera
        view.backgroundColor = .clear;view.isOpaque=false
        view.autoenablesDefaultLighting=false;view.allowsCameraControl=false
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond=30;view.isPlaying=true
        return view
    }
    func updateUIView(_ view:SCNView,context:Context) { context.coordinator.set(pose) }
    static func dismantleUIView(_ view:SCNView,coordinator:Coordinator) { view.isPlaying=false;view.scene=nil }

    @MainActor final class Coordinator {
        let scene=SCNScene(),camera=SCNNode()
        private let root=SCNNode(),palm=SCNNode()
        private let material=SCNMaterial()
        private var joints:[SCNNode]=[]
        private var bones:[SCNNode]=[]
        private var currentSample:String?
        private let edges:[(Int,Int)]=[(0,1),(1,2),(2,3),(3,4),(0,5),(5,6),(6,7),(7,8),(0,9),(9,10),(10,11),(11,12),(0,13),(13,14),(14,15),(15,16),(0,17),(17,18),(18,19),(19,20)]
        init() {
            scene.background.contents=UIColor.clear
            camera.camera=SCNCamera();camera.camera?.usesOrthographicProjection=true;camera.camera?.orthographicScale=1.75
            camera.position=SCNVector3(0,0,5);scene.rootNode.addChildNode(camera)
            let key=SCNNode();key.light=SCNLight();key.light?.type = .omni;key.light?.intensity=850;key.position=SCNVector3(-2,3,4);scene.rootNode.addChildNode(key)
            let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=350;scene.rootNode.addChildNode(ambient)
            material.lightingModel = .physicallyBased
            material.diffuse.contents=UIColor(red:0.70,green:0.81,blue:0.86,alpha:1)
            material.roughness.contents=0.62;material.metalness.contents=0.08
            root.position=SCNVector3(0,-0.9,0);root.isHidden=true;scene.rootNode.addChildNode(root)
            for index in 0..<21 {
                let sphere=SCNSphere(radius:index==0 ? 0.07 : 0.047);sphere.segmentCount=10;sphere.materials=[material]
                let node=SCNNode(geometry:sphere);root.addChildNode(node);joints.append(node)
            }
            for (a,b) in edges {
                let capsule=SCNCapsule(capRadius:a==0 ? 0.07 : b%4==0 ? 0.038 : 0.046,height:0.1)
                capsule.capSegmentCount=3;capsule.radialSegmentCount=10;capsule.materials=[material]
                let node=SCNNode(geometry:capsule);root.addChildNode(node);bones.append(node)
            }
            root.addChildNode(palm)
        }
        func set(_ pose:RealLifeLibrasModel.Pose?) {
            guard let pose,pose.points.count==21 else { root.isHidden=true;currentSample=nil;return }
            guard currentSample != pose.sample else { return }
            currentSample=pose.sample
            let positions=pose.points.map{SIMD3<Float>(Float($0[0]),Float($0[1]),Float($0[2]))}
            SCNTransaction.begin();SCNTransaction.animationDuration=0.18
            root.isHidden=false
            for (index,node) in joints.enumerated() { node.simdPosition=positions[index] }
            for (index,edge) in edges.enumerated() {
                let a=positions[edge.0],b=positions[edge.1],delta=b-a,length=simd_length(delta)
                guard length>0.00001 else { bones[index].isHidden=true;continue }
                bones[index].isHidden=false;bones[index].simdPosition=(a+b)*0.5
                (bones[index].geometry as? SCNCapsule)?.height=CGFloat(max(0.04,length))
                bones[index].simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:delta/length)
            }
            let path=UIBezierPath(),outline=[0,5,9,13,17]
            for (number,index) in outline.enumerated() {
                let p=CGPoint(x:CGFloat(positions[index].x),y:CGFloat(positions[index].y))
                if number==0 { path.move(to:p) } else { path.addLine(to:p) }
            }
            path.close()
            let shape=SCNShape(path:path,extrusionDepth:0.09);shape.chamferRadius=0.035;shape.materials=[material]
            palm.geometry=shape;palm.position.z=outline.map{positions[$0].z}.reduce(0,+)/Float(outline.count)-0.045
            SCNTransaction.commit()
        }
    }
}
