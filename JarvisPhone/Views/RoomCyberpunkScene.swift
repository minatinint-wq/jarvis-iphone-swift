import ARKit
import SceneKit
import SwiftUI
import CryptoKit
import QuartzCore
import Metal

/// The personal room and its pose are injected into the local IPA, never into the public source tree.
@MainActor final class RoomCyberpunkScene {
    struct Manifest:Decodable {
        struct File:Decodable { let file:String;let bytes:Int;let sha256:String }
        let version:Int,sourceSHA256:String,dimensions:[Float],room:String,city:String,sky:String
        let captureTransform:[Float],windowTransform:[Float],windowSize:[Float],doorTransform:[Float],doorSize:[Float],consoleTransform:[Float],files:[File]
    }
    let node:SCNNode
    let manifest:Manifest
    private let window:SpatialPortalRenderer
    private let windowPose:simd_float4x4
    static var available:Bool { Bundle.main.url(forResource:"CyberRoomManifest",withExtension:"json") != nil }
    static func safeFile(_ name:String)->Bool { name.hasPrefix("CyberRoom_") && !name.contains("/") && !name.contains("\\") && !name.contains("..") }
    static func matrix(_ values:[Double]?)->simd_float4x4? { guard let values,values.count==16,values.allSatisfy(\.isFinite) else { return nil };return SpatialArchive.matrix(values.map(Float.init)) }
    init(device:MTLDevice?,sourceSHA256:String) throws {
        guard let file=Bundle.main.url(forResource:"CyberRoomManifest",withExtension:"json") else { throw CocoaError(.fileNoSuchFile) }
        manifest=try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:file))
        guard manifest.version==1,manifest.sourceSHA256==sourceSHA256,manifest.dimensions.count==3,manifest.dimensions.allSatisfy({$0>1 && $0<10}),manifest.files.count<1500,
              let capture=SpatialArchive.matrix(manifest.captureTransform),let aperture=SpatialArchive.matrix(manifest.windowTransform),manifest.windowSize.count==2,manifest.doorSize.count==2 else { throw CocoaError(.fileReadCorruptFile) }
        for item in manifest.files {
            guard Self.safeFile(item.file),item.bytes>0,item.bytes<32_000_000,let url=Bundle.main.url(forResource:item.file,withExtension:nil) else { throw CocoaError(.fileReadCorruptFile) }
            let bytes=try Data(contentsOf:url)
            guard bytes.count==item.bytes,SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined()==item.sha256 else { throw CocoaError(.fileReadCorruptFile) }
        }
        func document(_ name:String)throws->[String:Any] {
            guard Self.safeFile(name),let url=Bundle.main.url(forResource:name,withExtension:nil),let object=try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) };return object
        }
        node=try Self.build(document(manifest.room));node.name="RoomCyberpunk";node.simdTransform=capture
        guard let window=SpatialPortalRenderer(device:device,size:CGSize(width:768,height:576)) else { throw CocoaError(.fileReadUnknown) }
        // The distant city only needs a calm refresh; keep GPU time for the camera and hand passes.
        window.minimumInterval=1.0/15;self.window=window;windowPose=capture*aperture
        let city=try Self.build(document(manifest.city)),bounds=city.boundingBox,height=max(0.01,bounds.max.y-bounds.min.y)
        let center=SIMD3<Float>((bounds.min.x+bounds.max.x)/2,(bounds.min.y+bounds.max.y)/2,(bounds.min.z+bounds.max.z)/2)
        let container=SCNNode();container.addChildNode(city);city.simdPosition -= center;container.simdScale=SIMD3(repeating:12/height);container.eulerAngles.y=0.5;container.position=SCNVector3(0,1.3,-13)
        let cityRoot=SCNNode();cityRoot.addChildNode(container);window.mapRoom(cityRoot,transform:matrix_identity_float4x4)
        if let image=SpatialAssets.image(manifest.sky) {
            let sky=SCNNode(geometry:SCNSphere(radius:26));let material=SCNMaterial();material.lightingModel = .constant;material.diffuse.contents=image;material.isDoubleSided=true;material.cullMode = .front;sky.geometry?.materials=[material];sky.eulerAngles.y=3.1;window.scene.rootNode.addChildNode(sky)
            window.scene.lightingEnvironment.contents=image;window.scene.lightingEnvironment.intensity=0.6
        }
        let plane=SCNNode(geometry:SCNPlane(width:CGFloat(manifest.windowSize[0]),height:CGFloat(manifest.windowSize[1])));plane.name="CyberRoom-live-window";plane.simdTransform=aperture;plane.geometry?.materials=[window.material];node.addChildNode(plane)
        let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=140;node.addChildNode(ambient)
    }
    func frame(_ frame:ARFrame,roomPose:simd_float4x4) {
        let local=simd_inverse(roomPose*windowPose)*frame.camera.transform.columns.3
        guard local.z>0.04,local.z<9 else { return }
        window.frame(eye:SIMD3(local.x,local.y,local.z),width:manifest.windowSize[0],height:manifest.windowSize[1],time:frame.timestamp)
    }
    var captureConsole:simd_float4x4? { guard let a=SpatialArchive.matrix(manifest.captureTransform),let b=SpatialArchive.matrix(manifest.consoleTransform) else { return nil };return a*b }
    var captureDoor:RoomDoorwayOpening? { guard let a=SpatialArchive.matrix(manifest.captureTransform),let b=SpatialArchive.matrix(manifest.doorTransform) else { return nil };return RoomDoorwayOpening(pose:a*b,width:manifest.doorSize[0],height:manifest.doorSize[1]) }
    /// Shared graph loader also accepts tiny in-memory fixtures in XCTest; the private room isn't uploaded for tests.
    static func build(_ doc:[String:Any],partLoader:(([String:Any])throws->SCNNode)?=nil)throws->SCNNode {
        guard let nodes=doc["nodes"] as? [[String:Any]],let parts=doc["parts"] as? [[String:Any]],let roots=doc["roots"] as? [Int],!nodes.isEmpty,nodes.count<5000,parts.count<1500 else { throw CocoaError(.fileReadCorruptFile) }
        let load=partLoader ?? { spec in
            guard let mesh=spec["mesh"] as? String,safeFile(mesh) else { throw CocoaError(.fileReadCorruptFile) }
            let node=try SpatialAssets.partNode(spec,mesh:mesh)
            if let mat=node.geometry?.firstMaterial {
                for (property,key) in [(mat.diffuse,"Color"),(mat.normal,"NormalGL"),(mat.roughness,"Roughness"),(mat.metalness,"Metalness"),(mat.emission,"Emission")] {
                    if let transform=spec[key+"Transform"] as? [Double],transform.count==4 {
                        var m=SCNMatrix4MakeScale(Float(transform[0]),Float(transform[1]),1);m.m41=Float(transform[2]);m.m42=Float(transform[3]);property.contentsTransform=m;property.wrapS = .repeat;property.wrapT = .repeat
                    }
                }
            }
            return node
        }
        var installed:[Int:SCNNode]=[:],templates:[Int:SCNNode]=[:]
        func make(_ index:Int,_ ancestors:Set<Int>)throws->SCNNode {
            guard nodes.indices.contains(index),!ancestors.contains(index),installed[index]==nil else { throw CocoaError(.fileReadCorruptFile) }
            let spec=nodes[index],node=SCNNode();node.name=spec["name"] as? String;installed[index]=node
            if let values=spec["matrix"] as? [Double] { guard let m=matrix(values) else { throw CocoaError(.fileReadCorruptFile) };node.simdTransform=m }
            else {
                if let p=spec["translation"] as? [Double],p.count==3 { node.position=SCNVector3(Float(p[0]),Float(p[1]),Float(p[2])) }
                if let p=spec["scale"] as? [Double],p.count==3 { node.scale=SCNVector3(Float(p[0]),Float(p[1]),Float(p[2])) }
                if let p=spec["rotation"] as? [Double],p.count==4 { node.orientation=SCNVector4(Float(p[0]),Float(p[1]),Float(p[2]),Float(p[3])) }
            }
            for part in spec["parts"] as? [Int] ?? [] {
                guard parts.indices.contains(part) else { throw CocoaError(.fileReadCorruptFile) }
                if templates[part]==nil { templates[part]=try load(parts[part]) };node.addChildNode(templates[part]!.clone())
            }
            if let light=spec["light"] as? [String:Any] {
                node.light=SCNLight();node.light?.type=(light["type"] as? String)=="directional" ? .directional : .omni
                node.light?.intensity=CGFloat(min(450,(light["intensity"] as? Double ?? 1)*110));node.light?.attenuationEndDistance=CGFloat(light["range"] as? Double ?? 5)
                if let c=light["color"] as? [Double],c.count==3 { node.light?.color=UIColor(red:c[0],green:c[1],blue:c[2],alpha:1) }
            }
            var chain=ancestors;chain.insert(index)
            for child in spec["children"] as? [Int] ?? [] { node.addChildNode(try make(child,chain)) };return node
        }
        let root=SCNNode();for i in roots { root.addChildNode(try make(i,[])) }
        for (i,track) in (doc["animations"] as? [[String:Any]] ?? []).enumerated() {
            guard let index=track["node"] as? Int,let node=installed[index],let path=track["path"] as? String,let times=track["times"] as? [Double],let values=track["values"] as? [[Double]],times.count==values.count,let duration=times.last,duration>0,times.allSatisfy(\.isFinite),zip(times,times.dropFirst()).allSatisfy({$0.0<=$0.1}) else { continue }
            let key=path=="translation" ? "position" : path=="rotation" ? "orientation" : path=="scale" ? "scale" : ""
            guard !key.isEmpty,values.allSatisfy({$0.count==(path=="rotation" ? 4 : 3) && $0.allSatisfy(\.isFinite)}) else { continue }
            let animation=CAKeyframeAnimation(keyPath:key);animation.duration=duration;animation.repeatCount = .infinity;animation.keyTimes=times.map{NSNumber(value:$0/duration)}
            animation.values=values.map { v -> NSValue in path=="rotation" ? NSValue(scnVector4:SCNVector4(Float(v[0]),Float(v[1]),Float(v[2]),Float(v[3]))) : NSValue(scnVector3:SCNVector3(Float(v[0]),Float(v[1]),Float(v[2]))) }
            animation.calculationMode=(track["interpolation"] as? String)=="STEP" ? .discrete : .linear;node.addAnimation(animation,forKey:"ready-city-\(i)")
        }
        return root
    }
}
