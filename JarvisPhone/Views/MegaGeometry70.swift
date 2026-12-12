import SceneKit
import UIKit
import ImageIO

@MainActor enum MegaGeometry70 {
    static func material(_ color:UIColor)->SCNMaterial {
        let m=SCNMaterial();m.diffuse.contents=color;m.roughness.contents=0.4;m.metalness.contents=0.25;return m
    }
    static func model(_ file:URL) async throws->SCNNode {
        let node=try await Task.detached(priority:.utility) {
            let scene=try SCNScene(url:file,options:[SCNSceneSource.LoadingOption.checkConsistency:true])
            var triangles=0,nodes=0
            scene.rootNode.enumerateChildNodes{n,_ in nodes+=1;triangles += n.geometry?.elements.reduce(0,{$0+$1.primitiveCount}) ?? 0}
            guard triangles>0,triangles<=220_000,nodes<1000 else{throw MegaError70.message("Este modelo excede o orçamento de geometria do iPhone.")}
            return scene.rootNode.clone()
        }.value
        let (min,max)=node.boundingBox,size=Swift.max(max.x-min.x,Swift.max(max.y-min.y,max.z-min.z))
        guard size.isFinite,size>0.0001 else{throw MegaError70.message("O modelo não tem dimensões válidas.")}
        let container=SCNNode();node.simdScale=SIMD3(repeating:0.4/size)
        node.position=SCNVector3(-(min.x+max.x)*0.2/size,-min.y*0.4/size,-(min.z+max.z)*0.2/size)
        container.addChildNode(node);return container
    }
    static func panorama(_ file:URL)->SCNNode {
        let sphere=SCNSphere(radius:12);sphere.segmentCount=48
        let m=SCNMaterial();m.diffuse.contents=file;m.lightingModel = .constant;m.cullMode = .front
        m.writesToDepthBuffer=false;sphere.firstMaterial=m
        let n=SCNNode(geometry:sphere);n.name="Panorama70";n.renderingOrder = -10;return n
    }
    static func photograph(_ file:URL) throws->SCNNode {
        guard let source=CGImageSourceCreateWithURL(file as CFURL,nil),let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1024,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{throw MegaError70.message("A imagem não pôde ser aberta.")}
        let factor=min(0.55/CGFloat(cg.width),0.6/CGFloat(cg.height)),width=CGFloat(cg.width)*factor,height=CGFloat(cg.height)*factor
        let shape=SCNPlane(width:width,height:height),m=SCNMaterial();m.diffuse.contents=UIImage(cgImage:cg);m.lightingModel = .constant;m.isDoubleSided=true;shape.firstMaterial=m
        let holder=SCNNode(),n=SCNNode(geometry:shape);holder.name="MegaPhoto70";n.position.y=Float(height)/2;holder.addChildNode(n);return holder
    }
    static func molecule(_ record:[String:Any]) throws->SCNNode {
        guard let atoms=record["atoms"] as? [String:Any],let ids=atoms["aid"] as? [Int],let elements=atoms["element"] as? [Int],let coords=(record["coords"] as? [[String:Any]])?.first,let c=(coords["conformers"] as? [[String:Any]])?.first,let xs=c["x"] as? [Double],let ys=c["y"] as? [Double],let zs=c["z"] as? [Double],!ids.isEmpty,ids.count<=120,ids.count==elements.count,ids.count==xs.count,ids.count==ys.count,ids.count==zs.count else {throw MegaError70.message("Estrutura sem coordenadas 3D compatíveis ou molécula grande demais.")}
        let raw=zip(zip(xs,ys),zs).map{SIMD3<Float>(Float($0.0.0),Float($0.0.1),Float($0.1))}
        guard raw.allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite}) else{throw MegaError70.message("Coordenadas inválidas.")}
        var lo=raw[0],hi=raw[0];for p in raw {lo=simd_min(lo,p);hi=simd_max(hi,p)}
        let span=max(1,max(hi.x-lo.x,max(hi.y-lo.y,hi.z-lo.z))),scale:Float=0.4/span,center=(lo+hi)/2
        let points=raw.map{($0-center)*scale+SIMD3(0,0.22,0)},root=SCNNode()
        let palette:[Int:UIColor]=[1:.white,6:.darkGray,7:.systemBlue,8:.systemRed,15:.systemOrange,16:.systemYellow,17:.systemGreen]
        for i in ids.indices {
            let g=SCNSphere(radius:elements[i]==1 ? 0.009:0.016);g.segmentCount=12;g.firstMaterial=material(palette[elements[i]] ?? .systemPurple)
            let atom=SCNNode(geometry:g);atom.simdPosition=points[i];root.addChildNode(atom)
        }
        if let bonds=record["bonds"] as? [String:Any],let a=bonds["aid1"] as? [Int],let b=bonds["aid2"] as? [Int],a.count==b.count,a.count<=240 {
            let indexes=Dictionary(uniqueKeysWithValues:ids.enumerated().map{($0.element,$0.offset)})
            for i in a.indices {if let ai=indexes[a[i]],let bi=indexes[b[i]] {root.addChildNode(segment(points[ai],points[bi],radius:0.003,color:.lightGray))}}
        }
        return root
    }
    static func segment(_ a:SIMD3<Float>,_ b:SIMD3<Float>,radius:CGFloat,color:UIColor)->SCNNode {
        let delta=b-a,length=simd_length(delta),shape=SCNCylinder(radius:radius,height:CGFloat(max(0.001,length)));shape.radialSegmentCount=8;shape.firstMaterial=material(color)
        let n=SCNNode(geometry:shape);n.simdPosition=(a+b)/2
        if length>0.001 {n.simdOrientation=simd_quatf(from:SIMD3(0,1,0),to:delta/length)};return n
    }
    static func terrain(_ heights:[Double],latitude:Double)->SCNNode {
        var vertices:[SCNVector3]=[],indexes:[Int32]=[]
        let reference=heights.reduce(0,+)/Double(heights.count),north:Float=111.32,east=north*Float(cos(latitude * .pi/180)),scale:Float=0.7/(north*8)
        for y in 0..<9 {for x in 0..<9 {vertices.append(SCNVector3(Float(x-4)*east*scale,Float(heights[y*9+x]-reference)*scale,Float(y-4)*north*scale))}}
        for y in 0..<8 {for x in 0..<8 {let a=Int32(y*9+x);indexes += [a,a+9,a+1,a+1,a+9,a+10]}}
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[SCNGeometryElement(indices:indexes,primitiveType:.triangles)])
        let m=material(.systemTeal);m.isDoubleSided=true;g.firstMaterial=m
        let root=SCNNode(geometry:g);return root
    }
    /// A visible armoured mannequin, built from segments rather than a debug
    /// skeleton. Pose data is relative camera imagery, not body identity.
    static func body(_ points:[CGPoint?])->SCNNode {
        let root=SCNNode()
        let links=[(0,1),(1,2),(2,3),(3,4),(1,5),(5,6),(6,7),(1,8),(8,9),(9,10),(10,11),(8,12),(12,13),(13,14)]
        func p(_ index:Int)->SIMD3<Float>? {guard points.indices.contains(index),let p=points[index] else{return nil};return SIMD3(Float(p.x-0.5)*0.7,Float(p.y)*0.9,0)}
        for (a,b) in links {if let u=p(a),let v=p(b) {root.addChildNode(segment(u,v,radius:a==1 && b==8 ? 0.07:0.028,color:a%2==0 ? .systemTeal:.darkGray))}}
        if let point=p(0) {let head=SCNNode(geometry:SCNBox(width:0.09,height:0.11,length:0.07,chamferRadius:0.02));head.geometry?.firstMaterial=material(.systemTeal);head.simdPosition=point;root.addChildNode(head)}
        return root
    }
}
