import ARKit
import CoreImage
import UIKit

/// One private, measured, textured wall patch. Uses ARKit image detection in the
/// existing session; never starts another camera or a continuous Vision model.
@MainActor final class RoomReference68 {
    struct Record: Codable, Sendable {
        var version=1
        let world: UUID
        let width: Float
        let pose: [Float]
        let image: Data
    }
    nonisolated static let name="JarvisRoomReference68"
    private(set) var record: Record?
    private(set) var image: ARReferenceImage?
    private(set) var saving=false
    private(set) var searching=false
    private var epoch=UUID()
    private var until=0.0
    private var lastSample = -Double.infinity
    private var candidate: simd_float4x4?
    private var samples=0
    var onStatus: ((String)->Void)?
    nonisolated private static var file: URL {
        URL.applicationSupportDirectory.appendingPathComponent("RoomReference68.json")
    }
    nonisolated static func pose(_ values:[Float])->simd_float4x4? {
        guard values.count==16,values.allSatisfy(\.isFinite) else { return nil }
        let m=simd_float4x4(columns:(SIMD4(values[0],values[1],values[2],values[3]),SIMD4(values[4],values[5],values[6],values[7]),SIMD4(values[8],values[9],values[10],values[11]),SIMD4(values[12],values[13],values[14],values[15])))
        guard abs(simd_determinant(m)-1)<0.05,abs(m.columns.3.w-1)<0.001,
              abs(m.columns.0.w)+abs(m.columns.1.w)+abs(m.columns.2.w)<0.001 else {return nil}
        return m
    }
    nonisolated static func correction(observed:simd_float4x4,saved:simd_float4x4)->simd_float4x4? {
        let delta=observed*simd_inverse(saved)
        guard delta.columns.3.x.isFinite,simd_length(SIMD3(delta.columns.3.x,delta.columns.3.y,delta.columns.3.z))<30 else {return nil}
        return delta
    }
    private static func usable(_ image:ARReferenceImage) async -> Bool {
        await withCheckedContinuation { continuation in
            image.validate { error in continuation.resume(returning:error == nil) }
        }
    }
    func load() async {
        guard record==nil,!saving else{return}
        let own=epoch
        let loaded:Record?=await Task.detached(priority:.utility) {
            guard let data=try? Data(contentsOf:Self.file),data.count<600_000,
                  let row=try? JSONDecoder().decode(Record.self,from:data),row.version==1,
                  row.width>=0.06,row.width<=1.4,Self.pose(row.pose) != nil else{return nil}
            return row
        }.value
        guard epoch==own,let loaded,let cg=UIImage(data:loaded.image)?.cgImage else{return}
        let reference=ARReferenceImage(cg,orientation:.up,physicalWidth:CGFloat(loaded.width));reference.name=Self.name
        guard await Self.usable(reference),epoch==own,!Task.isCancelled else{return}
        record=loaded;image=reference
    }
    func startSearch(at time:Double) -> Bool {
        guard image != nil else {onStatus?("Cadastre uma referência primeiro: aponte para um detalhe fixo da parede e diga salvar referência do quarto.");return false}
        searching=true;until=time+20;candidate=nil;samples=0;lastSample = -.infinity
        onStatus?("Mostre o mesmo detalhe fixo da parede. A mão e a câmera continuam ativas.");return true
    }
    func stop() { epoch=UUID();searching=false;candidate=nil;samples=0 }
    func forget() {
        stop();record=nil;image=nil
        try? FileManager.default.removeItem(at:Self.file)
        onStatus?("Referência visual apagada. O mapa do quarto foi preservado.")
    }
    func tick(at time:Double) -> Bool {
        guard searching,time>until else{return false}
        searching=false;candidate=nil;samples=0
        onStatus?("Não encontrei a referência nesta tentativa. O mapa foi preservado; diga recuperar referência do quarto para tentar novamente.")
        return true
    }
    func observe(_ anchor:ARImageAnchor,at time:Double)->simd_float4x4? {
        guard searching,anchor.referenceImage.name==Self.name,anchor.isTracked,time<=until,time-lastSample>=0.15,
              let record,let saved=Self.pose(record.pose) else{return nil}
        lastSample=time
        if let candidate {
            let a=candidate.columns.3,b=anchor.transform.columns.3
            let stable=simd_distance(SIMD3(a.x,a.y,a.z),SIMD3(b.x,b.y,b.z))<0.025 && simd_dot(candidate.columns.2,anchor.transform.columns.2)>0.997
            samples=stable ? samples+1:1
        } else {samples=1}
        candidate=anchor.transform
        guard samples>=3,let delta=Self.correction(observed:anchor.transform,saved:saved) else{return nil}
        searching=false;return delta
    }
    func capture(view:ARSCNView,world:UUID,localized:Bool) async -> ARAnchor? {
        guard !saving,localized,let frame=view.session.currentFrame,case .normal=frame.camera.trackingState else {
            onStatus?("Alinhe o quarto uma vez antes de cadastrar a referência. Não vou salvar uma posição incerta.");return nil
        }
        let size=view.bounds.size
        guard size.width>0,size.height>0 else{return nil}
        let face=view.window?.windowScene?.interfaceOrientation ?? .portrait
        let display=frame.displayTransform(for:face,viewportSize:size)
        // Sensor coordinates, not a snapshot containing virtual panels.
        let region=CGRect(x:0.38,y:0.35,width:0.24,height:0.30)
        let uv=[CGPoint(x:region.minX,y:region.midY),CGPoint(x:region.maxX,y:region.midY),CGPoint(x:region.midX,y:region.minY),CGPoint(x:region.midX,y:region.maxY),CGPoint(x:region.midX,y:region.midY)]
        let hits=uv.compactMap { p -> ARRaycastResult? in
            let v=p.applying(display),screen=CGPoint(x:v.x*size.width,y:v.y*size.height)
            guard let query=view.raycastQuery(from:screen,allowing:.existingPlaneGeometry,alignment:.vertical) else{return nil}
            return view.session.raycast(query).first
        }
        guard hits.count==5,let plane=hits[0].anchor as? ARPlaneAnchor,
              hits.allSatisfy({$0.anchor?.identifier==plane.identifier}) else {
            onStatus?("Aponte de frente para um detalhe fixo de uma parede já lida. Evite monitor, pessoa e parede lisa; não consegui medir essa referência.");return nil
        }
        let p=hits.map { SIMD3($0.worldTransform.columns.3.x,$0.worldTransform.columns.3.y,$0.worldTransform.columns.3.z) }
        let width=simd_distance(p[0],p[1]),x=simd_normalize(p[1]-p[0]),y=simd_normalize(p[2]-p[3]),z=simd_normalize(simd_cross(x,y))
        let camera=SIMD3(frame.camera.transform.columns.3.x,frame.camera.transform.columns.3.y,frame.camera.transform.columns.3.z)
        guard (0.06...1.4).contains(width),abs(simd_dot(x,y))<0.08,simd_dot(z,simd_normalize(camera-p[4]))>0.96 else {
            onStatus?("Mantenha a câmera de frente e parada. A referência precisa ser plana, fixa e ter detalhes visíveis.");return nil
        }
        let transform=simd_float4x4(columns:(SIMD4(x,0),SIMD4(simd_normalize(simd_cross(z,x)),0),SIMD4(z,0),SIMD4(p[4],1)))
        var values=[Float]()
        for i in 0..<4 {for j in 0..<4 {values.append(transform[i][j])}}
        saving=true;let own=epoch,pixels=frame.capturedImage
        defer {saving=false}
        let pending=Self.file.appendingPathExtension(UUID().uuidString+".pending")
        defer {try? FileManager.default.removeItem(at:pending)}
        let stored=await Task.detached(priority:.utility) { () -> Record? in
            guard let row=Self.buildRecord(pixels:pixels,region:region,width:width,values:values,world:world) else{return nil}
            do {
                try FileManager.default.createDirectory(at:pending.deletingLastPathComponent(),withIntermediateDirectories:true)
                try JSONEncoder().encode(row).write(to:pending,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                return row
            } catch {return nil}
        }.value
        guard epoch==own,!Task.isCancelled,let stored,let cg=UIImage(data:stored.image)?.cgImage else {
            onStatus?("Não salvei a referência. Escolha um desenho, pôster ou textura com mais contraste na parede.");return nil
        }
        let reference=ARReferenceImage(cg,orientation:.up,physicalWidth:CGFloat(stored.width));reference.name=Self.name
        guard await Self.usable(reference),epoch==own,!Task.isCancelled else {
            onStatus?("Esse detalhe não tem pontos visuais suficientes para o ARKit. Escolha um desenho ou pôster fixo com detalhes diferentes.");return nil
        }
        do {
            if FileManager.default.fileExists(atPath:Self.file.path) {
                _=try FileManager.default.replaceItemAt(Self.file,withItemAt:pending)
            } else {try FileManager.default.moveItem(at:pending,to:Self.file)}
        } catch {onStatus?("Não consegui salvar a referência privada. A anterior foi preservada.");return nil}
        record=stored
        image=reference
        onStatus?("Referência privada salva no iPhone. Ao voltar, mostre esse mesmo detalhe fixo para recuperar o quarto.")
        return ARAnchor(name:Self.name,transform:transform)
    }
    nonisolated private static func buildRecord(pixels:CVPixelBuffer,region:CGRect,width:Float,values:[Float],world:UUID)->Record? {

    let context=CIContext(options:[.cacheIntermediates:false])
    let image=CIImage(cvPixelBuffer:pixels),e=image.extent
    let rect=CGRect(x:region.minX*e.width,y:(1-region.maxY)*e.height,width:region.width*e.width,height:region.height*e.height)
    let cropped=image.cropped(to:rect).transformed(by:CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
    let scale=min(1,512/max(rect.width,rect.height)),small=cropped.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
    guard let cg=context.createCGImage(small,from:small.extent),let data=UIImage(cgImage:cg).jpegData(compressionQuality:0.9),data.count<400_000 else{return nil}
    var bytes=[UInt8](repeating:0,count:64*4)
    let thumb=small.transformed(by:CGAffineTransform(scaleX:8/small.extent.width,y:8/small.extent.height))
    bytes.withUnsafeMutableBytes{context.render(thumb,toBitmap:$0.baseAddress!,rowBytes:32,bounds:CGRect(x:0,y:0,width:8,height:8),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())}
    var gray=[Double]()
    for i in stride(from:0,to:bytes.count,by:4) {
        let r=Double(bytes[i]),g=Double(bytes[i+1]),b=Double(bytes[i+2])
        gray.append((r+g+b)/3)
    }
    let mean=gray.reduce(0.0,+)/64.0
    var variance=0.0
    for value in gray {let d=value-mean;variance += d*d}
    variance /= 64.0
    guard variance>500 else{return nil}
    return Record(world:world,width:width,pose:values,image:data)
    }
}
