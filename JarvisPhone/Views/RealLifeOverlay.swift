import SwiftUI
import Translation
import UniformTypeIdentifiers

@MainActor struct RealLifeOverlay:View {
    @ObservedObject var engine:RealLifeEngine
    @ObservedObject var assistant:RemoteAssistant
    var headset:Bool
    var clean:Bool
    @State private var showModes=false
    @State private var showReply=false
    private var hudReply:String { assistant.realLifeReply.isEmpty ? engine.identification:assistant.realLifeReply }
    @State private var importNotes=false
    @State private var selectedText:RealLifeText?
    @State private var showSignCatalog=false
    var body:some View {
        ZStack {
            if headset {
                GeometryReader { bounds in
                    let eyes=SpatialEyeLayout.frames(size:bounds.size)
                    ForEach(eyes.indices,id:\.self) { index in
                        let eye=eyes[index]
                        let radius=min(28,eye.height*0.07)
                        content.frame(width:eye.width,height:eye.height)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius:index==0 ? radius:0,bottomLeadingRadius:index==0 ? radius:0,bottomTrailingRadius:index==1 ? radius:0,topTrailingRadius:index==1 ? radius:0))
                            .position(x:eye.midX,y:eye.midY)
                    }
                }.allowsHitTesting(false)
            } else { content }
            if !headset && !clean {
                VStack {
                    Spacer()
                    if showModes { controls }
                    HStack(spacing:8) {
                        Button { showModes.toggle() } label: { Label("Ajustes",systemImage:"slider.horizontal.3").padding(10).frame(minWidth:44,minHeight:44) }
                        Button { engine.togglePause() } label: { Image(systemName:engine.paused ? "play.fill" : "pause.fill").padding(10) }.accessibilityLabel("Pausar ou retomar análise")
                        Button { engine.captureProtectedPhoto() } label: { Image(systemName:"camera").padding(10) }.accessibilityLabel("Captura com fundo borrado").disabled(engine.exporting)
                        Spacer()
                        Image(systemName:assistant.realLifeListening ? "mic.fill" : "mic.slash").foregroundStyle(assistant.realLifeListening ? .cyan : .orange)
                            .accessibilityLabel(assistant.realLifeListening ? "Escuta ativa" : "Escuta pausada ou não autorizada")
                        if showModes { Text("Análise \(Int(engine.latencyMS)) ms").font(.caption2.monospacedDigit()).padding(7) }
                    }.background(.black.opacity(0.80),in:Capsule())
                }.padding(12)
            }
            if #available(iOS 18.0, *) { RealLifeTranslationTask(engine:engine).allowsHitTesting(false) }
            else if engine.mode == .translate {
                Text("Tradução local requer iOS 18 ou posterior; o reconhecimento de texto continua ativo.")
                    .font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()).padding(.top,80).frame(maxHeight:.infinity,alignment:.top)
            }
        }.foregroundStyle(.white)
        .task(id:hudReply) {
            showReply = !hudReply.isEmpty
            guard showReply else { return }
            do { try await Task.sleep(for:.seconds(8)) } catch { return }
            showReply=false
        }
        .task(id:engine.carAnnouncements.first) {
            guard let announcement=engine.carAnnouncements.first,engine.mode.identifiesObjects,!engine.paused else { return }
            await assistant.speakCarVisualResult(announcement.text,requested:announcement.requested)
            engine.finishCarAnnouncement(announcement.id)
        }
        .fileImporter(isPresented:$importNotes,allowedContentTypes:[.json]) { result in
            do {
                let url=try result.get(),access=url.startAccessingSecurityScopedResource();defer { if access { url.stopAccessingSecurityScopedResource() } }
                try engine.importMusicMap(Data(contentsOf:url,options:.mappedIfSafe))
            } catch { engine.showStatus("Mapa de notas inválido. Use JSON com notes, pinchOn e pinchOff.") }
        }
        .sheet(item:$engine.selectedCar) { car in details(car) }
        .sheet(item:$selectedText) { line in
            VStack(alignment:.leading,spacing:18) { Text("Texto reconhecido").font(.title2);Text(line.text);Divider();Text(engine.translated[line.text] ?? "A tradução ainda não está pronta.") }.padding().presentationDetents([.medium,.large])
        }
        .sheet(isPresented:Binding(get:{engine.exportedFile != nil},set:{if !$0 {engine.exportedFile=nil}})) {
            if let url=engine.exportedFile { RealLifeShare(items:[url]) }
        }
    }
    private var content:some View {
        GeometryReader { bounds in
            ZStack(alignment:.topLeading) {
                RealLifeScannerHUD(detections:engine.paused ? []:engine.detections,headset:headset,showDetails:!showReply || hudReply.isEmpty)
                VStack {
                    if let notice=engine.recognitionNotice {
                        Text(notice).font(.system(size:11,weight:.medium)).lineLimit(3).padding(8).background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:8))
                    } else if engine.detections.isEmpty && !engine.mode.capturesHands {
                        Text(engine.spatialCapturePriority ? "LENDO O AMBIENTE":"ENQUADRE UM OBJETO").font(.system(size:9,weight:.medium,design:.monospaced)).tracking(1).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    HStack { Spacer();Label(assistant.realLifeListening ? "ESCUTA ATIVA":"MIC INATIVO",systemImage:assistant.realLifeListening ? "mic.fill":"mic.slash")
                            .font(.system(size:8,weight:.medium,design:.monospaced)).foregroundStyle(assistant.realLifeListening ? .cyan:.white.opacity(0.6)) }
                }.padding(.horizontal,14).padding(.top,headset ? 42:60).padding(.bottom,headset || clean ? 8:78).allowsHitTesting(false)
                if engine.mode == .translate {
                    ForEach(engine.text) { line in
                        Button { selectedText=line } label: {
                            Text(engine.translated[line.text] ?? line.text).font(.system(size:12,weight:.semibold)).lineLimit(3)
                                .padding(5).background(.black.opacity(0.80),in:RoundedRectangle(cornerRadius:5))
                        }.frame(width:max(64,line.box.width*bounds.size.width),alignment:.leading)
                            .position(x:line.box.midX*bounds.size.width,y:line.box.midY*bounds.size.height)
                    }
                }
                if engine.mode == .sketch { drawing(size:bounds.size).allowsHitTesting(false) }
                if engine.airStringsVisible { strings(size:bounds.size).allowsHitTesting(false) }
                if engine.mode == .libras {
                    VStack(alignment:.leading,spacing:6) {
                        Text(engine.sign?.label ?? "Mostre uma letra ou gesto").font(.title2.weight(.semibold)).foregroundStyle(.cyan)
                        Text(engine.sign?.category == .gesture ? "Gesto convencional · reconhecimento local" : "Datilologia local · 15 letras estáticas").font(.caption)
                        if let result=engine.sign,result.progress>0,result.label==nil { ProgressView(value:result.progress).tint(.cyan) }
                        Text(engine.signProfile == .letters ? "A B C D E I L M N O R S U V W" : "🤟  🤘  👍  👎  ✌️  👌  ✋  🤙").font(.caption2)
                        if !engine.signHistory.isEmpty { Text(engine.signHistory.suffix(4).joined(separator:" · ")).font(.caption2).lineLimit(2) }
                    }.padding(12).background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:14)).padding(.top,86).padding(.leading,12)
                    if !engine.signingText.isEmpty {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                RealLifeSigningAvatar(text:String(engine.signingText.prefix(240)))
                                    .frame(width:min(260,bounds.size.width*0.7),height:min(245,bounds.size.height*0.45))
                                    .padding(9).background(.black.opacity(0.86),in:RoundedRectangle(cornerRadius:14))
                            }
                        }.padding(.trailing,12).padding(.bottom,headset || clean ? 40 : 155)
                    }
                }
                if !engine.sceneTags.isEmpty {
                    VStack(alignment:.leading,spacing:3) {
                        Label("NO ENQUADRAMENTO",systemImage:"viewfinder").font(.system(size:9,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.55))
                        ForEach(engine.sceneTags) { tag in
                            HStack(spacing:5) { Image(systemName:tag.biological ? "leaf":"cube");Text(tag.name);Text(String(Int(tag.confidence*100))+"%").foregroundStyle(.white.opacity(0.6)) }.font(.system(size:12,weight:.semibold)).foregroundStyle(.cyan)
                            if tag.biological { Text("Grupo visual · espécie não confirmada").font(.system(size:9)).foregroundStyle(.white.opacity(0.6)) }
                        }
                    }.padding(8).background(.black.opacity(0.72),in:RoundedRectangle(cornerRadius:10)).padding(.top,60).padding(.leading,10)
                }
                if engine.mode != .vision {
                    VStack { Spacer();Text(engine.status).font(.caption).padding(9).background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:10)).padding(.bottom,clean || headset ? 10 : 110) }.frame(maxWidth:.infinity)
                }
                let reply=hudReply
                if !reply.isEmpty && showReply {
                    VStack { Spacer()
                        Label(reply,systemImage:"viewfinder")
                            .font(.system(size:headset ? 13 : 15,weight:.medium)).fixedSize(horizontal:false,vertical:true)
                            .padding(10).background(.black.opacity(0.84),in:RoundedRectangle(cornerRadius:12))
                            .padding(.bottom,headset || clean ? 34 : 150)
                    }.padding(.horizontal,14).frame(maxWidth:.infinity).allowsHitTesting(false)
                }
            }
        }
    }
    private func drawing(size:CGSize)->some View {
        Canvas { context,_ in
            for stroke in engine.drawing.strokes {
                guard let first=stroke.points.first else { continue }
                var path=Path();path.move(to:CGPoint(x:first.x*size.width,y:first.y*size.height))
                for point in stroke.points.dropFirst() { path.addLine(to:CGPoint(x:point.x*size.width,y:point.y*size.height)) }
                context.stroke(path,with:.color(.cyan),style:StrokeStyle(lineWidth:stroke.width,lineCap:.round,lineJoin:.round))
            }
        }
    }
    private func strings(size:CGSize)->some View {
        TimelineView(.animation(minimumInterval:1.0/30,paused:!engine.airStringsVisible)) { timeline in
            Canvas { context,_ in
                let board=engine.airStrings,time=ProcessInfo.processInfo.systemUptime
                for (index,string) in board.strings.enumerated() {
                    var line=Path()
                    for step in 0...32 {
                        let t=Double(step)/32,offset=board.offset(index:index,position:t,time:time,reducedMotion:UIAccessibility.isReduceMotionEnabled)
                        let p=CGPoint(x:(string.start.x+(string.end.x-string.start.x)*t+offset.x)*size.width,y:(string.start.y+(string.end.y-string.start.y)*t+offset.y)*size.height)
                        if step==0 { line.move(to:p) } else { line.addLine(to:p) }
                    }
                    let held=board.held?.index==index
                    context.stroke(line,with:.color(held ? .white:.cyan.opacity(0.80)),style:StrokeStyle(lineWidth:held ? 2.2:1.2,lineCap:.round))
                    for endpoint in [string.start,string.end] {
                        let r=CGRect(x:endpoint.x*size.width-3,y:endpoint.y*size.height-3,width:6,height:6)
                        context.fill(Path(ellipseIn:r),with:.color(.cyan))
                    }
                    context.draw(Text(string.label).font(.system(size:10,weight:.medium,design:.monospaced)).foregroundColor(.cyan),at:CGPoint(x:string.start.x*size.width,y:string.start.y*size.height-13))
                }
                if let start=board.anchor,let end=engine.airStringCursor {
                    var line=Path();line.move(to:CGPoint(x:start.x*size.width,y:start.y*size.height));line.addLine(to:CGPoint(x:end.x*size.width,y:end.y*size.height))
                    context.stroke(line,with:.color(.white.opacity(0.75)),style:StrokeStyle(lineWidth:1.3,dash:[4,5]))
                }
            }
        }
    }
    @ViewBuilder private var controls:some View {
        switch engine.mode {
        case .strings:
            HStack {
                Picker("Instrumento",selection:$engine.instrument) { ForEach(StudioInstrument.allCases) { Text($0.rawValue).tag($0) } }.tint(.cyan)
                Menu("Notas") {
                    Button("Importar mapa JSON") { importNotes=true }
                    if let file=Bundle.main.url(forResource:"RealLifeMusicMap",withExtension:"json") { ShareLink("Salvar exemplo",item:file) }
                }
            }.font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule())
        case .sketch:
            HStack { Button("Desfazer") { engine.undoDrawing() };Button("Limpar") { engine.clearDrawing() };Slider(value:Binding(get:{Double(engine.drawing.width)},set:{engine.setBrush(color:engine.drawing.color,width:CGFloat($0))}),in:1...16) }.padding(8).background(.black.opacity(0.8),in:Capsule())
        case .translate:
            Picker("Traduzir para",selection:$engine.targetLanguage) { Text("Português").tag("pt");Text("Inglês").tag("en");Text("Espanhol").tag("es") }.pickerStyle(.segmented).padding(8).background(.black.opacity(0.8),in:Capsule())
        case .libras:
            VStack(spacing:7) {
                Picker("Reconhecer",selection:Binding(get:{engine.signProfile},set:{engine.setSignProfile($0)})) {
                    ForEach(RealLifeSignProfile.allCases) { profile in Text(profile.title).tag(profile) }
                }.pickerStyle(.segmented)
                HStack {
                    Button("Catálogo de gestos") { showSignCatalog.toggle() }
                    Spacer()
                    Button("Limpar") { engine.clearSignHistory() }
                }.font(.caption)
                if showSignCatalog {
                    ScrollView {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(RealLifeSimpleGesture.allCases) { gesture in
                                Text(gesture.emoji+" "+gesture.title).bold()
                                Text(gesture.instruction).font(.caption2)
                            }
                            Text("Gestos convencionais não são um dicionário de Libras. Em Automático, V e outras formas ambíguas priorizam letras; selecione Gestos para ler Paz ou Pare.").font(.caption2).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:150)
                }
                TextField("Soletrar com a mão 3D",text:$engine.signingText).textFieldStyle(.roundedBorder).autocorrectionDisabled()
            }.padding(9).background(.black.opacity(0.85),in:RoundedRectangle(cornerRadius:14)).frame(maxWidth:360)
        case .camera: Text("Foto protegida · fundo borrado antes de salvar").font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule())
        default: EmptyView()
        }
    }
    private func details(_ car:RealLifeDetection)->some View {
        NavigationStack {
            Form {
                LabeledContent("Veículo",value:car.title)
                LabeledContent("Marca",value:car.carMatch?.brand ?? "Não identificada")
                LabeledContent("Modelo",value:car.model ?? "Não identificado")
                LabeledContent("Cor estimada",value:car.color ?? "Não identificada")
                LabeledContent("Tipo",value:car.type ?? "Não identificado")
                LabeledContent("Placa",value:car.plate ?? "Lendo — são necessários 3 quadros concordantes")
                LabeledContent("Confiança da detecção",value:"\(Int(car.confidence*100))%")
                Text("Dados apenas nesta sessão. Sem consulta de dono, histórico ou situação do veículo.").font(.caption)
                LabeledContent("Confiança visual",value:car.carMatch.map{"\(Int($0.confidence*100))%"} ?? "Aguardando confirmação")
                if let years=car.carMatch?.years { LabeledContent("Faixa da geração",value:years) }
                Text("Identificação estimada pela imagem, no iPhone. Não consulta a placa; o ano exato do veículo não é determinado pela aparência.").font(.caption)
            }.navigationTitle("Carro detectado").toolbar { Button("Fechar") { engine.selectedCar=nil } }
        }
    }
}

