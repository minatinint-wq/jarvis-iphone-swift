import SceneKit
import UIKit

/// Local chakra seal: batched line ribbons plus one small glyph texture.
/// It shares the existing renderer, has no fullscreen flashes, and owns no camera.
@MainActor enum JutsuScene71 {
    static func color(_ power:Power70)->UIColor {switch power {
    case .fire:return .systemOrange
    case .ice:return .systemTeal
    case .rift,.telekinesis:return .systemPurple
    case .shield:return .systemYellow
    case .lightning:return .systemBlue
    case .build,.transform:return .systemGreen
    default:return .cyan
    }}
    static func seal(_ power:Power70)->SCNNode {
        let root=SCNNode();root.name="JutsuSeal71";root.categoryBitMask=1<<15
        let tint=color(power)
        var vertices:[SCNVector3]=[],indices:[Int32]=[]
        func segment(_ a:SIMD2<Float>,_ b:SIMD2<Float>,width:Float) {
            let d=b-a,length=simd_length(d);guard length>0.00001 else{return}
            let n=SIMD2<Float>(-d.y,d.x)*(width/(2*length)),base=Int32(vertices.count)
            for p in [a+n,a-n,b+n,b-n] {vertices.append(SCNVector3(p.x,p.y,0))}
            indices += [base,base+1,base+2,base+2,base+1,base+3]
        }
        for radius in [Float(0.15),Float(0.18)] {
            for i in 0..<64 {let a=Float(i)*2 * .pi/64,b=Float(i+1)*2 * .pi/64;segment(SIMD2(cos(a),sin(a))*radius,SIMD2(cos(b),sin(b))*radius,width:0.0018)}
        }
        for i in 0..<20 {
            let a=Float(i)*2 * .pi/20
            segment(SIMD2(cos(a),sin(a))*0.15,SIMD2(cos(a),sin(a))*0.17,width:0.002)
        }
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let material=SCNMaterial();material.diffuse.contents=tint;material.emission.contents=tint;material.lightingModel = .constant
        material.isDoubleSided=true;material.writesToDepthBuffer=false;material.blendMode = .add;geometry.firstMaterial=material
        let ring=SCNNode(geometry:geometry);ring.categoryBitMask=1<<15
        ring.runAction(.repeatForever(.rotateBy(x:0,y:0,z:2 * .pi,duration:18)));root.addChildNode(ring)
        let glyph:String
        switch power {case .fire:glyph="火";case .lightning:glyph="雷";case .ice:glyph="氷";case .build,.transform:glyph="土";case .repulsor,.shockwave:glyph="風";default:glyph="忍"}
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        let image=UIGraphicsImageRenderer(size:CGSize(width:256,height:256),format:format).image{_ in
            let attributes:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:160,weight:.light),.foregroundColor:tint]
            let size=(glyph as NSString).size(withAttributes:attributes)
            (glyph as NSString).draw(at:CGPoint(x:(256-size.width)/2,y:(256-size.height)/2),withAttributes:attributes)
        }
        let plane=SCNPlane(width:0.17,height:0.17),ink=SCNMaterial();ink.diffuse.contents=image;ink.lightingModel = .constant
        ink.isDoubleSided=true;ink.writesToDepthBuffer=false;plane.firstMaterial=ink
        let center=SCNNode(geometry:plane);center.categoryBitMask=1<<15;root.addChildNode(center)
        return root
    }
}
