import SwiftUI
import Translation
import UniformTypeIdentifiers

@MainActor struct RealLifeOverlay:View {
    @ObservedObject var engine:RealLifeEngine
    @ObservedObject var assistant:RemoteAssistant
    var headset:Bool
    var clean:Bool
    @Environment(\.scenePhase) private var scenePhase
    private var ambientActive: Bool { scenePhase == .active && !engine.paused && !engine.exclusiveJutsu72 }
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
            if !headset && !clean && !engine.exclusiveJutsu72 {
                VStack {
                    Spacer()
                    if showModes { controls }
                    HStack(spacing:8) {
                        if let title=([RealLifeMode.strings:"Instrumento",.sketch:"Pincel",.translate:"Tradução",.libras:"Sinais",.camera:"Foto"])[engine.mode] {
                            Button { showModes.toggle() } label: { Label(title,systemImage:"slider.horizontal.3").padding(10).frame(minWidth:44,minHeight:44) }
                        }
                        Button { engine.togglePause() } label: { Image(systemName:engine.paused ? "play.fill" : "pause.fill").padding(10) }.accessibilityLabel("Pausar ou retomar análise")
                        Button { engine.captureProtectedPhoto() } label: { Image(systemName:"camera").padding(10) }.accessibilityLabel("Captura com fundo borrado").disabled(engine.exporting)
                        Spacer()
                        Image(systemName:assistant.realLifeListening ? "mic.fill" : "mic.slash").foregroundStyle(assistant.realLifeListening ? .cyan : .orange)
                            .accessibilityLabel(assistant.realLifeListening ? "Escuta ativa" : "Escuta pausada ou não autorizada")
                        if showModes { Text("Análise \(Int(engine.latencyMS)) ms").font(.caption2.monospacedDigit()).padding(7) }
                    }.background(.black.opacity(0.80),in:Capsule())
                }.padding(12)
            }
            if #available(iOS 18.0, *) { RealLifeTranslationTask(engine:engine,translation:engine.translation67).allowsHitTesting(false) }
            else if engine.translationActive67 {
                Text("Tradução local requer iOS 18 ou posterior; o reconhecimento de texto continua ativo.")
                    .font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()).padding(.top,80).frame(maxHeight:.infinity,alignment:.top)
            }
        }.foregroundStyle(.white)
        .onAppear {
            engine.visualMemory.onAnnouncement = { [weak engine] text in engine?.identificationReply=text }
            engine.fieldUtilities.onSpeech = { [weak engine] text in engine?.identificationReply=text }
            engine.workbench.onSpeech = { [weak engine] text in engine?.identificationReply=text }
            engine.workbench.onHome = { [weak assistant] action in assistant?.requestHome63(action) }
        }
        .onChange(of:assistant.homeResult63?.id) { _,_ in
            guard let answer=assistant.homeResult63 else {return}
            if answer.action != "color" { engine.workbench.homeReply(answer.text,on:answer.on,duration:answer.duration) }
        }
        .onChange(of: ambientActive, initial: true) { _, active in
            AmbientSound61.shared.setEnabled(active)
        }
        .onChange(of:engine.detections.filter(\.visibleEvidence).map(\.visualName).sorted()) { _,names in
            if !engine.paused {UISound69.shared.detected(names)}
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { engine.clearFieldQuery();engine.suspendExtras();assistant.clearHome63() }
        }
        .onDisappear { AmbientSound61.shared.setEnabled(false); engine.clearFieldQuery();engine.suspendExtras();assistant.clearHome63() }
        .background(WalkingRouteVoice(route:engine.sky.route,assistant:assistant))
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
    @ViewBuilder private var content:some View {
        if engine.exclusiveJutsu72 {
            MegaHUD70(kit:engine.mega70).padding(.trailing,12).padding(.bottom,28)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing).allowsHitTesting(false)
        } else {normalContent72}
    }
    private var normalContent72:some View {
        GeometryReader { bounds in
            ZStack(alignment:.topLeading) {
                RealLifeScannerHUD(detections:engine.recognitionNotice != nil ? []:engine.detections,headset:headset,showDetails:!showReply || hudReply.isEmpty)
                SkyHUD(tracker:engine.sky)
                WalkingRouteHUD(route:engine.sky.route)
                MegaHUD70(kit:engine.mega70).padding(.trailing,12).padding(.bottom,28)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                if !engine.paused && !showReply {
                    FieldEvidenceHUD61(sound: AmbientSound61.shared, product: engine.productLabel)
                        .padding(.leading, 10).padding(.bottom, headset || clean ? 25 : 80)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).allowsHitTesting(false)
                }
                VStack {
                    if let notice=engine.recognitionNotice {
                        Text(notice).font(.system(size:11,weight:.medium)).lineLimit(3).padding(8).background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:8))
                    } else if engine.detections.isEmpty && !engine.mode.capturesHands {
                        Text(engine.spatialCapturePriority ? "LENDO O AMBIENTE":"ENQUADRE UM OBJETO").font(.system(size:10,weight:.medium,design:.monospaced)).tracking(1).foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal,8).padding(.vertical,6).background(.black.opacity(0.78),in:Capsule())
                    }
                    Spacer()
                    HStack { Spacer();Label(assistant.realLifeListening ? "ESCUTA ATIVA":"MIC INATIVO",systemImage:assistant.realLifeListening ? "mic.fill":"mic.slash")
                            .font(.system(size:8,weight:.medium,design:.monospaced)).foregroundStyle(assistant.realLifeListening ? .cyan:.white.opacity(0.6)) }
                }.padding(.horizontal,14).padding(.top,headset ? 42:60).padding(.bottom,headset || clean ? 8:78).allowsHitTesting(false)
                if engine.translationActive67 {
                    ForEach(engine.text.prefix(headset ? 4:8)) { line in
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
                if !engine.paused && !engine.sceneTags.isEmpty && (engine.detections.isEmpty || engine.sceneTags.contains(where:{$0.plant != nil})) {
                    VStack(alignment:.leading,spacing:3) {
                        Label("NO ENQUADRAMENTO",systemImage:"viewfinder").font(.system(size:9,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.55))
                        ForEach(engine.sceneTags.filter{engine.detections.isEmpty || $0.plant != nil}.prefix(2)) { tag in
                            HStack(spacing:5) { Image(systemName:tag.biological ? "leaf":"cube");Text(tag.name);Text(String(Int(tag.confidence*100))+"%").foregroundStyle(.white.opacity(0.6)) }.font(.system(size:12,weight:.semibold)).foregroundStyle(.cyan)
                            if tag.biological { Text(tag.plant.map{$0.genusOnly ? "Espécie em aberto":$0.taxon} ?? "Grupo visual · espécie não confirmada").font(.system(size:9)).foregroundStyle(.white.opacity(0.6)) }
                        }
                    }.padding(8).background(.black.opacity(0.72),in:RoundedRectangle(cornerRadius:10)).padding(.top,60).padding(.leading,10)
                }
                if engine.mode != .vision {
                    VStack { Spacer();Text(engine.status).font(.caption).padding(9).background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:10)).padding(.bottom,clean || headset ? 10 : 110) }.frame(maxWidth:.infinity)
                }
                if !engine.paused {
                    VisualMemoryHUD(memory:engine.visualMemory)
                    WorkbenchHUD(shop:engine.workbench)
                    FieldUtilitiesHUD63(tools:engine.fieldUtilities)
                    VStack {Spacer();HStack {Spacer();VStack(alignment:.trailing,spacing:6) {
                        FieldContextHUD67(context:engine.field67)
                        SurfaceMaterialsHUD67(materials:engine.materials67)
                        SpatialSoundHUD67(sound:engine.sound67)
                    }.frame(maxWidth:280)}}.padding(.horizontal,8).padding(.bottom,headset || clean ? 40:115)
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

/// Mounted once outside the per-eye views, even when both eyes draw the route.
@MainActor private struct WalkingRouteVoice: View {
    @ObservedObject var route: WalkingRouteGuide
    let assistant: RemoteAssistant
    var body: some View {
        Color.clear.allowsHitTesting(false).accessibilityHidden(true)
            .task(id:route.voiceCue?.id) {
                guard let cue=route.voiceCue else { return }
                await assistant.speakWalkingInstruction(cue)
                route.finishVoiceCue(cue.id)
            }
    }
}

@available(iOS 18.0, *)
@MainActor private struct RealLifeTranslationTask:View {
    @ObservedObject var engine:RealLifeEngine
    @ObservedObject var translation:ARTranslation67
    @State private var configuration:TranslationSession.Configuration?
    @State private var configuredTarget:String?
    @State private var generation=0
    @State private var preparation=false
    @State private var debounce:Task<Void,Never>?
    @State private var retryAfter=Date.distantPast
    var body:some View {
        Color.clear.frame(width:1,height:1)
            .onChange(of:translation.stable) { _,_ in prepare() }
            .onChange(of:translation.enabled) { _,_ in prepare() }
            .onChange(of:engine.targetLanguage) { _,_ in engine.translated=[:];generation+=1;prepare() }
            .onChange(of:engine.mode) { _,_ in prepare() }
            .onChange(of:engine.paused) { _,paused in if paused { cancel() } else { prepare() } }
            .onChange(of:translation.preparation) { _,_ in
                debounce?.cancel();preparation=true;generation+=1
                configuration=TranslationSession.Configuration(source:Locale.Language(identifier:engine.targetLanguage == "en" ? "pt":"en"),target:Locale.Language(identifier:engine.targetLanguage))
            }
            .onChange(of:translation.readRequest) { _,_ in
                let words=engine.text.prefix(4).compactMap{engine.translated[$0.text]}.joined(separator:". ")
                engine.identificationReply=words.isEmpty ? "Aguarde a tradução do texto visível.":words
            }
            .translationTask(configuration) { session in
                let own=generation,target=engine.targetLanguage
                if preparation {
                    preparation=false
                    do { try await session.prepareTranslation();translation.status="Idiomas preparados para uso local." }
                    catch { translation.status="Não foi possível preparar os idiomas. Confira os idiomas disponíveis nos Ajustes." }
                    guard own==generation else {return};configuration=nil;prepare();return
                }
                let lines=translation.stable.filter{engine.translated[$0]==nil}
                guard engine.translationActive67,!engine.paused,!lines.isEmpty else { return }
                do {
                    let result=try await session.translations(from:lines.map{TranslationSession.Request(sourceText:$0,clientIdentifier:$0)})
                    guard own==generation,engine.translationActive67,!engine.paused,target==engine.targetLanguage else { return }
                    for row in result {if let key=row.clientIdentifier {engine.translated[key]=row.targetText}}
                    if engine.translated.count>160 {engine.translated=engine.translated.filter{translation.stable.contains($0.key)}}
                    translation.status="Tradução local ativa."
                } catch {
                    guard own==generation else {return}
                    retryAfter=Date().addingTimeInterval(15)
                    translation.status="Prepare os idiomas antes do uso offline. Diga preparar tradução offline."
                    engine.showStatus(translation.status)
                }
            }
            .onDisappear {cancel()}
    }
    private func cancel() {debounce?.cancel();debounce=nil;generation+=1;configuration=nil}
    private func prepare() {
        guard engine.translationActive67,!engine.paused else {cancel();return}
        guard Date()>=retryAfter,!translation.stable.isEmpty,translation.stable.contains(where:{engine.translated[$0]==nil}) else {return}
        debounce?.cancel()
        debounce=Task { @MainActor in
            do {try await Task.sleep(for:.milliseconds(450))} catch {return}
            guard engine.translationActive67,!engine.paused,!Task.isCancelled else {return}
            generation+=1
            let wanted=TranslationSession.Configuration(source:nil,target:Locale.Language(identifier:engine.targetLanguage))
            if configuration == nil || configuredTarget != engine.targetLanguage {configuredTarget=engine.targetLanguage;configuration=wanted}
            else {configuration?.invalidate()}
        }
    }
}

private struct RealLifeShare:UIViewControllerRepresentable {
    var items:[Any]
    func makeUIViewController(context:Context)->UIActivityViewController { UIActivityViewController(activityItems:items,applicationActivities:nil) }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) { }
}


