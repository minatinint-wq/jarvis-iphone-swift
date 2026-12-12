import Foundation

enum SpatialModule: String, CaseIterable {
    case dashboard, spotify, youtube, browser, commands, phone, home, camera, creation, scenes, instruments, libras, translation, personal, network, system, notebook, apps, walls, megakit
    /// Keep the old route readable in saved maps, but show a single workspace.
    var canonical: Self { self == .walls ? .scenes : self }
    static var navigationCases: [Self] { allCases.filter { $0 != .walls } }
    var title: String {
        switch self {
        case .megakit:return "Mega Kit · poderes e mundo"
        case .network: return "Rede e conexões"
        case .system: return "Sistema e foco"
        case .notebook: return "Notas e lembretes"
        case .apps: return "Carteira e apps"
        case .walls: return "Cenário 3D"
        case .dashboard: return "Central JARVIS"
        case .youtube: return "YouTube"
        case .browser: return "Navegador"
        case .commands: return "Comandos"
        case .spotify: return "Spotify"
        case .phone: return "Controles do iPhone"
        case .home: return "Casa · Tuya"
        case .camera: return "Visão e câmera"
        case .creation: return "Criação"
        case .scenes: return "Cenário 3D"
        case .instruments: return "Instrumentos"
        case .libras: return "Libras"
        case .translation: return "Tradução"
        case .personal: return "Meu dia"
        }
    }
    var symbol: String {
        switch self {
        case .megakit:return "sparkles"
        case .network: return "wifi"
        case .system: return "switch.2"
        case .notebook: return "note.text"
        case .apps: return "wallet.pass"
        case .walls: return "ruler"
        case .dashboard:return "square.grid.2x2"
        case .youtube:return "play.rectangle.fill"
        case .browser:return "globe"
        case .commands:return "waveform"
        case .spotify:return "music.note.list"
        case .phone:return "slider.horizontal.3"
        case .home:return "house"
        case .camera:return "camera.viewfinder"
        case .creation:return "paintbrush.pointed"
        case .scenes:return "cube.transparent"
        case .instruments:return "guitars"
        case .libras:return "hands.sparkles"
        case .translation:return "character.bubble"
        case .personal:return "sun.max"
        }
    }
    static func opening(_ text: String) -> SpatialModule? {
        let s=PhoneIntentPhrases.normalized(text)
        guard s.range(of:#"\b(nao|nunca|nem|se|disse|explique)\b"#,options:.regularExpression)==nil else { return nil }
        guard let range=s.range(of:#"^(?:abre|abra|abrir|mostra|mostre|mostrar|exibe|exiba|exibir|acessa|acesse|acessar|entra|entre|entrar)(?: (?:o|a|os|as|no|na|nos|nas|meu|minha|minhas|meus))* "#,options:.regularExpression) else { return nil }
        var subject=String(s[range.upperBound...])
        subject=subject.replacingOccurrences(of:#"^(?:modulo|painel|interface|controles?)(?: de| do| da)? "#,with:"",options:.regularExpression)
        subject=subject.replacingOccurrences(of:#" (?:em ar|em realidade aumentada|em realidade virtual|do jarvis|espacial)$"#,with:"",options:.regularExpression)
        let aliases: [SpatialModule:[String]] = [
            .megakit:["mega kit","megakit","poderes","kit de poderes"],
            .network:["rede","conexoes","rede e conexoes","wi fi","wifi","bluetooth"],.system:["sistema","foco","sistema e foco"],
            .notebook:["notas","lembretes","notas e lembretes"],.apps:["apps","aplicativos","carteira e apps"],.walls:["medidas","pintura","medir e pintar"],
            .dashboard:["painel","central","menu","interface","modulos","funcoes","painel principal"],
            .youtube:["youtube","you tube"],.browser:["navegador","internet"],.commands:["comandos","comandos de voz"],
            .spotify:["spotify","musica","musicas","playlists"],
            .phone:["controles","controle","iphone","celular","telefone","controles do iphone"],
            .home:["casa","tuya","casa inteligente","luzes","lampadas","dispositivos"],
            .camera:["camera","visao","visao artificial"],.creation:["criacao","desenho","imagens"],
            .scenes:["cenarios","cenario","cenario 3d","cenarios 3d","espaco ar","ambientes","objetos 3d"],.instruments:["instrumentos","harpa","guitarra","violao"],
            .libras:["libras"],.translation:["traducao","tradutor"],.personal:["dia","meu dia","agenda","email","e mail","resumo"]]
        return aliases.first(where:{$0.value.contains(subject)})?.key.canonical
    }
}

struct SpatialDirectoryEntry: Identifiable {
    let module: SpatialModule
    let title: String
    let index: Int?
    var category: String? = nil
    var id: String { [module.rawValue, category, index.map(String.init)].compactMap { $0 }.joined(separator: "/") }
    var page: Int { (index ?? 0) / 4 }
}

enum SpatialSheet: String, Identifiable {
    case directory, note, notes, reminder
    var id: Self { self }
}

enum SpatialPanelAction {
    case catalogCategory(String?)
    case systemAction(PhoneAction), editor(SpatialSheet), instrument(StudioInstrument), wall(WallARCommand)
    case hideInterface, radialToggle, radialPage(Int), showInterface
    case switchOutput, activateSpotify, model(String), module(SpatialModule), command(String), studio(String), scene(SpatialTheme), spotify(String,String?), playlist(String,String), track(String,String), library, playSelection, page(Int), cardsPage(Int), dragHandle, refresh, reposition, close
}
