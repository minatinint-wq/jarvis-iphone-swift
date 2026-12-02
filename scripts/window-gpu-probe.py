"""Exercise the actual portal renderer on macOS Metal, without an AR camera."""
from pathlib import Path
source=Path('JarvisPhone/Views/SpatialWallPortal.swift').read_text(encoding='utf-8')
source=source[source.index('@MainActor final class SpatialPortalRenderer'):source.index('@MainActor final class SpatialWallPortal')]
# The probe maps its own four-color room, replacing the default forest. Omit
# only that iOS asset-population adapter; keep the production render pass intact.
start=source.index('    static func populate(')
end=source.index('    private var mappedRoom:',start)
source=source[:start]+'    static func populate(_ scene:SCNScene) {}\n'+source[end:]
source=source.replace('private let renderer:SCNRenderer','let renderer:SCNRenderer')
header='''import Foundation
import AppKit
import Metal
import SceneKit
typealias UIColor=NSColor
typealias UIImage=NSImage
@MainActor enum SpatialAssets { static func load(_ id:String)throws->SCNNode { throw CocoaError(.fileNoSuchFile) } }
'''
body=r'''
@main struct WindowProbe {
 @MainActor static func main() async throws {
  let out=URL(fileURLWithPath:"/tmp/window-evidence");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  guard let device=MTLCreateSystemDefaultDevice(),let portal=SpatialPortalRenderer(device:device,size:CGSize(width:256,height:256)),let queue=device.makeCommandQueue() else { fatalError("Metal missing") }
  let world=SCNNode()
  for (x,y,color) in [(-0.3,0.3,NSColor.red),(0.3,0.3,NSColor.green),(-0.3,-0.3,NSColor.blue),(0.3,-0.3,NSColor.yellow)] {
   let n=SCNNode(geometry:SCNPlane(width:0.6,height:0.6));n.position=SCNVector3(x,y,-0.02)
   let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=color;n.geometry?.materials=[m];world.addChildNode(n)
  }
  portal.mapRoom(world,transform:matrix_identity_float4x4);portal.scene.background.contents=NSColor.black
  let scene=SCNScene(),plane=SCNNode(geometry:SCNPlane(width:1,height:1));plane.geometry?.materials=[portal.material];scene.rootNode.addChildNode(plane)
  let camera=SCNNode();camera.camera=SCNCamera();camera.camera?.usesOrthographicProjection=true;camera.camera?.orthographicScale=0.6;camera.position=SCNVector3(0,0,2);scene.rootNode.addChildNode(camera)
  let renderer=SCNRenderer(device:device,options:nil);renderer.scene=scene;renderer.pointOfView=camera
  portal.renderer.prepare(portal.scene,shouldAbortBlock:nil)
  SCNTransaction.flush()
  for i in 0..<6 { portal.frame(eye:SIMD3(0,0,1),width:1,height:1,time:Double(i+1));SCNTransaction.flush();try await Task.sleep(nanoseconds:150_000_000) }
  guard let texture=portal.material.diffuse.contents as? MTLTexture else { fatalError("No completed texture") }
  let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:256,height:256,mipmapped:false);spec.storageMode = .shared
  let read=device.makeTexture(descriptor:spec)!,cmd=queue.makeCommandBuffer()!,blit=cmd.makeBlitCommandEncoder()!;blit.copy(from:texture,to:read);blit.endEncoding();cmd.commit();cmd.waitUntilCompleted()
  func pixel(_ t:MTLTexture,_ x:Int,_ y:Int)->[UInt8] { var b=[UInt8](repeating:0,count:4);b.withUnsafeMutableBytes{t.getBytes($0.baseAddress!,bytesPerRow:4,from:MTLRegionMake2D(x,y,1,1),mipmapLevel:0)};return b }
  print("RAW_WINDOW",pixel(read,64,64),pixel(read,192,64),pixel(read,64,192),pixel(read,192,192))
  renderer.prepare(scene,shouldAbortBlock:nil);SCNTransaction.flush()
  var image:NSImage?
  for i in 0..<5 { image=renderer.snapshot(atTime:Double(i),with:CGSize(width:256,height:256),antialiasingMode:.multisampling4X) }
  let cg=image!.cgImage(forProposedRect:nil,context:nil,hints:nil)!,bitmap=NSBitmapImageRep(cgImage:cg)
  try bitmap.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("window.png"))
  let direct=portal.renderer.snapshot(atTime:10,with:CGSize(width:256,height:256),antialiasingMode:.multisampling4X)
  try NSBitmapImageRep(cgImage:direct.cgImage(forProposedRect:nil,context:nil,hints:nil)!).representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("direct.png"))
  let ref=SCNRenderer(device:device,options:nil),refcam=SCNNode();refcam.camera=SCNCamera();refcam.camera?.zNear=0.04;refcam.position=SCNVector3(0,0,1);portal.scene.rootNode.addChildNode(refcam);ref.scene=portal.scene;ref.pointOfView=refcam;ref.prepare(portal.scene,shouldAbortBlock:nil)
  let reference=ref.snapshot(atTime:11,with:CGSize(width:256,height:256),antialiasingMode:.multisampling4X)
  try NSBitmapImageRep(cgImage:reference.cgImage(forProposedRect:nil,context:nil,hints:nil)!).representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("reference.png"))
  let coords=[(64,64),(192,64),(64,192),(192,192)]
  let colors=coords.map{bitmap.colorAt(x:$0.0,y:$0.1)!.usingColorSpace(.deviceRGB)!}
  for c in colors { print("DISPLAY_WINDOW",c.redComponent,c.greenComponent,c.blueComponent) }
  let ok=colors[0].redComponent>0.85 && colors[0].blueComponent<0.15 && colors[1].greenComponent>0.85 && colors[1].redComponent<0.15 && colors[2].blueComponent>0.85 && colors[2].redComponent<0.15 && colors[3].redComponent>0.85 && colors[3].greenComponent>0.85
  let raw=coords.map{pixel(read,$0.0,$0.1)},display=colors.map{[$0.redComponent,$0.greenComponent,$0.blueComponent]}
  try JSONSerialization.data(withJSONObject:["passed":ok,"raw":raw,"display":display,"cameraModelZ":portal.camera.position.z,"cameraPresentationZ":portal.camera.presentation.position.z]).write(to:out.appendingPathComponent("result.json"))
  precondition(ok,"The production window must preserve all four colored corners")
  print("WINDOW_NATIVE_GPU_PASS")
 }
}
'''
Path('/tmp/window-probe.swift').write_text(header+source+body,encoding='utf-8')