/// Several live tracks own independent labels. No center aim or gaze selection.
enum RealLifeHUDLayout {
    struct Entry:Identifiable {
        let detection:RealLifeDetection
        let rect:CGRect
        var id:UUID { detection.id }
    }
    static func visible(_ rows:[RealLifeDetection])->[RealLifeDetection] {
        rows.filter { $0.box.minX.isFinite && $0.box.minY.isFinite && $0.box.width.isFinite && $0.box.height.isFinite && $0.box.width>0.015 && $0.box.height>0.015 && $0.visibleEvidence }
            .sorted { a,b in a.confidence == b.confidence ? a.id.uuidString<b.id.uuidString:a.confidence>b.confidence }
    }
    static func entries(_ rows:[RealLifeDetection],size:CGSize,headset:Bool)->[Entry] {
        let chosen=Array(visible(rows).prefix(headset ? 4:6)).sorted { a,b in a.box.midX == b.box.midX ? a.id.uuidString<b.id.uuidString:a.box.midX<b.box.midX }
        guard !chosen.isEmpty else { return [] }
        let width=min(headset ? CGFloat(160):170,max(1,(size.width-44)/2)),height:CGFloat=80
        let top:CGFloat=headset ? 44:60,bottom=max(top,size.height-height-(headset ? 30:94))
        let split=(chosen.count+1)/2
        var result:[Entry]=[]
        for column in 0...1 {
            let group=Array((column==0 ? chosen.prefix(split):chosen.suffix(chosen.count-split))).sorted { a,b in a.box.midY == b.box.midY ? a.id.uuidString<b.id.uuidString:a.box.midY<b.box.midY }
            for (index,row) in group.enumerated() {
                let right=chosen.count==1 ? row.box.midX>=0.5:column==1
                let x=right ? size.width-14-width:14
                let y=group.count==1 ? (row.box.midY<0.5 ? top:bottom):top+(bottom-top)*CGFloat(index)/CGFloat(group.count-1)
                result.append(Entry(detection:row,rect:CGRect(x:x,y:y,width:width,height:height)))
            }
        }
        return result
    }
}

