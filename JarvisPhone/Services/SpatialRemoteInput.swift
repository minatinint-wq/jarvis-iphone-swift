import SwiftUI
import GameController
import Vision
import SceneKit

enum SpatialSignHand:String,CaseIterable,Identifiable {
    case right,left
    var id:String { rawValue }
    var title:String { self == .right ? "Direita" : "Esquerda" }
    var chirality:VNChirality { self == .right ? .right : .left }
    func accepts(_ observed:VNChirality)->Bool { observed == chirality }
}

/// Device-independent pointer, with bounded time steps and release-only clicks.
/// No remote mouse button stays held on the PC after a disconnect.
struct SpatialRemotePointer {
    var position=CGPoint(x:0.5,y:0.5)
    private var held=Set<String>()
    static func axis(_ value:Double)->Double {
        guard value.isFinite,abs(value)>0.18 else { return 0 }
        return (value<0 ? -1:1)*min(1,(abs(value)-0.18)/0.82)
    }
    mutating func move(dx:Double,dy:Double) {
        guard dx.isFinite,dy.isFinite else { return }
        position=CGPoint(x:min(0.98,max(0.02,position.x+dx)),y:min(0.98,max(0.02,position.y+dy)))
    }
    mutating func step(x:Double,y:Double,dt:Double) {
        guard dt.isFinite,dt>0 else { return }
        let t=min(dt,0.05)*0.65
        move(dx:Self.axis(x)*t,dy:-Self.axis(y)*t)
    }
    mutating func button(_ id:String,pressed:Bool)->Bool {
        if pressed { held.insert(id);return false }
        return held.remove(id) != nil
    }
    mutating func cancel() { held.removeAll() }
}

