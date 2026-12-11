import SwiftUI

struct WorkbenchHUD: View {
    @ObservedObject var shop: Workbench63

    var body: some View {
        GeometryReader { area in
            if case .enroll = shop.tool { BoardEnrollmentHUD63(board:shop.board) }
            if let box=shop.marker,shop.tool != .none {
                let rect=CGRect(x:box.minX*area.size.width,y:box.minY*area.size.height,width:box.width*area.size.width,height:box.height*area.size.height)
                RoundedRectangle(cornerRadius:5).stroke(.mint,lineWidth:2).frame(width:rect.width,height:rect.height).position(x:rect.midX,y:rect.midY)
                VStack(spacing:2) {
                    Text(shop.label)
                    if let date=shop.ends,date > Date() {Text(date,style:.timer).monospacedDigit()}
                }.font(.caption.bold()).lineLimit(2).padding(5).background(.black.opacity(0.8),in:Capsule())
                    .position(x:min(max(rect.midX,area.size.width*0.22),area.size.width*0.78),y:max(18,rect.minY-16))
            }
            if shop.tool == .furniture, let room=shop.room {
                VStack(spacing:3) {
                    Canvas { ctx, size in draw(room,ctx:ctx,size:size) }
                    Text(verdict(room)).font(.caption.bold()).lineLimit(2)
                }.padding(7).foregroundStyle(.white).background(.black.opacity(0.84),in:RoundedRectangle(cornerRadius:12))
                    .frame(width:area.size.width*0.62,height:area.size.height*0.58).position(x:area.size.width/2,y:area.size.height/2)
            }
        }.allowsHitTesting(false)
    }
    private func footprint(_ room:Workbench63.Room)->CGRect {
        let w=shop.quarterTurn ? shop.item.y:shop.item.x
        let d=shop.quarterTurn ? shop.item.x:shop.item.y
        return CGRect(x:Double(shop.position.x)*room.width-w/2,y:Double(shop.position.y)*room.depth-d/2,width:w,height:d)
    }
    private func doorZone(_ r:Workbench63.Room)->CGRect {
        let d=r.doorWidth,parallelZ=abs(r.hingeAxis.y)>abs(r.hingeAxis.x)
        if parallelZ {return CGRect(x:r.door.x<r.width/2 ? r.door.x:r.door.x-d,y:r.door.y-d/2,width:d,height:d)}
        return CGRect(x:r.door.x-d/2,y:r.door.y<r.depth/2 ? r.door.y:r.door.y-d,width:d,height:d)
    }
    private func verdict(_ r:Workbench63.Room)->String {
        let f=footprint(r)
        if shop.item.z>r.height || !CGRect(x:0,y:0,width:r.width,height:r.depth).contains(f) {return "Ultrapassa os limites do quarto"}
        if doorZone(r).intersects(f) {return "Pode interferir na abertura da porta"}
        let n=Workbench63.Room.cells
        for (i,h) in r.silhouette.enumerated() where h>0.15 {
            let cell=CGRect(x:Double(i%n)*r.width/Double(n),y:Double(i/n)*r.depth/Double(n),width:r.width/Double(n),height:r.depth/Double(n))
            if cell.intersects(f) {return "Há volume no scan nesse espaço"}
        }
        return "Dentro das medidas · confira a folga no local"
    }
    private func draw(_ r:Workbench63.Room,ctx:GraphicsContext,size:CGSize) {
        let scale=min(size.width/(r.width+r.depth),size.height/(0.48*(r.width+r.depth)+0.55*r.height))*0.94
        func point(_ x:Double,_ z:Double,_ h:Double=0)->CGPoint {
            CGPoint(x:size.width/2+(x-z-(r.width-r.depth)/2)*scale,
                    y:size.height*0.96-(r.width+r.depth-x-z)*0.48*scale-h*0.55*scale)
        }
        func tile(_ a:CGRect,_ h:Double=0)->Path {
            var p=Path();p.move(to:point(a.minX,a.minY,h));p.addLine(to:point(a.maxX,a.minY,h));p.addLine(to:point(a.maxX,a.maxY,h));p.addLine(to:point(a.minX,a.maxY,h));p.closeSubpath();return p
        }
        let base=CGRect(x:0,y:0,width:r.width,height:r.depth)
        ctx.fill(tile(base),with:.color(.gray.opacity(0.45)));ctx.stroke(tile(base),with:.color(.white.opacity(0.7)),lineWidth:1)
        let n=Workbench63.Room.cells
        for (i,h) in r.silhouette.enumerated() where h>0.15 {
            let cell=CGRect(x:Double(i%n)*r.width/Double(n),y:Double(i/n)*r.depth/Double(n),width:r.width/Double(n),height:r.depth/Double(n))
            ctx.fill(tile(cell,Double(h)),with:.color(.white.opacity(0.35)))
        }
        ctx.fill(tile(doorZone(r)),with:.color(.orange.opacity(0.6)))
        let f=footprint(r),height=shop.item.z
        ctx.stroke(tile(f),with:.color(.cyan),lineWidth:2)
        for x in [f.minX,f.maxX] {for z in [f.minY,f.maxY] {var p=Path();p.move(to:point(x,z));p.addLine(to:point(x,z,height));ctx.stroke(p,with:.color(.cyan),lineWidth:1)}}
        ctx.fill(tile(f,height),with:.color(.cyan.opacity(0.46)));ctx.stroke(tile(f,height),with:.color(.cyan),lineWidth:2)
    }
}
