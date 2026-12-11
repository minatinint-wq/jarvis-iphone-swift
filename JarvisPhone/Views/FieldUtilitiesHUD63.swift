import SwiftUI

struct FieldUtilitiesHUD63: View {
    @ObservedObject var tools:FieldUtilities63

    var body:some View {
        GeometryReader { geo in
            let size=geo.size
            ZStack(alignment:.topLeading) {
                Canvas { context,_ in
                    var path=Path()
                    var last:Int?
                    for dot in tools.sunDots {
                        let p=CGPoint(x:dot.point.x*size.width,y:dot.point.y*size.height)
                        if let last,last+1==dot.id { path.addLine(to:p) } else { path.move(to:p) }
                        let selected=tools.hour==dot.id
                        let radius:CGFloat=selected ? 7:2.5
                        let spot=CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)
                        context.fill(Path(ellipseIn:spot),with:.color(selected ? .yellow:.orange))
                        if dot.id%2==0 || selected {
                            context.draw(Text("\(dot.id)h").font(.caption2).foregroundColor(.yellow),at:CGPoint(x:p.x,y:p.y+13))
                        }
                        last=dot.id
                    }
                    context.stroke(path,with:.color(.yellow.opacity(0.75)),style:StrokeStyle(lineWidth:1.3,dash:[4,3]))
                    for b in tools.boxes {
                        let r=CGRect(x:b.minX*size.width,y:b.minY*size.height,width:b.width*size.width,height:b.height*size.height)
                        context.stroke(Path(roundedRect:r,cornerRadius:3),with:.color(.mint),lineWidth:1.2)
                    }
                }
                if !tools.message.isEmpty {
                    VStack {
                        Spacer()
                        HStack(spacing:6) {
                            if let angle=tools.arrow {
                                Image(systemName:"location.north.fill").foregroundStyle(.mint).rotationEffect(.degrees(angle))
                            }
                            if let ui=tools.picture {
                                Image(uiImage:ui).resizable().scaledToFit().frame(maxWidth:70,maxHeight:58).clipShape(RoundedRectangle(cornerRadius:5))
                            }
                            Text(tools.message).font(.caption.weight(.medium)).foregroundStyle(.white)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        .padding(7).background(.black.opacity(0.79),in:RoundedRectangle(cornerRadius:8))
                        .padding(.horizontal,10).padding(.bottom,min(80,size.height*0.16))
                    }.frame(width:size.width,height:size.height)
                }
            }
        }.allowsHitTesting(false)
    }
}

struct FieldTransitSettings63:View {
    @State private var editing=false
    @State private var key=""
    @State private var result=""
    var body:some View {
        DisclosureGroup("Ônibus em São Paulo",isExpanded:$editing) {
            SecureField("Chave pessoal da SPTrans",text:$key)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
            HStack {
                Button("Salvar chave") { store(key) }.disabled(key.isEmpty)
                Spacer()
                Button("Remover chave") { store("") }
            }.buttonStyle(.borderless)
            if !result.isEmpty { Text(result).font(.caption) }
            if let url=URL(string:"https://www.sptrans.com.br/desenvolvedores/") { Link("Portal do desenvolvedor SPTrans",destination:url) }
        }
    }
    private func store(_ value:String) {
        do {
            try FieldTransit63.saveToken(value);key="";result=value.isEmpty ? "Chave removida.":"Chave salva neste iPhone."
        } catch { result="Não consegui atualizar a chave." }
    }
}
