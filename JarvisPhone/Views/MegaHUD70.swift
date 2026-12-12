import SwiftUI

@MainActor struct MegaConfigHost70:View {
    @Bindable var kit:MegaKitService70
    var body:some View {Color.clear.frame(width:0,height:0).sheet(isPresented:$kit.configuration){MegaSettings70()}}
}

@MainActor struct MegaHUD70:View {
    @Bindable var kit:MegaKitService70
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) {timeline in content(at:timeline.date)}
    }
    @ViewBuilder
    private func content(at now:Date)->some View {
        if kit.conjuring71 {
            JutsuFeedbackHUD73(state:kit.jutsuHUD73)
        } else {
        VStack(alignment:.leading,spacing:5) {
            if let power=kit.currentPower {
                Label(power.title,systemImage:"sparkles").font(.system(size:11,weight:.semibold))
                Text(kit.conjuring71 ? "Duas mãos · sequência de selos · duas palmas conjuram":"Pinça carrega · solte para lançar · “mão livre” desarma").font(.system(size:9)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
            }
            if kit.conjuring71 && kit.currentPower==nil {Label("Modo Jutsu · mostre as duas mãos",systemImage:"hands.sparkles").font(.system(size:10)).lineLimit(2)}
            if kit.busy || now.timeIntervalSince(kit.changed)<12 {
                HStack(spacing:6) {
                    if kit.busy {ProgressView().controlSize(.mini).tint(.cyan)}
                    Text(kit.title).font(.system(size:11,weight:.semibold))
                }
                Text(kit.status).font(.system(size:10)).lineLimit(6)
                Text(kit.source).font(.system(size:8,design:.monospaced)).foregroundStyle(.cyan.opacity(0.8)).lineLimit(2)
            }
        }
        .foregroundStyle(.white).padding(9).frame(maxWidth:260,alignment:.leading)
        .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:12))
        .opacity(kit.conjuring71 || kit.currentPower != nil || kit.busy || now.timeIntervalSince(kit.changed)<12 ? 1:0)
        .allowsHitTesting(false)
        }
    }
}

/// The same small non-interactive badge is composed in each existing VR eye.
@MainActor struct JutsuFeedbackHUD71:View {
    let state:JutsuHUD71
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Image(systemName:state.phase == .prepared ? "checkmark.circle":"hands.sparkles").foregroundStyle(.cyan)
                Text(state.sealText ?? "Modo Jutsu").font(.system(size:11,weight:.semibold)).lineLimit(1)
                Spacer(minLength:4)
                Text(state.progressText).font(.system(size:9,weight:.medium,design:.monospaced)).foregroundStyle(.cyan)
            }
            if !state.sequenceText.isEmpty {Text(state.sequenceText).font(.system(size:9)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)}
            if let power=state.powerText {Text(power).font(.system(size:11,weight:.semibold)).foregroundStyle(.cyan).lineLimit(2)}
            Text(state.guidance).font(.system(size:9)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
        }
        .foregroundStyle(.white).padding(9).frame(maxWidth:230,alignment:.leading)
        .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
        .allowsHitTesting(false)
        .accessibilityElement(children:.combine)
    }
}

@MainActor struct JutsuFeedbackHUD73:View {
    let state:JutsuHUD73
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Image(systemName:state.phase == .prepared ? "checkmark.circle":"hands.sparkles").foregroundStyle(.cyan)
                Text(state.sealText).font(.system(size:11,weight:.semibold)).lineLimit(1)
                Spacer(minLength:4)
                Text(state.progressText).font(.system(size:9,weight:.medium,design:.monospaced)).foregroundStyle(.cyan)
            }
            if !state.sequenceText.isEmpty {Text(state.sequenceText).font(.system(size:9)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)}
            if let power=state.powerText {Text(power).font(.system(size:11,weight:.semibold)).foregroundStyle(.cyan).lineLimit(2)}
            Text(state.guidance).font(.system(size:9)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
        }
        .foregroundStyle(.white).padding(9).frame(maxWidth:230,alignment:.leading)
        .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
        .allowsHitTesting(false).accessibilityElement(children:.combine)
    }
}

@MainActor struct MegaSettings70:View {
    @Environment(\.dismiss) private var dismiss
    @State private var nasa=""
    @State private var ocm=""
    @State private var wled=""
    @State private var home=""
    @State private var token=""
    @State private var message=""
    var body:some View {
        NavigationStack {
            Form {
                Section("APIs opcionais") {
                    SecureField("Chave gratuita NASA",text:$nasa)
                    SecureField("Chave gratuita Open Charge Map",text:$ocm)
                    Text("Atividade solar usa o DONKI/CCMC público, sem chave. A chave NASA é opcional para a rota de compatibilidade. Carregadores exigem sua chave gratuita Open Charge Map.").font(.caption)
                }
                Section("Sua rede local") {
                    TextField("WLED: http://192.168.15.20",text:$wled).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Home Assistant: http://homeassistant.local:8123",text:$home).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Token pessoal Home Assistant",text:$token)
                    Text("Os tokens ficam no Chaves deste iPhone. O kit não ativa sincronização de iluminação com o PC. Cada ação física pede confirmação.").font(.caption)
                }
                Section("Hardware e permissões") {
                    Text("Música: catálogo Apple requer ShazamKit habilitado na assinatura. Sons cadastrados usam o catálogo local. UWB requer outro aparelho participante; gestos da cabeça requerem fone compatível.").font(.caption)
                    Text("Acesso às APIs consulta apenas o necessário: texto pesquisado e localização aproximada quando o recurso depende da região. Áudio musical usa assinatura Shazam; não envia o scan da casa.").font(.caption)
                }
                if !message.isEmpty {Text(message).foregroundStyle(.orange)}
                Button("Salvar configuração") {save()}
            }
            .navigationTitle("Configuração do Mega Kit")
            .toolbar {ToolbarItem(placement:.cancellationAction){Button("Fechar"){dismiss()}}}
            .onAppear {nasa=MegaSecrets70.read("nasa");ocm=MegaSecrets70.read("ocm");wled=MegaSecrets70.read("wled");home=MegaSecrets70.read("home");token=MegaSecrets70.read("homeToken")}
        }
    }
    private func save() {
        for raw in [wled,home] where !raw.isEmpty {
            guard MegaNetwork70.localBase(raw) != nil else{message="Use um endereço HTTP/HTTPS válido da sua rede local, sem senha na URL.";return}
        }
        guard [nasa,ocm,token].allSatisfy({$0.count<=2048 && !$0.contains("\n") && !$0.contains("\r")}) else{message="Confira os campos das credenciais.";return}
        do {for (key,value) in [("nasa",nasa),("ocm",ocm),("wled",wled),("home",home),("homeToken",token)] {try MegaSecrets70.save(value.trimmingCharacters(in:.whitespacesAndNewlines),key)};dismiss()}
        catch {message=error.localizedDescription}
    }
}
