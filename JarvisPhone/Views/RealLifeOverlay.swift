import SwiftUI
import Translation
import UniformTypeIdentifiers

@MainActor struct RealLifeOverlay:View {
    @ObservedObject var engine:RealLifeEngine
    @ObservedObject var assistant:RemoteAssistant
    var headset:Bool
    var clean:Bool
    @State private var showModes=false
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
                    controls
                    if showModes {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack(spacing:8) {
                                ForEach(RealLifeMode.allCases) { mode in
                                    Button { assistant.realLifeMode=mode } label: {
                                        Label(mode.title,systemImage:mode.symbol).font(.caption.weight(.semibold)).padding(10)
                                            .background(mode == engine.mode ? Color.cyan.opacity(0.25) : .black.opacity(0.8),in:Capsule())
                                    }.accessibilityLabel("Modo "+mode.title)
                                }
                            }
                        }
                    }
                    HStack(spacing:8) {
                        Button { showModes.toggle() } label: { Label(engine.mode.title,systemImage:engine.mode.symbol).padding(10) }
                        Button { engine.togglePause() } label: { Image(systemName:engine.paused ? "play.fill" : "pause.fill").padding(10) }.accessibilityLabel("Pausar ou retomar análise")
                        Button { engine.captureProtectedPhoto() } label: { Image(systemName:"camera").padding(10) }.accessibilityLabel("Captura com fundo borrado").disabled(engine.exporting)
                        Spacer()
                        Image(systemName:assistant.realLifeListening ? "mic.fill" : "mic.slash").foregroundStyle(assistant.realLifeListening ? .cyan : .orange)
                            .accessibilityLabel(assistant.realLifeListening ? "Escuta ativa" : "Escuta pausada ou não autorizada")
                        Text("Análise \(Int(engine.latencyMS)) ms").font(.caption2.monospacedDigit()).padding(7)
                    }.background(.black.opacity(0.80),in:Capsule())
                }.padding(12)
            }
            if #available(iOS 18.0, *) { RealLifeTranslationTask(engine:engine).allowsHitTesting(false) }
            else if engine.mode == .translate {
                Text("Tradução local requer iOS 18 ou posterior; o reconhecimento de texto continua ativo.")
                    .font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()).padding(.top,80).frame(maxHeight:.infinity,alignment:.top)
            }
        }.foregroundStyle(.white)
        .task(id:engine.carAnnouncements.first?.id) {
            guard let announcement=engine.carAnnouncements.first,engine.mode.identifiesObjects,!engine.paused else { return }
            await assistant.speakCarVisualResult(announcement.text)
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
                if [.vision,.cars].contains(engine.mode) {
                    ForEach(Array(engine.detections.filter{engine.mode != .cars || $0.isVehicle}.sorted{$0.box.width*$0.box.height>$1.box.width*$1.box.height}.prefix(headset ? 5:7))) { detection in
                        detectionBox(detection,size:bounds.size)
                    }
                }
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
                if engine.mode == .strings { strings(size:bounds.size).allowsHitTesting(false) }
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
                if engine.mode == .vision,!engine.sceneTags.isEmpty {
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
                let reply=assistant.realLifeReply.isEmpty ? engine.identification : assistant.realLifeReply
                if !reply.isEmpty {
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
    private func detectionBox(_ row:RealLifeDetection,size:CGSize)->some View {
        let rect=CGRect(x:row.box.minX*size.width,y:row.box.minY*size.height,width:row.box.width*size.width,height:row.box.height*size.height)
        return Button { if row.isVehicle { engine.selectedCar=row } } label: {
            ZStack(alignment:.topLeading) {
                Path { path in
                    let w=rect.width,h=rect.height,c=min(13,min(w,h)/4)
                    for (x,y,sx,sy) in [(CGFloat(0),CGFloat(0),CGFloat(1),CGFloat(1)),(w,0,-1,1),(0,h,1,-1),(w,h,-1,-1)] {
                        path.move(to:CGPoint(x:x+sx*c,y:y));path.addLine(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:x,y:y+sy*c))
                    }
                }.stroke(row.isVehicle ? Color.cyan.opacity(0.8) : .white.opacity(0.55),style:StrokeStyle(lineWidth:1.2,lineCap:.round))
                VStack(alignment:.leading,spacing:2) {
                    Label(row.title+" · "+String(Int(row.confidence*100))+"%",systemImage:row.isVehicle ? "car.side":row.isAnimal ? "pawprint":"cube").font(.system(size:11,weight:.semibold)).lineLimit(1)
                    if row.isVehicle {
                        if let match=row.carMatch {
                            Text(match.name).font(.system(size:14,weight:.semibold)).foregroundStyle(.cyan)
                            Text("Hipótese visual · \(Int(match.confidence*100))%").font(.system(size:10)).foregroundStyle(.white.opacity(0.6))
                        } else { Text("Identificando modelo pela aparência…").font(.caption2) }
                        if let color=row.color { Text("Cor predominante · "+color).font(.system(size:10)).foregroundStyle(.white.opacity(0.75)) }
                        if let plate=row.plate { Text("Placa lida · "+plate).font(.caption.monospaced()) }
                        if let record=row.registration { Text("Consulta pela placa · "+record.hudText).font(.caption.weight(.semibold)).foregroundStyle(.cyan) }
                    } else {
                        if let color=row.color { Text("Cor predominante · "+color).font(.caption2) }
                        if row.label=="cell phone" {
                            Text(row.device?.name ?? "Modelo não confirmado").font(.caption.weight(.semibold)).foregroundStyle(.cyan)
                            if row.device != nil { Text("Texto visível · não verifica hardware").font(.caption2) }
                        }
                    }
                }.padding(.horizontal,8).padding(.vertical,6).background(.black.opacity(0.66),in:RoundedRectangle(cornerRadius:8)).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(width:rect.width,height:rect.height).position(x:rect.midX,y:rect.midY)
            .allowsHitTesting(engine.mode == .cars)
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
        TimelineView(.animation(minimumInterval:1.0/30)) { timeline in
            Canvas { context,_ in
                let notes=engine.musicNotes
                for (i,note) in notes.enumerated() {
                    let y=(CGFloat(i)+0.5)/CGFloat(notes.count)*size.height
                    var line=Path();line.move(to:CGPoint(x:size.width*0.12,y:y));line.addLine(to:CGPoint(x:size.width*0.88,y:y))
                    context.stroke(line,with:.color(.cyan.opacity(0.30)),lineWidth:1)
                    context.draw(Text(RealLifeMusicGesture.name(note)).font(.caption.monospaced()).foregroundColor(.cyan),at:CGPoint(x:size.width*0.08,y:y))
                }
                if let point=engine.notePoint,let note=engine.note {
                    let p=CGPoint(x:point.x*size.width,y:point.y*size.height),age=ProcessInfo.processInfo.systemUptime-engine.noteTime
                    context.draw(Text(note).font(.title2.weight(.bold)).foregroundColor(.white),at:CGPoint(x:p.x,y:p.y-32))
                    if age<0.75 {
                        for i in 0..<12 {
                            let angle=Double(i)*Double.pi/6,radius=age*90
                            let r=CGRect(x:p.x+cos(angle)*radius-2,y:p.y+sin(angle)*radius-2,width:4,height:4)
                            context.fill(Path(ellipseIn:r),with:.color(.cyan.opacity(max(0,1-age/0.75))))
                        }
                    }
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