@available(iOS 18.0, *)
@MainActor private struct RealLifeTranslationTask:View {
    @ObservedObject var engine:RealLifeEngine
    @State private var configuration:TranslationSession.Configuration?
    @State private var configuredTarget:String?
    @State private var generation=0
    var body:some View {
        Color.clear.frame(width:1,height:1)
            .onChange(of:engine.text.map(\.text)) { _,_ in prepare() }
            .onChange(of:engine.targetLanguage) { _,_ in engine.translated=[:];prepare() }
            .onChange(of:engine.mode) { _,mode in if mode != .translate { generation+=1;configuration=nil } else { prepare() } }
            .translationTask(configuration) { session in
                let own=generation,target=engine.targetLanguage
                let lines=Array(Set(engine.text.map(\.text))).sorted().prefix(16)
                guard engine.mode == .translate,!lines.isEmpty else { return }
                do {
                    let requests=lines.map{TranslationSession.Request(sourceText:$0,clientIdentifier:$0)}
                    let result=try await session.translations(from:requests)
                    guard own==generation,engine.mode == .translate,target==engine.targetLanguage else { return }
                    for row in result { if let key=row.clientIdentifier { engine.translated[key]=row.targetText } }
                    if engine.translated.count>100 { engine.translated=engine.translated.filter{lines.contains($0.key)} }
                } catch { if own==generation { engine.showStatus("A tradução precisa dos idiomas da Apple baixados. Confira a conexão para preparar os idiomas; depois funciona localmente.") } }
            }
    }
    private func prepare() {
        guard engine.mode == .translate,!engine.text.isEmpty,engine.text.contains(where:{engine.translated[$0.text]==nil}) else { return }
        generation+=1
        let wanted=TranslationSession.Configuration(source:nil,target:Locale.Language(identifier:engine.targetLanguage))
        if configuration == nil || configuredTarget != engine.targetLanguage {
            configuredTarget=engine.targetLanguage
            configuration=wanted
        } else { configuration?.invalidate() }
    }
}