@MainActor struct RealLifeScannerHUD:View {
    let detections:[RealLifeDetection]
    var headset:Bool
    var showDetails=true
    private func tint(_ row:RealLifeDetection)->Color {
        row.isAnimal ? Color(red:0.5,green:0.96,blue:0.69):row.isVehicle ? Color(red:0.40,green:0.91,blue:1):Color(red:1,green:0.79,blue:0.39)
    }
    private func primary(_ row:RealLifeDetection)->String { row.plant?.name ?? row.visualName }
    private func category(_ row:RealLifeDetection)->String { row.isPlant ? "PLANTA":row.label=="airplane" ? "AVIÃO · CÂMERA":row.isVehicle ? "VEÍCULO":row.isAnimal ? "ANIMAL":"OBJETO" }
    private func symbol(_ row:RealLifeDetection)->String { row.isPlant ? "leaf":row.label=="airplane" ? "airplane":row.isVehicle ? "car.side":row.isAnimal ? "pawprint":"viewfinder" }
    var body:some View {
        GeometryReader { geometry in
            let size=geometry.size,entries=RealLifeHUDLayout.entries(detections,size:geometry.size,headset:headset)
            let detailed=Set(entries.map(\.id))
            ZStack(alignment:.topLeading) {
                ForEach(Array(RealLifeHUDLayout.visible(detections).prefix(16))) { row in
                    marker(row,size:size,focused:detailed.contains(row.id))
                }
                Canvas { context,_ in
                    if showDetails { for entry in entries {
                        let row=entry.detection,card=entry.rect
                        let from=CGPoint(x:row.box.midX*size.width,y:row.box.midY*size.height)
                        let to=CGPoint(x:card.midX<size.width/2 ? card.maxX:card.minX,y:card.midY)
                        let elbow=CGPoint(x:to.x+(card.midX<size.width/2 ? 12:-12),y:from.y)
                        var leader=Path();leader.move(to:from);leader.addLine(to:elbow);leader.addLine(to:to)
                        context.stroke(leader,with:.color(tint(row).opacity(0.55)),style:StrokeStyle(lineWidth:0.8,lineCap:.round,lineJoin:.round))
                        context.fill(Path(ellipseIn:CGRect(x:from.x-2,y:from.y-2,width:4,height:4)),with:.color(tint(row)))
                    } }
                }.allowsHitTesting(false)
                if showDetails { ForEach(entries) { entry in
                    information(entry.detection).frame(width:entry.rect.width,height:entry.rect.height,alignment:.topLeading)
                        .position(x:entry.rect.midX,y:entry.rect.midY)
                }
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
        let confidence=row.plant.map{Double($0.score)} ?? row.carMatch?.confidence ?? Double(row.confidence)
        let score="Score \(Int(confidence*100))%"
        return VStack(alignment:.leading,spacing:3) {
            HStack(spacing:5) {
                Image(systemName:symbol(row));Text(category(row)).tracking(0.8);Spacer()
            }.font(.system(size:8,weight:.semibold,design:.monospaced)).foregroundStyle(tint(row))
            Text(primary(row)).font(.system(size:headset ? 13:14,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.white)
            HStack(spacing:7) {
                if let color=row.color { Text(color.capitalized) }
                if row.recalled68 { Text("VISTO ANTES") }
                Text(score)
            }.font(.system(size:10,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.67))
            if let record=row.registration { Text(record.hudText).font(.system(size:10,weight:.medium)).foregroundStyle(tint(row)).lineLimit(1) }
            else if row.isPlant { Text(row.plant.map{$0.genusOnly ? "Possível gênero · espécie em aberto":"Possível espécie · "+$0.taxon} ?? "Analisando folhas e botões").font(.system(size:9)).foregroundStyle(.white.opacity(0.72)) }
            else if row.isVehicle,row.carMatch == nil { Text("Veículo detectado · modelo em análise").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
            else if row.device != nil { Text("Modelo lido em texto visível").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
            else if row.carMatch != nil { Text("Identificação por aparência").font(.system(size:9)).foregroundStyle(.white.opacity(0.5)) }
        }.padding(.horizontal,10).padding(.vertical,8)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color(red:0.02,green:0.045,blue:0.055).opacity(0.88),in:RoundedRectangle(cornerRadius:9))
            .overlay(alignment:.leading) { RoundedRectangle(cornerRadius:1).fill(tint(row)).frame(width:2).padding(.vertical,12) }
            .overlay { RoundedRectangle(cornerRadius:9).stroke(.white.opacity(0.10),lineWidth:0.6) }
    }
}
