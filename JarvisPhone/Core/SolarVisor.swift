import CoreVideo
import SwiftUI

enum SolarVisorCommand: Equatable {
    case arm, daylight

    static func parse(_ input: String) -> Self? {
        switch PhoneIntentPhrases.normalized(input) {
        case "modo noite", "ativar modo noite", "ativa o modo noite", "modo eclipse",
             "pega o sol", "pegar o sol", "pega o sol de verdade", "pegar o sol de verdade", "capturar o sol", "captura o sol":
            return .arm
        case "modo luz", "ativar modo luz", "ativa o modo luz", "modo dia", "volta a luz do visor",
             "sair do modo noite", "desativar modo noite", "solta o sol":
            return .daylight
        default: return nil
        }
    }
}

/// Confirm a compact, bright patch near the astronomical prediction. Read only the camera's luma plane.
enum SunDisc {
    static func locate(in buffer: CVPixelBuffer, near prediction: CGPoint) -> CGPoint? {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
                format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferGetPlaneCount(buffer) >= 1,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0), height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let bytes = address.assumingMemoryBound(to: UInt8.self)
        return locate(width: width, height: height, near: prediction) { x, y in Int(bytes[y * stride + x]) }
    }

    static func locate(width: Int, height: Int, near p: CGPoint, luma: (Int, Int) -> Int) -> CGPoint? {
        guard width >= 64, height >= 64, (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
        let short = min(width, height)
        let step = max(1, short / 360), span = max(6, short / 14)
        // A phone can bloom the disc or digitally crop it at sunset. Verify the dark
        // surround at two image scales before giving up on a larger apparent disc.
        for ring in [max(4,short/53), max(6,short/24)] {
            if let centre=compactPatch(width:width,height:height,near:p,step:step,span:span,ring:ring,luma:luma) {
                return centre
            }
        }
        return nil
    }

    private static func compactPatch(width:Int,height:Int,near p:CGPoint,step:Int,span:Int,ring:Int,
                                     luma:(Int,Int)->Int) -> CGPoint? {
        let cx = Int(p.x * CGFloat(width)), cy = Int(p.y * CGFloat(height))
        let x0 = max(ring, cx-span), x1 = min(width-1-ring, cx+span)
        let y0 = max(ring, cy-span), y1 = min(height-1-ring, cy+span)
        guard x0 <= x1, y0 <= y1 else { return nil }
        var best: (x:Int, y:Int, score:Double)?
        var runnerUp = 0.0
        for y in stride(from:y0, through:y1, by:step) {
            for x in stride(from:x0, through:x1, by:step) {
                let light = luma(x,y)
                guard light >= 205 else { continue }
                let inner = max(1, step)
                let centre = (light + luma(x-inner,y) + luma(x+inner,y) + luma(x,y-inner) + luma(x,y+inner))/5
                guard centre >= 202 else { continue }
                let outer = max(luma(x-ring,y), luma(x+ring,y), luma(x,y-ring), luma(x,y+ring))
                let contrast = centre - outer
                guard contrast >= 22 else { continue }
                let distance = hypot(Double(x-cx), Double(y-cy))/Double(span)
                guard distance <= 1 else { continue }
                let score = Double(contrast) + Double(centre-202)/3 - distance*18
                if let prev = best {
                    let separate = hypot(Double(prev.x-x), Double(prev.y-y)) > Double(ring)
                    if score > prev.score {
                        if separate { runnerUp = max(runnerUp, prev.score) }
                        best = (x,y,score)
                    } else if separate { runnerUp = max(runnerUp, score) }
                } else { best = (x,y,score) }
            }
        }
        guard let best, best.score >= 22, best.score-runnerUp >= 9 else { return nil }
        // Return the luminous core's centroid rather than the first equally bright pixel.
        let threshold=max(188,luma(best.x,best.y)-14)
        var sx=0, sy=0, count=0
        for y in stride(from:best.y-ring,through:best.y+ring,by:step) {
            for x in stride(from:best.x-ring,through:best.x+ring,by:step) {
                if luma(x,y) >= threshold { sx+=x; sy+=y; count+=1 }
            }
        }
        guard count > 0 else { return nil }
        return CGPoint(x:CGFloat(sx)/CGFloat(count)/CGFloat(width),y:CGFloat(sy)/CGFloat(count)/CGFloat(height))
    }
}

struct SolarGrab {
    private var opened = false
    private var since: TimeInterval?
    private var last = -Double.infinity
    private(set) var held = false