private struct RealLifeShare:UIViewControllerRepresentable {
    var items:[Any]
    func makeUIViewController(context:Context)->UIActivityViewController { UIActivityViewController(activityItems:items,applicationActivities:nil) }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) { }
}


/// All coordinates are camera-view coordinates, never claimed eye tracking.
enum RealLifeHUDLayout {
    static func focus(_ rows:[RealLifeDetection])->RealLifeDetection? {
        let candidates=rows.filter { $0.box.width>0.015 && $0.box.height>0.015 && $0.confidence>=0.5 }
        let underAim=candidates.filter{$0.box.contains(CGPoint(x:0.5,y:0.5))}
        let pool=underAim.isEmpty ? candidates:underAim
        return pool.filter { underAim.count>0 || hypot($0.box.midX-0.5,$0.box.midY-0.5)<0.3 }
            .min { a,b in
                let da=hypot(a.box.midX-0.5,a.box.midY-0.5)+(a.label == "person" ? 0.12:0)
                let db=hypot(b.box.midX-0.5,b.box.midY-0.5)+(b.label == "person" ? 0.12:0)
                return da<db
            }
    }
    static func infoRect(size:CGSize,headset:Bool)->CGRect {
        let width=min(headset ? CGFloat(230):270,max(1,size.width-28))
        return CGRect(x:14,y:max(58,size.height-(headset ? 126:200)),width:width,height:108)
    }
}