/// Uses only input profiles actually exposed by iOS. A media-only VR remote
/// cannot be promoted to a mouse/gamepad by this adapter.
@MainActor final class SpatialRemoteInput:ObservableObject {
    enum Action { case click,menu,keyboard,recenter,scroll(Int) }
    @Published var enabled:Bool { didSet { defaults.set(enabled,forKey:"jarvis.remote.enabled");reconfigure() } }
    @Published var signHand:SpatialSignHand { didSet { defaults.set(signHand.rawValue,forKey:"jarvis.remote.signHand");onChange?() } }
    /// Off by default: many VR remotes expose only media keys as a keyboard, which
    /// must not switch the hands to one side without giving a usable pointer.
    @Published var keyboardPointer:Bool { didSet { defaults.set(keyboardPointer,forKey:"jarvis.remote.keyboardPointer");reconfigure() } }
    @Published private(set) var status="Aguardando controle reconhecido pelo iOS"
    @Published private(set) var connected=false
    var onAction:((Action,CGPoint)->Void)?
    var onChange:(()->Void)?
    private let defaults:UserDefaults
    private(set) var pointer=SpatialRemotePointer()
    private var observers:[NSObjectProtocol]=[]
    private var loop:Task<Void,Never>?
    private var running=false
    private var binding=0
    private var sticks=CGPoint.zero
    private var keyAxes:[String:Bool]=[:]
    private var mouse:GCMouse?
    private var pad:GCController?
    private var keyboard:GCKeyboard?
    private var cursor:SCNNode?
    var active:Bool { running && enabled && connected }
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        enabled=defaults.object(forKey:"jarvis.remote.enabled") as? Bool ?? true
        signHand=SpatialSignHand(rawValue:defaults.string(forKey:"jarvis.remote.signHand") ?? "right") ?? .right
        keyboardPointer=defaults.object(forKey:"jarvis.remote.keyboardPointer") as? Bool ?? false
    }
    /// Hybrid mode starts only with a profile that can move the cursor.
    /// A keyboard alone counts only when the user explicitly allows it.
    nonisolated static func pointerReady(mouse:Bool,gamepad:Bool,keyboard:Bool,keyboardPointer:Bool)->Bool {
        mouse || gamepad || (keyboard && keyboardPointer)
    }
    func start() {
        guard !running else { return };running=true
        let names:[Notification.Name]=[.GCMouseDidConnect,.GCMouseDidDisconnect,.GCControllerDidConnect,.GCControllerDidDisconnect,.GCKeyboardDidConnect,.GCKeyboardDidDisconnect]
        observers=names.map { name in NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.reconfigure() }
        } }
        reconfigure()
        loop=Task { [weak self] in
            var previous=ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(33))
                guard !Task.isCancelled,let self else { return }
                let now=ProcessInfo.processInfo.systemUptime
                self.tick(dt:now-previous);previous=now
            }
        }
    }
    func stop() {
        running=false;loop?.cancel();loop=nil
        observers.forEach(NotificationCenter.default.removeObserver);observers=[]
        unbind();connected=false;cursor?.isHidden=true;onChange?()
    }
    private func unbind() {
        binding+=1
        mouse?.mouseInput?.mouseMovedHandler=nil;mouse?.mouseInput?.leftButton.pressedChangedHandler=nil
        mouse?.mouseInput?.rightButton?.pressedChangedHandler=nil;mouse?.mouseInput?.middleButton?.pressedChangedHandler=nil
        mouse?.mouseInput?.scroll.valueChangedHandler=nil
        if let p=pad?.extendedGamepad {
            p.leftThumbstick.valueChangedHandler=nil;p.dpad.valueChangedHandler=nil;p.rightThumbstick.valueChangedHandler=nil
            p.dpad.up.pressedChangedHandler=nil;p.dpad.down.pressedChangedHandler=nil
            [p.buttonA,p.buttonB,p.buttonX,p.buttonY,p.leftShoulder,p.rightShoulder].forEach{$0.pressedChangedHandler=nil}
        }
        if let p=pad?.microGamepad { p.dpad.valueChangedHandler=nil;p.buttonA.pressedChangedHandler=nil;p.buttonX.pressedChangedHandler=nil }
        keyboard?.keyboardInput?.keyChangedHandler=nil
        mouse=nil;pad=nil;keyboard=nil;sticks = .zero;keyAxes=[:];pointer.cancel()
    }
    private func bind(_ button:GCControllerButtonInput?,id:String,action:Action) {
        let ticket=binding
        button?.pressedChangedHandler = { [weak self] _,_,pressed in
            Task { @MainActor in
                guard let self,self.binding==ticket else { return }
                self.button(id,pressed:pressed,action:action)
            }
        }
    }
    private func button(_ id:String,pressed:Bool,action:Action) {
        guard active else { return }
        if pointer.button(id,pressed:pressed) { onAction?(action,pointer.position) }
    }
    private func reconfigure() {
        unbind();connected=false
        guard running,enabled else { status="Controle desligado · gestos livres";onChange?();return }
        mouse=GCMouse.mice().first
        pad=GCController.controllers().first { $0.extendedGamepad != nil || $0.microGamepad != nil }
        keyboard=GCKeyboard.coalesced
        let ticket=binding
        if let p=mouse?.mouseInput {
            p.mouseMovedHandler = { [weak self] _,dx,dy in Task { @MainActor in
                guard let self,self.active,self.binding==ticket else { return };self.pointer.move(dx:Double(dx)/1000,dy:-Double(dy)/1000)
            } }
            bind(p.leftButton,id:"mouse-left",action:.click);bind(p.rightButton,id:"mouse-right",action:.menu)
            bind(p.middleButton,id:"mouse-middle",action:.keyboard)
            p.scroll.valueChangedHandler = { [weak self] _,_,y in Task { @MainActor in
                guard let self,self.active,self.binding==ticket,abs(y)>0.01 else { return };self.onAction?(.scroll(y>0 ? 1:-1),self.pointer.position)
            } }
        }
        if let p=pad?.extendedGamepad {
            p.leftThumbstick.valueChangedHandler = { [weak self] _,x,y in Task { @MainActor in
                guard let self,self.active,self.binding==ticket else { return };self.sticks=CGPoint(x:Double(x),y:Double(y))
            } }
            // D-pad scrolls; it never turns a vertical motion into a click.
            bind(p.dpad.up,id:"up",action:.scroll(1));bind(p.dpad.down,id:"down",action:.scroll(-1))
            bind(p.buttonA,id:"a",action:.click);bind(p.buttonB,id:"b",action:.menu)
            bind(p.buttonX,id:"x",action:.recenter);bind(p.buttonY,id:"y",action:.keyboard)
            bind(p.leftShoulder,id:"lb",action:.scroll(-1));bind(p.rightShoulder,id:"rb",action:.scroll(1))
        } else if let p=pad?.microGamepad {
            p.dpad.valueChangedHandler = { [weak self] _,x,y in Task { @MainActor in
                guard let self,self.active,self.binding==ticket else { return };self.sticks=CGPoint(x:Double(x),y:Double(y))
            } }
            bind(p.buttonA,id:"a",action:.click);bind(p.buttonX,id:"x",action:.menu)
        }
        keyboard?.keyboardInput?.keyChangedHandler = { [weak self] _,_,code,pressed in Task { @MainActor in
            guard let self,self.active,self.binding==ticket else { return }
            switch code {
            case .leftArrow:self.keyAxes["left"]=pressed
            case .rightArrow:self.keyAxes["right"]=pressed
            case .upArrow:self.keyAxes["up"]=pressed
            case .downArrow:self.keyAxes["down"]=pressed
            case .returnOrEnter:self.button("enter",pressed:pressed,action:.click)
            case .escape:self.button("escape",pressed:pressed,action:.menu)
            case .spacebar:self.button("space",pressed:pressed,action:.keyboard)
            case .pageUp:self.button("pageUp",pressed:pressed,action:.scroll(1))
            case .pageDown:self.button("pageDown",pressed:pressed,action:.scroll(-1))
            default:break
            }
        } }
        connected=Self.pointerReady(mouse:mouse != nil,gamepad:pad != nil,keyboard:keyboard != nil,keyboardPointer:keyboardPointer)
        let profiles=[mouse != nil ? "mouse":nil,pad?.extendedGamepad != nil ? "gamepad":pad != nil ? "microgamepad":nil,keyboard != nil ? "teclado":nil].compactMap{$0}
        if connected { status="Conectado: "+profiles.joined(separator:" + ") }
        else if keyboard != nil { status="Só teclado/mídia reconhecido · gestos livres. Se o controle enviar setas, ative “Teclado move o cursor”." }
        else { status="Nenhum mouse/teclado/gamepad reconhecido pelo iOS" }
        onChange?()
    }
    private func tick(dt:Double) {
        guard active else { return }
        let x=keyAxes["right"] == true ? 1.0:keyAxes["left"] == true ? -1.0:Double(sticks.x)
        let y=keyAxes["up"] == true ? 1.0:keyAxes["down"] == true ? -1.0:Double(sticks.y)
        pointer.step(x:x,y:y,dt:dt)
    }
    func render(in view:SCNView,enabled:Bool) {
        guard active,enabled,view.bounds.width>0,view.bounds.height>0,let camera=view.pointOfView else { cursor?.isHidden=true;return }
        if cursor == nil {
            let sphere=SCNSphere(radius:0.0035),material=SCNMaterial()
            material.diffuse.contents=UIColor.cyan;material.lightingModel = .constant
            material.readsFromDepthBuffer=false;material.writesToDepthBuffer=false;sphere.materials=[material]
            let node=SCNNode(geometry:sphere);node.name="remote-pointer";node.renderingOrder=1000;node.categoryBitMask=1
            view.scene?.rootNode.addChildNode(node);cursor=node
        }
        let p=view.unprojectPoint(SCNVector3(Float(pointer.position.x*view.bounds.width),Float(pointer.position.y*view.bounds.height),0.5))
        let origin=camera.simdWorldPosition,direction=simd_normalize(SIMD3(p.x,p.y,p.z)-origin)
        cursor?.simdWorldPosition=origin+direction*0.45;cursor?.isHidden=false
    }
}

struct SpatialRemoteControls:View {
    @ObservedObject var remote:SpatialRemoteInput
    var body:some View {
        DisclosureGroup("Controle Bluetooth + sinais") {
            VStack(alignment:.leading,spacing:8) {
                Toggle("Usar controle no espaço AR",isOn:$remote.enabled)
                Toggle("Teclado move o cursor",isOn:$remote.keyboardPointer)
                Picker("Mão dos sinais",selection:$remote.signHand) {
                    ForEach(SpatialSignHand.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Text(remote.status).foregroundStyle(.cyan)
                Text("Sinais na mão escolhida; controle na outra. Mouse: mover, botão esquerdo selecionar, roda rolar, direito menu. Gamepad: analógico mover, A selecionar, B menu, X centralizar, Y teclado; direcional/ombros rolam. Teclado: setas, Enter, Esc, Espaço e Page Up/Down. Os cliques acontecem ao soltar.")
                Text("Pareie em Ajustes → Bluetooth. A compatibilidade depende do perfil que o iOS reconhecer; controles só de mídia podem não fornecer ponteiro.").foregroundStyle(.secondary)
            }.font(.caption).padding(.top,8)
        }
    }
}