    mutating func update(near: Bool, ratio: Double, time: TimeInterval) -> Bool {
        if !ratio.isFinite || time < last || time-last > 0.45 {
            opened=false; since=nil; held=false
        }
        last=time
        guard ratio.isFinite else { return false }
        if ratio > 0.48 { opened=true; since=nil; held=false; return false }
        if !near && ratio < 0.28 { opened=false }
        guard opened, near, ratio < 0.28, !held else { since=nil; return false }
        guard let since else { self.since=time; return false }
        guard time-since >= 0.12 else { return false }
        opened=false; held=true; self.since=nil
        return true
    }

    var claimsHand: Bool { held || since != nil }
}

@MainActor final class SolarVisor: ObservableObject {
    @Published private(set) var night = false
    @Published private(set) var guide = false
    @Published private(set) var target: CGPoint?
    @Published private(set) var hint = ""
    private var offset = CGPoint.zero
    private var verified = -Double.infinity
    private var timestamp = -Double.infinity
    private var gesture = SolarGrab()

    func arm() { guide=true; message("Procurando o Sol na imagem da câmera.") }
    func daylight() {
        night=false; guide=false; gesture=SolarGrab()
        unavailable("")
    }
    func unavailable(_ reason: String) {
        verified = -.infinity
        timestamp = -.infinity
        if target != nil { target=nil }
        message(reason)
    }
    private func message(_ value: String) {
        let next = guide ? value : ""
        if next != hint { hint=next }
    }

    func observe(predicted: CGPoint, seen: CGPoint?, time: TimeInterval) {
        if let seen {
            offset=CGPoint(x:seen.x-predicted.x, y:seen.y-predicted.y)
            verified=time
        }
        // A closing hand can hide the disc. Carry its last optical correction briefly,
        // following the ephemeris as the phone turns, never the hand.
        guard time >= verified, time-verified <= 0.55 else {
            unavailable("Posição prevista. Aguardando o disco do Sol na imagem."); return
        }
        let corrected=CGPoint(x:predicted.x+offset.x, y:predicted.y+offset.y)
        guard (0...1).contains(corrected.x), (0...1).contains(corrected.y) else { unavailable(""); return }
        timestamp=time
        if target != corrected { target=corrected }
        message("Sol localizado. Faça a pinça sobre ele.")
    }

    func hand(point: CGPoint?, size: CGSize, ratio: Double, time: TimeInterval) -> Bool {
        let near: Bool
        if let point, let target, size.width>0, size.height>0,
           time >= timestamp-0.25, time-timestamp <= 0.35 {
            let dx=point.x-target.x*size.width, dy=point.y-target.y*size.height
            near=hypot(dx,dy) <= min(42,max(22,min(size.width,size.height)*0.065))
        } else { near=false }
        if gesture.update(near:near,ratio:ratio,time:time) {
            night.toggle(); guide=false; message("")
        }
        return gesture.claimsHand
    }
    func resetHand() { gesture=SolarGrab() }
}

struct SolarVisorHUD: View {
    @ObservedObject var visor: SolarVisor
    let headset: Bool
    var body: some View {
        GeometryReader { geo in
            let eyes = headset ? SpatialEyeLayout.frames(size:geo.size) : [CGRect(origin:.zero,size:geo.size)]
            ForEach(eyes.indices,id:\.self) { index in
                let eye=eyes[index]
                ZStack {
                    Canvas { context, size in
                        let rect=Path(CGRect(origin:.zero,size:size))
                        let shade=Color(red:0.025,green:0.043,blue:0.095).opacity(0.62)
                        if let p=visor.target {
                            let centre=CGPoint(x:p.x*size.width,y:p.y*size.height)
                            let radius=max(14,min(size.width,size.height)*0.12)
                            let gradient=Gradient(stops:[.init(color:.clear,location:0.0),.init(color:.clear,location:0.16),.init(color:shade,location:1.0)])
                            context.fill(rect,with:.radialGradient(gradient,center:centre,startRadius:0,endRadius:radius))
                        } else { context.fill(rect,with:.color(shade)) }
                    }
                    .opacity(visor.night ? 1 : 0)
                    .animation(.easeInOut(duration:0.55),value:visor.night)
                    if visor.guide {
                        if let p=visor.target {
                            Circle().strokeBorder(Color.white.opacity(0.82),style:StrokeStyle(lineWidth:1.4,dash:[5,4]))
                                .frame(width:34,height:34).position(x:p.x*eye.width,y:p.y*eye.height)
                        }
                        Text(visor.hint).font(.caption2.weight(.medium)).foregroundStyle(.white)
                            .padding(7).background(.black.opacity(0.65),in:Capsule())
                            .position(x:eye.width*0.5,y:eye.height*0.79)
                    }
                }
                .frame(width:eye.width,height:eye.height).clipped().position(x:eye.midX,y:eye.midY)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
