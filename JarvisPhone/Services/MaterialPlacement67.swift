import ARKit
import SceneKit

/// An explicit pointing gesture places a material on classified triangles only.
/// No expanding rectangle or screen-space wall is used when geometry is missing.
@MainActor final class MaterialPlacement67 {
    private weak var view:ARSCNView?
    private var pending:(SurfaceMaterialReady67,SurfaceMaterialTarget67)?
    private var dwell=SpatialAimSelection()
    private var generation=UUID(),busy=false
    private var patches:[SurfaceMaterialTarget67:(SCNNode,ARAnchor)]=[:]
    var onResult:((Bool)->Void)?
    var isArmed:Bool { pending != nil }
    func cancelPending() {pending=nil;generation=UUID();busy=false;dwell.reset()}
    func arm(_ ready:SurfaceMaterialReady67,target:SurfaceMaterialTarget67) {
        pending=(ready,target);generation=UUID();busy=false;dwell.reset()
    }
    func frame(_ frame:ARFrame,view:ARSCNView) {
        self.view=view
        let good:Bool
        if case .normal=frame.camera.trackingState {good=true} else {good=false}
        for (_,entry) in patches {
            if let anchor=frame.anchors.first(where:{$0.identifier==entry.1.identifier}) {entry.0.simdTransform=anchor.transform;entry.0.isHidden = !good}
            else {entry.0.isHidden=true}
        }
    }
    func suspend() {pending=nil;generation=UUID();busy=false;dwell.reset();for (_,entry) in patches {entry.0.isHidden=true}}
    func remove(_ target:SurfaceMaterialTarget67) {
        if let entry=patches.removeValue(forKey:target) {entry.0.removeFromParentNode();view?.session.remove(anchor:entry.1)}
        if pending?.1 == target {pending=nil;generation=UUID();busy=false;dwell.reset()}
    }
    @discardableResult func hand(_ sample:SpatialHandSample?)->Bool {
        guard let pending,let view else {return false}
        guard !busy,let sample,sample.pointing,let frame=view.session.currentFrame,case .normal=frame.camera.trackingState else {dwell.reset();return true}
        let alignment:ARRaycastQuery.TargetAlignment=pending.1 == .wall ? .vertical:.horizontal
        guard let query=view.raycastQuery(from:sample.point,allowing:.existingPlaneGeometry,alignment:alignment),
              let hit=view.session.raycast(query).first,
              let plane=hit.anchor as? ARPlaneAnchor,
              (pending.1 == .wall ? plane.classification != .door && plane.classification != .window : plane.classification != .table && plane.classification != .seat) else {dwell.reset();return true}
        let result=dwell.update(target:plane.identifier.uuidString,point:sample.point,pointing:true,time:sample.time)
        guard result != nil else {return true}
        busy=true;let ticket=generation,target=pending.1,ready=pending.0
        let meshes=frame.anchors.compactMap{$0 as? ARMeshAnchor}
        if meshes.isEmpty {
            guard (target == .wall ? plane.classification == .wall:plane.classification == .floor),
                  let geometry=ColorPlanePatch.geometry(plane:plane,hit:hit.worldTransform.columns.3,neighbours:frame.anchors.compactMap{$0 as? ARPlaneAnchor}) else {busy=false;dwell.reset();onResult?(false);return true}
            var pose=plane.transform
            let local=simd_inverse(pose)*frame.camera.transform.columns.3
            pose.columns.3 += pose.columns.1*(local.y>=0 ? 0.008:-0.008)
            remove(target)
            let node=SCNNode(geometry:geometry);node.simdTransform=pose;node.categoryBitMask=1
            guard ready.apply(to:node) else {onResult?(false);return true}
            let anchor=ARAnchor(name:"JarvisMaterial67-"+target.rawValue,transform:pose)
            patches[target]=(node,anchor);view.scene.rootNode.addChildNode(node);view.session.add(anchor:anchor)
            self.pending=nil;onResult?(true);return true
        }
        let camera=frame.camera.transform.columns.3
        DispatchQueue.global(qos:.userInitiated).async {
            let patch=Self.patch(meshes:meshes,hit:hit,target:target,camera:camera)
            Task { @MainActor [weak self] in
                guard let self,self.generation==ticket else {return};self.busy=false
                guard let (geometry,pose)=patch else {self.dwell.reset();self.onResult?(false);return}
                self.remove(target)
                let node=SCNNode(geometry:geometry);node.simdTransform=pose;node.categoryBitMask=1
                guard ready.apply(to:node) else {self.onResult?(false);return}
                let anchor=ARAnchor(name:"JarvisMaterial67-"+target.rawValue,transform:pose)
                self.patches[target]=(node,anchor);view.scene.rootNode.addChildNode(node);view.session.add(anchor:anchor)
                self.pending=nil;self.onResult?(true)
            }
        }
        return true
    }
    nonisolated private static func patch(meshes:[ARMeshAnchor],hit:ARRaycastResult,target:SurfaceMaterialTarget67,camera:SIMD4<Float>)->(SCNGeometry,simd_float4x4)? {
        guard let plane=hit.anchor as? ARPlaneAnchor else {return nil}
        let p=hit.worldTransform.columns.3,origin=SIMD3<Float>(p.x,p.y,p.z)
        var normal=simd_normalize(SIMD3(plane.transform.columns.1.x,plane.transform.columns.1.y,plane.transform.columns.1.z))
        if target == .wall,simd_dot(SIMD3(camera.x,camera.y,camera.z)-origin,normal)<0 {normal = -normal}
        if target == .floor,normal.y<0 {normal = -normal}
        let right=target == .wall ? simd_normalize(simd_cross(SIMD3<Float>(0,1,0),normal)):simd_normalize(SIMD3(plane.transform.columns.0.x,plane.transform.columns.0.y,plane.transform.columns.0.z))
        guard right.x.isFinite else {return nil}
        let up=simd_normalize(simd_cross(normal,right)),offset=origin+normal*0.008
        let pose=simd_float4x4(SIMD4(right,0),SIMD4(up,0),SIMD4(normal,0),SIMD4(offset,1)),inverse=simd_inverse(pose)
        var vertices:[SCNVector3]=[],uv:[CGPoint]=[],indices:[UInt32]=[]
        var hitFound=false
        let expected=target == .wall ? ARMeshClassification.wall.rawValue:ARMeshClassification.floor.rawValue
        for mesh in meshes.prefix(64) {
            let g=mesh.geometry
            guard let classes=g.classification,g.faces.indexCountPerPrimitive==3,g.faces.bytesPerIndex==4 else {continue}
            for face in 0..<min(g.faces.count,60_000) {
                guard Int(classes.buffer.contents().advanced(by:classes.offset+face*classes.stride).load(as:UInt8.self))==expected else {continue}
                var points:[SIMD3<Float>]=[]
                for corner in 0..<3 {
                    let index=Int(g.faces.buffer.contents().advanced(by:(face*3+corner)*4).load(as:UInt32.self))
                    guard index<g.vertices.count else {continue}
                    let ptr=g.vertices.buffer.contents().advanced(by:g.vertices.offset+index*g.vertices.stride)
                    let world=mesh.transform*SIMD4(ptr.load(as:Float.self),ptr.advanced(by:4).load(as:Float.self),ptr.advanced(by:8).load(as:Float.self),1)
                    points.append(SIMD3(world.x,world.y,world.z))
                }
                guard points.count==3,points.allSatisfy({abs(simd_dot($0-origin,normal))<0.06 && simd_distance($0,origin)<3.5}) else {continue}
                let cross=simd_cross(points[1]-points[0],points[2]-points[0])
                guard simd_length(cross)>0.00001,abs(simd_dot(simd_normalize(cross),normal))>0.96 else {continue}
                let locals=points.map{inverse*SIMD4($0,1)}
                let a=SIMD2(locals[0].x,locals[0].y),b=SIMD2(locals[1].x,locals[1].y),c=SIMD2(locals[2].x,locals[2].y)
                func side(_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Float {a.x*b.y-a.y*b.x}
                let signs=[side(a,b),side(b,c),side(c,a)]
                if signs.allSatisfy({$0 >= -0.0001}) || signs.allSatisfy({$0 <= 0.0001}) {hitFound=true}
                for local in locals {indices.append(UInt32(vertices.count));vertices.append(SCNVector3(local.x,local.y,0));uv.append(CGPoint(x:CGFloat(local.x),y:CGFloat(local.y)))}
                if vertices.count>=75_000 {break}
            }
            if vertices.count>=75_000 {break}
        }
        guard hitFound,vertices.count>=3 else {return nil}
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:vertices.map{_ in SCNVector3(0,0,1)}),SCNGeometrySource(textureCoordinates:uv)],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        return (geometry,pose)
    }
}