@MainActor struct RealLifeScannerHUD:View {
    let detections:[RealLifeDetection]
    var headset:Bool
    var showDetails=true
    private var target:RealLifeDetection? { RealLifeHUDLayout.focus(detections) }
    private func tint(_ row:RealLifeDetection)->Color {
        row.isAnimal ? Color(red:0.5,green:0.96,blue:0.69):row.isVehicle ? Color(red:0.40,green:0.91,blue:1):Color(red:1,green:0.79,blue:0.39)
    }
    private func primary(_ row:RealLifeDetection)->String { row.carMatch?.name ?? row.device?.name ?? row.title }
    private func category(_ row:RealLifeDetection)->String { row.isVehicle ? "VEÍCULO":row.isAnimal ? "ANIMAL":"OBJETO" }
    private func symbol(_ row:RealLifeDetection)->String { row.isVehicle ? "car.side":row.isAnimal ? "pawprint":"viewfinder" }
    var body:some View {
        GeometryReader { geometry in
            let size=geometry.size,focus=target,card=RealLifeHUDLayout.infoRect(size:size,headset:headset)
            ZStack(alignment:.topLeading) {
                ForEach(Array(detections.sorted { a,b in
                    if a.id==focus?.id { return b.id != focus?.id }
                    if b.id==focus?.id { return false }
                    return a.box.width*a.box.height>b.box.width*b.box.height
                }.prefix(headset ? 4:5))) { row in
                    marker(row,size:size,focused:row.id==focus?.id)
                }
                Canvas { context,_ in
                    let center=CGPoint(x:size.width/2,y:size.height/2)
                    var cross=Path()
                    cross.move(to:CGPoint(x:center.x-8,y:center.y));cross.addLine(to:CGPoint(x:center.x-3,y:center.y))
                    cross.move(to:CGPoint(x:center.x+3,y:center.y));cross.addLine(to:CGPoint(x:center.x+8,y:center.y))
                    cross.move(to:CGPoint(x:center.x,y:center.y-8));cross.addLine(to:CGPoint(x:center.x,y:center.y-3))
                    cross.move(to:CGPoint(x:center.x,y:center.y+3));cross.addLine(to:CGPoint(x:center.x,y:center.y+8))
                    context.stroke(cross,with:.color(focus.map{tint($0)} ?? .white.opacity(0.45)),lineWidth:0.8)
                    if let focus,showDetails {
                        let from=CGPoint(x:focus.box.midX*size.width,y:focus.box.midY*size.height)
                        let to=CGPoint(x:card.maxX-18,y:card.minY),elbow=CGPoint(x:to.x,y:max(from.y+12,to.y-16))
                        var leader=Path();leader.move(to:from);leader.addLine(to:elbow);leader.addLine(to:to)
                        context.stroke(leader,with:.color(tint(focus).opacity(0.55)),style:StrokeStyle(lineWidth:0.8,lineCap:.round,lineJoin:.round))
                        context.fill(Path(ellipseIn:CGRect(x:from.x-2,y:from.y-2,width:4,height:4)),with:.color(tint(focus)))
                    }
                }.allowsHitTesting(false)
                if let focus,showDetails {
                    information(focus).frame(width:card.width,height:card.height,alignment:.topLeading)
                        .position(x:card.midX,y:card.midY)
                }
            }
        }.allowsHitTesting(false).accessibilityElement(children:.combine)
    }
    private func marker(_ row:RealLifeDetection,size:CGSize,focused:Bool)->some View {
        let rect=CGRect(x:row.box.minX*size.width,y:row.box.minY*size.height,width:row.box.width*size.width,height:row.box.height*size.height)
        return ZStack(alignment:.topLeading) {
            Path { path in
                let w=rect.width,h=rect.height,c=min(focused ? 18:9,min(w,h)/4)
                for (x,y,sx,sy) in [(CGFloat(0),CGFloat(0),CGFloat(1),CGFloat(1)),(w,0,-1,1),(0,h,1,-1),(w,h,-1,-1)] {
                    path.move(to:CGPoint(x:x+sx*c,y:y));path.addLine(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:x,y:y+sy*c))
                }
            }.stroke(tint(row).opacity(focused ? 0.95:0.35),style:StrokeStyle(lineWidth:focused ? 1.35:0.7,lineCap:.square))
            if !focused {
                Text(row.title).font(.system(size:9,weight:.medium,design:.monospaced)).lineLimit(1)
                    .foregroundStyle(.white.opacity(0.8)).padding(.horizontal,5).padding(.vertical,3)
                    .background(.black.opacity(0.48),in:RoundedRectangle(cornerRadius:3))
            }
        }.frame(width:rect.width,height:rect.height).position(x:rect.midX,y:rect.midY)
    }
    private func information(_ row:RealLifeDetection)->some View {
        let confidence=row.carMatch?.confidence ?? Double(row.confidence)
        let score="Score \(Int(confidence*100))%"
        return VStack(alignment:.leading,spacing:5) {
            HStack(spacing:5) {
                Image(systemName:symbol(row));Text(category(row)).tracking(1.3);Spacer()
                Text("VISUAL").foregroundStyle(.white.opacity(0.45))
            }.font(.system(size:8,weight:.semibold,design:.monospaced)).foregroundStyle(tint(row))
            Text(primary(row)).font(.system(size:headset ? 15:17,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.72).foregroundStyle(.white)
            HStack(spacing:7) {
                if let color=row.color { Text(color.capitalized) }
                Text(score)
            }.font(.system(size:10,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.67))
            if let record=row.registration { Text(record.hudText).font(.system(size:10,weight:.medium)).foregroundStyle(tint(row)).lineLimit(1) }
            else if row.isVehicle,row.carMatch == nil { Text("Modelo ainda não confirmado").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
            else if row.device != nil { Text("Modelo lido em texto visível").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
            else if row.carMatch != nil { Text("Identificação por aparência").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
        }.padding(.horizontal,12).padding(.vertical,10)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color(red:0.02,green:0.045,blue:0.055).opacity(0.88),in:RoundedRectangle(cornerRadius:9))
            .overlay(alignment:.leading) { RoundedRectangle(cornerRadius:1).fill(tint(row)).frame(width:2).padding(.vertical,12) }
            .overlay { RoundedRectangle(cornerRadius:9).stroke(.white.opacity(0.10),lineWidth:0.6) }
    }
}
