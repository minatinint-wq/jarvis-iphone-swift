import SwiftUI
import ARKit
import SceneKit
import AVFoundation
import WebKit
import CoreLocation
import UniformTypeIdentifiers

struct WallARRequest: Equatable {
    let id = UUID()
    let command: WallARCommand
}

enum WallMaterials {
    private static var images: [String: UIImage] = [:]
    static func effect(_ style:String)->SCNMaterial {
        let m=make(.white)
        if let swatch = CameraSwatch(style:style) {
            m.multiply.contents = UIColor.white
            m.diffuse.contents = swatch.uiColor
            return m
        }
        guard style=="brick" else { return m }
        m.multiply.contents=UIColor.white
        for (prop,key) in [(m.diffuse,"Color"),(m.normal,"NormalGL"),(m.roughness,"Roughness")] {
            let name="RoomFX_brick_"+key
            if images[name]==nil,let path=Bundle.main.path(forResource:name,ofType:"jpg") { images[name]=UIImage(contentsOfFile:path) }
            prop.contents=images[name];prop.contentsTransform=SCNMatrix4MakeScale(1/0.75,1/0.75,1)
        }
        m.normal.intensity=0.5;return m
    }
    static func make(_ finish: WallFinish) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        material.metalness.contents = 0.0
        let (r,g,b) = finish.rgb
        material.multiply.contents = UIColor(red:r, green:g, blue:b, alpha:1)
        for (property, channel) in [(material.diffuse,"Color"),(material.normal,"NormalGL"),(material.roughness,"Roughness")] {
            let name = "AR_\(finish.texture)_\(channel)"
            if images[name] == nil, let path = Bundle.main.path(forResource:name, ofType:"jpg") {
                images[name] = UIImage(contentsOfFile:path)
            }
            property.contents = images[name]
            property.wrapS = .repeat; property.wrapT = .repeat
            property.minificationFilter = .linear; property.magnificationFilter = .linear
            property.mipFilter = .linear; property.maxAnisotropy = 8
            property.contentsTransform = SCNMatrix4MakeScale(1 / finish.tileMeters, 1 / finish.tileMeters, 1)
        }
        material.normal.intensity = finish == .wood ? 0.3 : 0.18
        return material
    }
}

enum WallMeasureMode { case none, outline, opening }

/// Owns one live ARSession. Painted geometry has its own world anchor and frozen
/// metric UVs, so plane refinement cannot stretch the texture or move its edges.
@MainActor final class WallARController: NSObject, ObservableObject, ARSessionDelegate, ARCoachingOverlayViewDelegate {
    @Published var localizationTimedOut=false
    @Published var recoveryBusy=false
    @Published var savedMaps:[URL]=[]
    @Published var lensLabel="1×"
    @Published var scanning=false
    @Published var headset=false
    @Published var headsetStatus="Preparando visor"
    private var dualScale=SpatialDualPinchScale()
    private var dualScaleTarget:String?
    private var touchScaleTarget:String?
    private let mapLocation=LocationService(accuracy:kCLLocationAccuracyNearestTenMeters)
    private var locationTask:Task<Void,Never>?
    private var desktopResume=SpatialDesktopResumeIntent()
    private var desktopResumeScale:Float=0.7
    private(set) var videoRunning=false
    var onHeadsetFrame:((ARFrame)->Void)?
    var onHeadsetCamera72:((ARFrame)->Void)?
    private let visualSeals73=VisualSealDetector73()
    private var interactionReady=false
    private var poseStability=SpatialPoseStability()
    private var activeVideoFormat: ARConfiguration.VideoFormat?
    private var frameLink:CADisplayLink?
    private var frameInput=SpatialFrameGate()
    private var scanTask:Task<Void,Never>?
    private var prefersUltraWide=false
    private lazy var nearFieldOcclusion=SpatialNearFieldOcclusion(scene:view.scene)
    private var recoveryTimer:Task<Void,Never>?
    private var recoveryDelay:Duration = .seconds(20)
    private var pendingMapReset=false
    private let reference68=RoomReference68()
    private var referenceApplying68=false
    private var referenceTask68:Task<Void,Never>?
    private var referenceEpoch68=UUID()

    private let coaching=ARCoachingOverlayView()
    @Published var measureMode = WallMeasureMode.none
    @Published var pointsCount = 0
    @Published var openingsCount = 0
    @Published var approved = false
    @Published var measuredArea: Float = 0
    @Published var measurement = ""
    var outline: [SIMD2<Float>] = []
    var draft: [SIMD2<Float>] = []
    var openings: [WallOpening] = []
    var markers = SCNNode()
    var automaticOpenings: [WallOpening] = []
    var paintRevision = 0
    var depthEvidence = WallDepthEvidence()
    var lastDepthUpdate: TimeInterval = 0
    var depthPending = false
    var spatial: SpatialWorld!
    var panel: SpatialPanel!
    var desktop: SpatialDesktop!
    var roomWall:ScannedRoomWall!
    var liveWall:LiveWallEffect!
    var portal:SpatialWallPortal!
    private var powers70:PowerScene70!
    private var megaMenuSignature70=""
    private var bodyNode70:SCNNode?
    private var savedMapSuspended=false
    private var portalRequested=false
    @Published var roomSetupPresented=false
    private var fistMenu=SpatialFistMenuGesture()
    private var palmMenu=SpatialPalmMenuGesture()
    @Published var status = "Ambiente fixo. Escaneie somente para ler uma nova superfície."
    @Published var selected = false
    @Published var finish = WallFinish.white
    @Published var tracking = false
    @Published var comparing = false
    @Published var prepared = false
    @Published var fatal = false
    @Published var metrics = "Preparando câmera"
    @Published var notice = ""
    let view = ARSCNView(frame:.zero, options:[SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    var planes: [UUID:ARPlaneAnchor] = [:]
    var painted: SCNNode?
    var worldAnchor: ARAnchor?
    private var history: [WallFinish] = []
    private var occluders: [UUID:SCNNode] = [:]
    private var meshUpdated: [UUID:TimeInterval] = [:]
    let meshQueue = DispatchQueue(label:"jarvis.wall.occlusion",qos:.utility)
    private var pendingMeshes: Set<UUID> = []
    var materials: [WallFinish:SCNMaterial] = [:]
    private var gate = WallTrackingGate()
    var foreground = true
    private(set) var started = false
    private var initialMap: ARWorldMap?
    private var mapStarted = false
    var stopped = false
    private var lastMetric: TimeInterval = 0
    private var cameraFrames = 0
    private var stableLight: CGFloat = 350
    private let light = SCNLight()
    private var performance = WallRenderMeter()
    private var lastFeedback: TimeInterval = 0
    var onFeedback: ((String) -> Void)?
    var webWindowVisible = false
    var hands:SpatialHands!
    let realLife=RealLifeEngine()
    let remote=SpatialRemoteInput()
    var forestGame:RoomForestGame!
    private lazy var roomVoxel = RoomVoxelScene(view: view)
    @Published private(set) var voxelRequested = false
    @Published private(set) var voxelStatus = ""
    private var gameRequested=false
    private var forestWanted=false
    var environmentRequested:Bool { voxelRequested || forestWanted || gameRequested || portalGunArmed || portalRequested }
    private var entryReadiness=SpatialEntryReadiness()
    private var entryScanFinished=false
    private var portalGunArmed=false
    private var portalTrigger=SpatialPortalTrigger()
    private var roomRegistering=false
    private var roomAlignmentInProgress=false
    private var roomRegistrationID=UUID()
    private var roomRecovery=SpatialRoomRecoveryCycle()
    private var projectionContinuity=SpatialProjectionContinuity()
    private var explicitEnvironmentSelection:Bool?
    private var desiredCyberpunk:Bool?
    private var roomMeshes:[UUID:ARMeshAnchor]=[:]
    private var roomMeshRevision74=0
    private func seedRoomMeshes74(_ frame:ARFrame?) {
        roomMeshes.removeAll();roomMeshRevision74 &+= 1
        guard let frame else{return}
        let camera=SIMD3(frame.camera.transform.columns.3.x,frame.camera.transform.columns.3.y,frame.camera.transform.columns.3.z)
        let meshes=frame.anchors.compactMap{$0 as? ARMeshAnchor}.sorted {
            let a=$0.transform.columns.3,b=$1.transform.columns.3
            return simd_distance(SIMD3(a.x,a.y,a.z),camera)<simd_distance(SIMD3(b.x,b.y,b.z),camera)
        }
        roomMeshes=Dictionary(uniqueKeysWithValues:meshes.prefix(64).map{($0.identifier,$0)})
    }
    private var registrationRestarted=false
    var hasRoomVoxelSelection: Bool { roomVoxel.hasSelection }

    func importRoomVoxelSelection(_ url: URL) {
        guard roomWall.sourceCapture() != nil, let digest = roomWall.manifest?.sourceSHA256 else {
            notice = "Abra o quarto neste iPhone para carregar a referência local."
            return
        }
        do {
            try roomVoxel.importSelection(url, sourceSHA256: digest)
            if voxelRequested { stopRoomVoxel(refresh: false) }
            if foreground { toggleRoomVoxel() }
            notice = "Seleção do PC salva. Abra Quarto Voxel pelo ícone de cubo."
        } catch {
            notice = "Selecione o JSON exportado pelo editor deste quarto."
        }
    }

    func toggleRoomVoxel() {
        if voxelRequested {
            stopRoomVoxel()
            return
        }
        guard started, foreground, !stopped, !fatal, !headset, !recoveryBusy else { return }
        guard roomWall.sourceCapture() != nil, let digest = roomWall.manifest?.sourceSHA256,
              roomVoxel.start(sourceSHA256: digest) else {
            notice = "Importe uma seleção do editor do PC para este mapa."
            return
        }
        panel.close(recordChange: false)
        desktop.close(recordChange: false)
        portal.clear(recordChange: false)
        portalRequested = false
        portalGunArmed = false
        forestGame.stop()
        gameRequested = false
        if forestWanted || roomWall.forestActive || roomWall.kitchenActive {
            setRoomForest(false, announce: false)
        }
        cancelCreation()
        cancelColorTransfer(refresh: false)
        liveWall.clear()
        realLife.mega70.stop()
        realLife.setMode(.vision)
        spatial.placing = false
        spatial.stopMoving()
        roomVoxel.onStatus = { [weak self] in self?.voxelStatus = $0 }
        voxelRequested = true
        if roomWall.aligned {
            voxelStatus = "Aponte para o piso. Toque em uma superfície livre para colocar o robô."
            run()
        } else {
            voxelStatus = "Mostre o piso e um canto com móvel para alinhar os blocos."
            if !roomRecovery.active { beginForestRegistration(force: roomRecovery.exhausted) }
        }
    }

    func stopRoomVoxel(refresh: Bool = true) {
        guard voxelRequested else { return }
        voxelRequested = false
        voxelStatus = ""
        roomVoxel.stop()
        occluders.values.forEach { $0.removeFromParentNode() }
        occluders.removeAll()
        meshUpdated.removeAll()
        if refresh {
            if roomRecovery.active { cancelRoomRecovery() }
            else { run() }
        }
    }

    private func setRoomForest(_ value:Bool,announce:Bool=true) {
        if value { stopRoomVoxel(refresh: false) }
        explicitEnvironmentSelection=value
        if !value { cancelRoomRecovery() }
        _=roomWall.setKitchen(false)
        forestWanted=value;hands?.setSkeletonVisible(value || !panel.immersive)
        if value,(!roomWall.aligned || !projectionContinuity.localizedOnce) { beginForestRegistration();return }
        guard roomWall.forestActive != value else { return }
        if roomWall.setForest(value) {
            panel.setRoomConsoleEnabled(value)
            if value,roomWall.cyberpunkSelected,!panel.visible,let pose=roomWall.cyberConsolePose { panel.openRoomConsole(at:pose,tracking:interactionReady) }
            if announce { feedback(value ? (roomWall.cyberpunkSelected ? "Quarto cyberpunk ativado. Ao passar pela porta, entra a cozinha orbital; ao voltar, retorna o quarto." : "Seu quarto está tomado pela floresta. Piso, paredes e móveis continuam nas posições capturadas.") : "De volta ao ambiente real.") }
            spatial.markDirty();spatial.saveMap(force:true)
        }
    }
    private func armDoorPortal() {
        spatial.placing=false;portalGunArmed=true;portalTrigger.reset();forestGame.pause(true);endManualWallInput();panel.close();registrationRestarted=false
        if !roomWall.aligned { beginForestRegistration();return }
        if roomWall.cyberpunkSelected,let door=roomWall.cyberDoorway { _=portal.placeDoorway(door);portalGunArmed=false;return }
        if !scanning { toggleScan() } else { run() }
        feedback("Mostre a porta. Faça uma arma com indicador estendido e os outros três dedos dobrados. Segure o polegar levantado e abaixe para disparar.")
    }
    func cancelRoomRecovery() {
        guard roomRecovery.active || roomRegistering || roomAlignmentInProgress else { return }
        roomRecovery.cancel();roomRegistrationID=UUID();scanTask?.cancel();scanTask=nil
        roomRegistering=false;roomAlignmentInProgress=false;roomMeshes=[:];scanning=false;run()
    }
    func resumeRoomRecoveryIfNeeded() {
        guard realLife.mode == .vision,environmentRequested,!roomWall.aligned,!roomRecovery.active,!roomRecovery.exhausted else { return }
        beginForestRegistration()
    }
    private func beginForestRegistration(force:Bool=false) {
        guard started,foreground,!stopped,!recoveryBusy,!fatal else { return }
        guard roomWall.sourceCapture() != nil else { feedback(roomWall.status);return }
        guard force || !roomRecovery.exhausted else {
            feedback("Leitura pausada. Diga recalibrar para tentar novamente; seu mapa foi preservado.");return
        }
        scanTask?.cancel();liveWall.cancel();roomWall.cancelPaint();seedRoomMeshes74(view.session.currentFrame);roomRegistrationID=UUID();roomAlignmentInProgress=false
        let registrationID=roomRegistrationID
        roomRecovery.start()
        feedback("Vou aproveitar as referências da sessão e tentar o encaixe assim que houver dados. Mostre o piso, um canto e um móvel.")
        scanTask=Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.roomRegistrationID==registrationID {
                    self.roomRecovery.cancel();self.roomRegistering=false;self.roomAlignmentInProgress=false;self.scanning=false;self.scanTask=nil
                    if !self.recoveryBusy { self.run() } else { self.updateRecognitionPriority() }
                }
            }
            var acquisition=RoomAcquisition74()
            while !Task.isCancelled,self.foreground,!self.stopped,self.roomRegistrationID==registrationID,
                  let attempt=self.roomRecovery.nextAttempt() {
                if attempt>1 {self.seedRoomMeshes74(self.view.session.currentFrame)}
                acquisition.nextWindow()
                if !self.roomRegistering {self.roomRegistering=true;self.scanning=true;self.run()}
                self.status="Reconhecendo o quarto · leitura \(attempt)/3 · piso e um canto com móvel."
                let began=ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled,self.foreground,!self.stopped,self.roomRegistrationID==registrationID {
                    if RoomAcquisition74.canReuse(aligned:self.roomWall.aligned,localized:self.projectionContinuity.localizedOnce,stable:self.interactionReady,forced:force) {
                        self.roomRecovery.matched();if self.forestWanted {self.setRoomForest(true)};return
                    }
                    let elapsed=ProcessInfo.processInfo.systemUptime-began,frame=self.view.session.currentFrame
                    let cameraNormal:Bool
                    if case .normal?=frame?.camera.trackingState {cameraNormal=true} else{cameraNormal=false}
                    if acquisition.shouldProbe(elapsed:elapsed,revision:self.roomMeshRevision74,stable:cameraNormal) {
                        let meshes=Array(self.roomMeshes.values),planes=Array(self.planes.values)
                        let capture=await Task.detached(priority:.utility) {RoomForestScene.live(meshes:meshes,planes:planes)}.value
                        guard !Task.isCancelled,self.roomRegistrationID==registrationID else{return}
                        if let capture,capture.points.count>=100,capture.walls.count>=2 {
                            self.roomAlignmentInProgress=true;self.updateRecognitionPriority()
                            self.status="Conferindo piso, cantos e móveis · tentativa \(attempt)/3."
                            let matched=await self.roomWall.registerAutomatically(capture)
                            guard !Task.isCancelled,self.roomRegistrationID==registrationID else{return}
                            self.roomAlignmentInProgress=false
                            if matched {
                                self.roomRecovery.matched();self.spatial.approveLiveMapReplacement();self.spatial.markDirty();self.spatial.saveMap(force:true);return
                            }
                            self.status="Ainda há mais de um encaixe possível. Mostre o encontro de duas paredes e um móvel fixo."
                        } else {
                            self.status=capture == nil ? "Preciso ver um trecho do piso e a base das paredes." : "Preciso de duas paredes formando um canto e um móvel fixo."
                        }
                    }
                    if elapsed>=8 {break}
                    do {try await Task.sleep(for:.milliseconds(500))} catch{return}
                }
                guard !Task.isCancelled,self.roomRegistrationID==registrationID else { return }
                if let frame=self.view.session.currentFrame,case .limited(.relocalizing)=frame.camera.trackingState,
                   self.projectionContinuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:self.initialMap != nil,suspended:self.savedMapSuspended) {
                    self.releaseUnlocalizedMap();return
                }
                // Keep the accumulated anchors in this coordinate frame. A new
                // observation window must not discard the last eight seconds.
                self.roomAlignmentInProgress=false;self.updateRecognitionPriority()
                if attempt<SpatialRoomRecoveryCycle.maximumAttempts {
                    self.status="Ampliando as referências · \(self.roomMeshes.count) trechos de geometria · próxima leitura \(attempt+1)/3."
                    do { try await Task.sleep(for:.seconds(2)) } catch { return }
                }
            }
            if !Task.isCancelled,self.roomRegistrationID==registrationID,self.roomRecovery.exhausted {
                self.localizationTimedOut=true
                self.feedback("Não confirmei o encaixe após três leituras. Parei a busca; câmera e comandos continuam disponíveis. Seu mapa foi preservado. Diga recalibrar para tentar novamente.")
            }
        }
    }
    @Published var handStatus="Mostre a mão à câmera traseira."
    private var palmRecall=SpatialPalmRecall()
    private var lastWindow="panel"

    override init() {
        super.init()
        view.scene = SCNScene()
        panel=SpatialPanel(view:view)
        spatial = SpatialWorld(view:view)
        desktop=SpatialDesktop(view:view)
        roomWall=ScannedRoomWall(view:view)
        forestGame=RoomForestGame(view:view);forestGame.onFeedback = { [weak self] in self?.feedback($0) }
        portal=SpatialWallPortal(view:view)
        bindMega70()
        portal.onChange = { [weak self] in self?.spatial.markDirty() }
        portal.onFeedback = { [weak self] in self?.feedback($0) }
        portal.roomPose = { [weak self] in self?.roomWall.pose }
        portal.roomPreview = { [weak self] wall in guard let self,self.roomWall.aligned else { return nil };return self.roomWall.forestPreview(excludingWall:wall) }
        portal.mappedWallID = { [weak self] point in self?.roomWall.wallID(at:point) }
        portal.onDoorwayReady = { [weak self] opening in self?.roomWall.setDoorway(opening) }
        portal.forestVisible = { [weak self] in self?.roomWall.forestActive ?? false }
        portal.onCross = { [weak self] entered in
            guard let self else { return }
            self.setRoomForest(entered,announce:false)
            if self.roomWall.cyberpunkSelected {
                if !entered {
                    if self.roomWall.setKitchen(true) { self.feedback("Cozinha orbital ativada.") }
                    else { self.feedback("A cozinha precisa do piso correspondente no mapa alinhado.") }
                } else { self.feedback("De volta ao quarto cyberpunk.") }
                self.spatial.markDirty();self.spatial.saveMap(force:true)
            }
        }
        reference68.onStatus = { [weak self] text in self?.notice=text;self?.feedback(text) }
        spatial.portalSnapshot = { [weak self] in self?.portal.snapshot() }
        liveWall=LiveWallEffect(view:view)
        liveWall.onFeedback = { [weak self] in self?.feedback($0) }
        spatial.scannedRoomSnapshot = { [weak self] in self?.roomWall.snapshot() }
        roomWall.onChange = { [weak self] in self?.spatial.markDirty() }
        roomWall.onRegistered = { [weak self] in
            guard let self else { return }
            _=self.projectionContinuity.update(localized:true)
            self.scanTask?.cancel();self.scanTask=nil;self.scanning=false;self.run()
            self.portal.rebindRoom()
            if self.voxelRequested {
                self.voxelStatus = "Quarto alinhado. Toque em uma superfície livre para colocar o robô."
            }
            else if self.forestWanted { self.setRoomForest(true);if self.roomWall.cyberpunkSelected,let door=self.roomWall.cyberDoorway { _=self.portal.placeDoorway(door) };if self.gameRequested { self.forestGame.start(room:self.roomWall);self.run() } }
            else if self.portalGunArmed { self.notice="Quarto reconhecido. Mire na porta, levante e abaixe o polegar para disparar.";self.run();self.feedback(self.notice) }
            else { self.notice="Captura da casa reconhecida. Escolha um objeto ou efeito." }
        }
        spatial.panelSnapshot = { [weak self] in self?.panel.snapshot() }
        spatial.desktopSnapshot = { [weak self] in self?.desktop.snapshot() }
        spatial.canSaveWindows = { [weak self] in
            guard let self else { return false }
            return !self.panel.isDragging && !self.desktop.isDragging
        }
        realLife.applyExistingMaterial67 = { [weak self] ready,target in
            guard let self,target == .wall,self.interactionReady else {return false}
            if let node=self.painted?.childNodes.first,let geometry=node.geometry {
                self.measuredMaterial67=ready
                let applied=ready.apply(to:node)
                if applied {self.panel.close()}
                return applied
            }
            let applied=self.liveWall.applyMaterial67(ready)
            if applied {self.panel.close()}
            return applied
        }
        realLife.removeExistingMaterial67 = { [weak self] target in
            guard let self,target == .wall else {return}
            self.painted?.childNodes.first?.geometry?.materials=[WallMaterials.make(self.finish)]
            self.measuredMaterial67=nil;self.liveWall.removeMaterial67()
        }
        realLife.closeProjectedMenu67 = { [weak self] in self?.panel.close() }
        panel.sceneActions = { [weak self] in
            guard let self else { return [] }
            var rows:[(String,String,SpatialPanelAction)]=[]
            if self.realLife.materials67.isPresented {
                rows += self.realLife.materials67.results.enumerated().map { i,item in
                    ("Material \(i+1): "+item.name,"square.stack.3d.up",.command("aplicar material \(i+1)"))
                }
            }
            if self.realLife.sound67.enabled || self.realLife.sound67.choices.count>2 {
                rows += self.realLife.sound67.choices.prefix(6).enumerated().map { i,item in
                    ("Som \(i+1): "+item.title,"speaker.wave.2",.command("tocar som \(i+1)"))
                }
            }
            if self.spatial.placing || self.spatial.hasSelection {
                rows += [("Adicionar outro","plus",.wall(.addObject)),
                         ("Interagir","hand.tap",.wall(.interact)),
                         ("Remover selecionado","trash",.wall(.removeObject))]
            }
            if self.spatial.characterSelected {
                let names=["Idle":"Observar","Survey":"Observar","Attack":"Atacar","Dance":"Dançar","Wave":"Acenar","Jump":"Pular","Death":"Cair","Roar":"Rugir"]
                for clip in self.spatial.selectedCharacterClips where !["Walk","Run","walk","run"].contains(clip) {
                    rows.append((names[clip] ?? clip,"figure.wave",.wall(.character(clip))))
                }
                if self.spatial.selectedCharacterID != "animated_dragon" {
                    rows += [("Andar","figure.walk",.wall(.character("walk"))),
                             ("Correr","figure.run",.wall(.character("run")))]
                }
                rows.append(("Parar personagem","pause",.wall(.character("stop"))))
                if self.spatial.selectedCharacterID == "animated_robot" {
                    rows.append(("Impacto na parede","burst",.wall(.character("impact"))))
                }
            }
            return rows
        }
        panel.onChange = { [weak self] in self?.spatial.markDirty();self?.lastWindow="panel" }
        desktop.onChange = { [weak self] in self?.spatial.markDirty();self?.lastWindow="desktop" }
        hands=SpatialHands(view:view)
        remote.onChange = { [weak self] in
            guard let self else { return }
            self.hands.preferredHand=self.remote.active ? self.remote.signHand.chirality:nil
            self.hands.reset()
        }
        remote.onAction = { [weak self] action,normalized in
            guard let self,self.foreground,self.interactionReady,!self.recoveryBusy,!self.webWindowVisible,!self.roomSetupPresented else { return }
            let point=CGPoint(x:normalized.x*self.view.bounds.width,y:normalized.y*self.view.bounds.height)
            switch action {
            case .click:
                if self.panel.hit(point) { return }
                _=self.desktop.tap(point)
            case .scroll(let amount):_=self.desktop.remoteScroll(amount,at:point)
            case .menu:
                if self.panel.visible { self.panel.close() }
                else { self.panel.open(.dashboard,tracking:self.tracking) }
            case .keyboard:if self.desktop.visible { self.desktop.toggleKeyboard() }
            case .recenter:
                if self.desktop.visible { self.desktop.recenter() }
                else if self.panel.visible { self.panel.reposition() }
            }
        }
        hands.onLandmarks = { [weak self] observed,time in
            guard let self else{return}
            if self.realLife.mode.capturesHands && self.hands.jutsuEnabled71 {
                self.powers70.setJutsu71(false);self.hands.jutsuEnabled71=false
                self.realLife.mega70.ritualState71(nil,message:"Modo Jutsu desligado. Gestos do módulo atual liberados.",enabled:false)
                return
            }
            self.realLife.prioritizeHand68(!observed.isEmpty);self.realLife.landmarks(observed,time:time)
        }
        hands.onJutsuHands71 = { [weak self] observed,time in
            guard let self,self.powers70?.jutsuEnabled71==true else{return}
            var blocked=self.realLife.mode.capturesHands || self.realLife.paused || !self.foreground || self.fatal || self.webWindowVisible || self.roomSetupPresented || self.panel.isDragging || self.desktop.isDragging || self.realLife.mega70.configuration
            for hand in observed {
                for index in [0,8] where hand.indices.contains(index) {
                    if let point=hand[index],self.panel.contains(point) || self.desktop.contains(point) {blocked=true}
                }
            }
            self.powers70.pairedJutsu71(observed,time:time,blocked:blocked)
        }
        visualSeals73.onResult = { [weak self] result in
            guard let self,self.powers70?.jutsuEnabled71==true,self.foreground,!self.stopped else{return}
            let stable:Bool
            if case .normal?=self.view.session.currentFrame?.camera.trackingState {stable=true} else{stable=false}
            let blocked = !stable || self.realLife.mode.capturesHands || self.realLife.paused || self.fatal || self.webWindowVisible || self.roomSetupPresented || self.realLife.mega70.configuration
            self.powers70.visualJutsu73(result,blocked:blocked)
        }
        hands.onSample = { [weak self] sample in
            guard let self else { return }
            self.realLife.prioritizeHand68(sample != nil)
            if (self.powers70?.selected != nil || self.powers70?.jutsuEnabled71==true),!self.realLife.mode.capturesHands {
                let point=sample?.point ?? CGPoint(x:-1,y:-1)
                let blocked=self.webWindowVisible || self.roomSetupPresented || self.panel.isDragging || self.desktop.isDragging || self.panel.contains(point) || self.desktop.contains(point)
                let normal:Bool
                if case .normal?=self.view.session.currentFrame?.camera.trackingState {normal=true} else {normal=false}
                if self.powers70.hand(sample,blocked:blocked,stable:normal && self.foreground && !self.fatal) {
                    self.fistMenu=SpatialFistMenuGesture();self.palmRecall=SpatialPalmRecall();self.dualScale=SpatialDualPinchScale()
                    self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true);self.hands.showProgress(0);return
                }
            }
            if self.handleColorHand(sample) { return }
            if self.interactionReady,!self.realLife.paused,self.realLife.mode == .vision,!self.panel.visible,!self.desktop.isDragging,!self.recoveryBusy,self.realLife.materialPlacement67.hand(sample) {return}
            if self.realLife.interactiveHand(sample, size:self.view.bounds.size) { return }
            let visor=self.realLife.sky.visor
            if self.realLife.mode == .vision && !self.realLife.paused && !self.webWindowVisible && !self.roomSetupPresented &&
                !self.spatial.placing && !self.panel.isDragging && !self.desktop.isDragging && !self.portal.isDragging && !self.spatial.isDragging {
                if visor.hand(point:sample?.point,size:self.view.bounds.size,
                              ratio:sample?.closedFist == true ? .nan : sample?.ratio ?? .nan,
                              time:sample?.time ?? ProcessInfo.processInfo.systemUptime) {
                    self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true)
                    self.panel.hand(nil);_=self.desktop.hand(nil);self.spatial.hand(nil)
                    return
                }
            } else { visor.resetHand() }
            self.realLife.hand(sample,size:self.view.bounds.size)
            guard self.interactionReady,!self.recoveryBusy else {
                // Screen-plane strings do not need a recovered room; existing
                // visible interfaces still reserve the hand during recovery.
                self.realLife.ambientHand(sample,size:self.view.bounds.size,blocked:self.panel.visible || self.desktop.visible || self.recoveryBusy)
                _=self.fistMenu.update(closed:nil,time:sample?.time ?? ProcessInfo.processInfo.systemUptime)
                self.portalTrigger.reset();_ = self.portal.hand(nil);_ = self.forestGame.hand(nil)
                self.palmRecall=SpatialPalmRecall();self.dualScale=SpatialDualPinchScale();self.dualScaleTarget=nil
                self.panel.hand(nil);_ = self.desktop.hand(nil);self.spatial.hand(nil)
                self.hands.showProgress(0);return
            }
            // A closed hand can be a letter in Libras. Environment gestures do
            // not compete with the selected lens; an explicitly opened panel still works.
            if self.realLife.mode.capturesHands {
                if self.panel.visible && !self.remote.active { self.panel.hand(sample);self.hands.showProgress(self.panel.dwellProgress) }
                return
            }
            let dragging=self.desktop.isDragging || self.panel.isDragging || self.portal.isDragging || self.spatial.isDragging
            if self.palmMenu.update(palmUp:sample.map{$0.palmUp},open:sample?.openPalm == true,curled:sample?.fingersCurled == true,time:sample?.time ?? ProcessInfo.processInfo.systemUptime,dragging:dragging) {
                self.panel.hand(nil);_ = self.desktop.hand(nil);self.spatial.hand(nil)
                self.fistMenu=SpatialFistMenuGesture()
                self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true)
                self.panel.openWristMenu(tracking:true,palm:sample?.palmWorld,screen:sample?.palmPoint);self.hands.showProgress(0);return
            }
            let wristHeld=self.panel.wristMenu && sample?.palmUp == true
            let closed=sample?.closedFist == true && !wristHeld && !self.desktop.isDragging && !self.panel.isDragging && !self.portal.isDragging && !self.spatial.isDragging
            if self.fistMenu.update(closed:sample.map{$0.closedFist && !wristHeld && !self.panel.isDragging && !self.desktop.isDragging && !self.portal.isDragging && !self.spatial.isDragging},time:sample?.time ?? ProcessInfo.processInfo.systemUptime) {
                self.panel.hand(nil);_ = self.desktop.hand(nil);self.spatial.hand(nil)
                self.dualScale=SpatialDualPinchScale();self.palmRecall=SpatialPalmRecall()
                self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true)
                self.panel.open(.dashboard,tracking:true);self.hands.showProgress(0);return
            }
            if closed {
                self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true)
                self.panel.hand(nil);_ = self.desktop.hand(nil);self.spatial.hand(nil)
                self.hands.showProgress(0);return
            }
            // Each restored window keeps its own anchor gate. A missing old
            // object must not swallow gestures on a newly measured doorway.
            let factor=self.dualScale.update(points:sample?.dualPinch,time:sample?.time ?? ProcessInfo.processInfo.systemUptime)
            if self.dualScale.active {
                self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true)
                if self.dualScaleTarget==nil,let points=sample?.dualPinch,points.count==2 {
                    self.dualScaleTarget=self.scaleTarget(at:CGPoint(x:(points[0].x+points[1].x)/2,y:(points[0].y+points[1].y)/2))
                }
                self.panel.hand(nil);_ = self.desktop.hand(nil);self.spatial.hand(nil);_ = self.portal.hand(nil);_ = self.forestGame.hand(nil)
                if let factor,let target=self.dualScaleTarget { self.resize(target,factor:factor) }
                self.hands.showProgress(0);self.handStatus="Duas pinças: afaste para aumentar, aproxime para diminuir.";return
            }
            self.dualScaleTarget=nil
            let palm=sample?.palmPoint ?? sample?.point
            let over=palm.map { self.panel.contains($0) || self.desktop.contains($0) } ?? false
            let candidate: String?
            if self.lastWindow == "desktop",self.desktop.visible { candidate=self.desktop.isFramed ? nil : "desktop" }
            else if self.panel.visible { candidate=self.panel.isFramed ? nil : "panel" }
            else if self.desktop.visible { candidate=self.desktop.isFramed ? nil : "desktop" }
            else { candidate=nil }
            if let target=self.palmRecall.update(open:sample?.openPalm == true && self.tracking && !self.spatial.recovering && !self.desktop.isDragging && !self.panel.isDragging && !self.portal.isDragging && !self.spatial.isDragging,target:candidate,overInterface:over,time:sample?.time ?? ProcessInfo.processInfo.systemUptime) {
                if target == "desktop" { self.desktop.recenter() } else { self.panel.reposition() }
                self.handStatus="Janela reenquadrada. Relaxe a mão para continuar."
            }
            if self.palmRecall.progress>0 || self.palmRecall.hasFired {
                self.hands.showProgress(self.palmRecall.progress);return
            }
            let point=sample?.point ?? CGPoint(x:-1,y:-1)
            let held:SpatialHandTarget?=self.realLife.airStringGestureActive ? .airStrings : self.panel.isDragging ? .panel : self.desktop.isDragging ? .desktop : self.portal.isDragging ? .portal : self.spatial.isDragging ? .object : nil
            let target=SpatialHandTarget.choose(held:held,panel:self.panel.visible && self.panel.contains(point),desktop:!self.desktop.inputBlocked && self.desktop.contains(point),object:!self.spatial.recovering && self.spatial.contains(point),portal:self.portal.contains(point),placing:!self.spatial.recovering && self.spatial.active && self.spatial.placing,gun:self.portalGunArmed,liveWall:self.liveWall.armed,capturedWall:self.roomWall.armed,game:self.forestGame.enabled)
            if target != .panel { self.panel.hand(nil) }
            if target != .desktop { _=self.desktop.hand(nil) }
            if target != .object { self.spatial.hand(nil) }
            if target != .portal { _=self.portal.hand(nil) }
            if target != .game { _=self.forestGame.hand(nil) }
            if target != .portalGun { self.portalTrigger.reset() }
            if target != .none && target != .airStrings { self.realLife.ambientHand(nil,size:self.view.bounds.size,blocked:true) }
            switch target {
            case .panel:self.panel.hand(sample);self.hands.showProgress(self.panel.dwellProgress)
            case .desktop:_=self.desktop.hand(sample);self.hands.showProgress(self.desktop.progress)
            case .object:self.spatial.hand(sample);self.hands.showProgress(self.spatial.dwellProgress)
            case .portal:_=self.portal.hand(sample);self.hands.showProgress(0);self.handStatus="Pinça segura o portal; mova pela parede e solte para fixar."
            case .game:_=self.forestGame.hand(sample);self.hands.showProgress(0);self.handStatus="Caçada · polegar sobe e desce para disparar; pinça coleta cristais."
            case .liveWall:self.hands.showProgress(self.liveWall.hand(sample))
            case .capturedWall:self.hands.showProgress(self.roomWall.hand(sample))
            case .portalGun:
                let fire=self.portalTrigger.update(gun:sample.map{$0.portalGun},thumbRaised:sample?.thumbRaised ?? false,time:sample?.time ?? ProcessInfo.processInfo.systemUptime)
                self.hands.showProgress(0);self.handStatus=self.roomWall.aligned ? "Arma de portal · polegar sobe e desce para disparar" : "Reconhecendo o quarto…"
                if fire,let sample,self.roomWall.aligned {
                    if let opening=RoomDoorway.placement(point:sample.point,view:self.view,room:self.roomWall,planes:Array(self.planes.values)),self.portal.placeDoorway(opening) {
                        self.portalGunArmed=false;self.run();self.spatial.markDirty();self.spatial.saveMap(force:true)
                    } else { self.feedback("Mostre a porta aberta por inteiro e tente novamente.") }
                }
            case .none,.airStrings:
                self.realLife.ambientHand(sample,size:self.view.bounds.size,blocked:self.remote.active)
                self.hands.showProgress(0)
            }
        }
        hands.onQuality = { [weak self] in self?.handStatus=$0 }
        spatial.capturedPlacement = { [weak self] point,radius in self?.roomWall.placement(point,radius:radius) }
        spatial.capturedSupport = { [weak self] point,radius in self?.roomWall.support(point,radius:radius) }
        spatial.capturedSupportIdentifier = { [weak self] in self?.roomWall.supportIdentifier }
        portal.windowPlacement = { [weak self] point,width,height in self?.roomWall.portalPlacement(point,width:width,height:height) }
        portal.doorwayPlacement = { [weak self] point in
            guard let self else { return nil }
            return RoomDoorway.placement(point:point,view:self.view,room:self.roomWall,planes:Array(self.planes.values))
        }
        spatial.onRoomPan = { [weak self] gesture in
            guard let self, self.voxelRequested else { return false }
            self.roomVoxel.pan(gesture)
            return true
        }
        spatial.attach()
        spatial.onWindowPinch={ [weak self] gesture in
            guard let self,self.interactionReady else { return false }
            if gesture.state == .began {
                let point=gesture.location(in:self.view)
                self.touchScaleTarget=self.desktop.contains(point) ? "desktop" : self.panel.contains(point) ? "panel" : nil
            }
            guard let target=self.touchScaleTarget else { return false }
            if gesture.state == .changed { self.resize(target,factor:Float(gesture.scale));gesture.scale=1 }
            if gesture.state == .ended || gesture.state == .cancelled { self.touchScaleTarget=nil }
            return true
        }
        spatial.onAttackRequest = { [weak self] in self?.requestWallAttack() }
        spatial.onImpact = { [weak self] point in self?.showWallImpact(point) }
        view.session.delegate = self
        view.session.delegateQueue = .main
        coaching.session=view.session;coaching.goal = .tracking;coaching.activatesAutomatically=false;coaching.delegate=self
        coaching.autoresizingMask=[.flexibleWidth,.flexibleHeight];coaching.frame=view.bounds;view.insertSubview(coaching,at:0)
        view.delegate = performance
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling4X
        view.automaticallyUpdatesLighting = false
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = false; view.isPlaying=false
        light.type = .ambient; light.intensity = stableLight
        let node = SCNNode(); node.light = light
        view.scene.rootNode.addChildNode(node)
        UIDevice.current.isBatteryMonitoringEnabled=true
        let tap = UITapGestureRecognizer(target:self, action:#selector(tapped(_:)))
        view.addGestureRecognizer(tap)
        let ticker=WallFrameTicker();ticker.owner=self
        let link=CADisplayLink(target:ticker,selector:#selector(WallFrameTicker.tick(_:)))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        link.isPaused=true;link.add(to:.main,forMode:.common);frameLink=link
    }

    func start(liveOnly:Bool = false) async {
        guard !started, !stopped else { return }
        guard ARWorldTrackingConfiguration.isSupported else {
            status = "Este modo precisa de ARKit no aparelho. O simulador não reproduz o rastreamento."; fatal = true; return
        }
        let permission = await AVCaptureDevice.requestAccess(for:.video)
        guard !stopped else { return }
        guard permission else { status = "Permita a câmera nos Ajustes para pintar em AR."; fatal = true; return }
        let service=mapLocation
        locationTask=Task { [weak self] in
            guard (try? await service.currentCoordinate()) != nil,let point=service.latestLocation,
                  let self,!self.stopped,!Task.isCancelled else { return }
            let hint=SpatialMapLocation(latitude:point.coordinate.latitude,longitude:point.coordinate.longitude,accuracy:point.horizontalAccuracy,timestamp:point.timestamp)
            if hint.valid { self.spatial.locationHint=hint }
            self.refreshSavedMaps()
        }
        do {
            if liveOnly { spatial.suspendSavedMap();savedMapSuspended=true }
            else { initialMap = try await spatial.loadMap(mappingOnly:true,resumeRememberedScene:true) }
        }
        catch {
            status="Não consegui ler o mapa salvo. Ele foi preservado. Escolha outro mapa ou inicie um novo."
            localizationTimedOut=true;refreshSavedMaps()
        }
        // Decode and upload once, before scanning; no image generation or downloading
        // competes with tracking. Shared PBR textures use metric UVs and mipmaps.
        for f in WallFinish.allCases { materials[f] = WallMaterials.make(f) }
        for id in ["mossrock","fern","radio"] {
            do { _ = try SpatialAssets.load(id) }
            catch { notice = "Modelo local indisponível: \(id)." }
            await Task.yield()
        }
        let ready:Bool = await withCheckedContinuation { continuation in
            view.prepare(Array(materials.values)) { ready in continuation.resume(returning:ready) }
        }
        guard !stopped else { return }
        await reference68.load()
        guard !stopped else {return}
        if initialMap != nil,reference68.record?.world==spatial.referenceWorldID68 {
            _=reference68.startSearch(at:ProcessInfo.processInfo.systemUptime)
        }
        prepared=ready;started=true
        if foreground { remote.start() }
        if foreground {
            if localizationTimedOut { spatial.suspendSavedMap();savedMapSuspended=true;initialMap=nil;localizationTimedOut=false }
            if liveOnly { run() } else { calibrateCurrentRoom() }
        }
    }

    private func updateRecognitionPriority() {
        realLife.setSpatialCapturePriority(scanning || liveWall.capturing || roomRegistering || roomAlignmentInProgress || roomWall.matching)
    }
    private func run(reset: Bool = false) {
        guard foreground, !stopped, !fatal else { return }
        updateRecognitionPriority()
        let shouldReset=reset || pendingMapReset
        let config = SpatialCaptureProfile.configuration(scanning:scanning)
        if reference68.searching,let image=reference68.image {
            config.detectionImages=[image];config.maximumNumberOfTrackedImages=1
        }

        if pendingCreation != nil { config.planeDetection.formUnion([.horizontal,.vertical]) }
        if colorArmed { config.planeDetection.insert(.vertical) }
        if voxelRequested { config.planeDetection.insert(.horizontal) }
        if (liveWall.capturing || roomRegistering || colorArmed),ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) { config.sceneReconstruction = .meshWithClassification }
        if (portalGunArmed || portal.root != nil || forestGame.enabled || voxelRequested),ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) { config.frameSemantics.insert(.smoothedSceneDepth) }
        if !mapStarted || shouldReset { config.initialWorldMap=initialMap;mapStarted=true }
        // Prefer moderate camera resolution at 60 Hz rather than 4K capture + AI.
        if activeVideoFormat == nil {
        let available=ARWorldTrackingConfiguration.supportedVideoFormats
        let ultra=available.filter { $0.captureDevicePosition == .back && $0.captureDeviceType == .builtInUltraWideCamera }
        let candidates=prefersUltraWide && !ultra.isEmpty ? ultra : available.filter { $0.captureDeviceType == .builtInWideAngleCamera }
        let fast=candidates.filter { $0.framesPerSecond == 60 }
        if let format=(fast.isEmpty ? candidates : fast).min(by:{$0.imageResolution.width<$1.imageResolution.width}) {
            activeVideoFormat=format;lensLabel=format.captureDeviceType == .builtInUltraWideCamera ? "0,5×" : "1×"
        }
        if prefersUltraWide && ultra.isEmpty { notice="A câmera 0,5× não foi oferecida pelo ARKit nesta configuração. A sessão usa \(lensLabel)." }
        }
        if let activeVideoFormat { config.videoFormat=activeVideoFormat }
        if shouldReset && voxelRequested { roomVoxel.resetPlacement() }
        view.session.run(config,options:shouldReset ? [.resetTracking,.removeExistingAnchors] : [])
        pendingMapReset=false
        videoRunning=true;view.isPlaying = true;view.rendersContinuously = true
        frameLink?.isPaused=false
        armRecoveryTimer()
    }

    private func scaleTarget(at point:CGPoint)->String? {
        if desktop.contains(point) { return "desktop" }
        if panel.contains(point) { return "panel" }
        if spatial.hasSelection { return "world" }
        if lastWindow=="desktop",desktop.visible { return "desktop" }
        return panel.visible ? "panel" : desktop.visible ? "desktop" : nil
    }
    private func resize(_ target:String,factor:Float) {
        guard factor.isFinite,factor>0 else { return }
        switch target { case "desktop":desktop.resize(factor);case "panel":panel.resize(factor);default:spatial.resizeSelected(factor) }
    }
    func selectLens(ultra: Bool) {
        guard !recoveryBusy else { return }
        if ultra && !ARWorldTrackingConfiguration.supportedVideoFormats.contains(where:{$0.captureDeviceType == .builtInUltraWideCamera && $0.captureDevicePosition == .back}) {
            notice="O iOS não disponibilizou 0,5× para esta sessão AR.";return
        }
        prefersUltraWide=ultra;activeVideoFormat=nil;spatial.stopMoving();hands.reset();if !projectionContinuity.localizedOnce { spatial.requireSurfaceConfirmation() };run()
    }

    func toggleScan() {
        guard started,foreground,!stopped,!recoveryBusy,!fatal else { return }
        let wasScanning=scanning
        cancelRoomRecovery()
        scanTask?.cancel();scanTask=nil
        if wasScanning { scanning=false;run();status="Leitura desligada. Ambiente fixo.";return }
        scanning=true;run();status="Lendo superfícies por 8 segundos. Depois a leitura será desligada."
        scanTask=Task { [weak self] in
            try? await Task.sleep(for:.seconds(SpatialCaptureProfile.scanSeconds))
            guard !Task.isCancelled,let self,!self.stopped else { return }
            self.scanning=false;self.scanTask=nil;self.run()
            self.status="Leitura desligada. Use as superfícies já lidas ou escaneie novamente quando quiser."
        }
    }

    func beginRoomMatching() {
        cancelRoomRecovery()
        roomSetupPresented=false;roomWall.beginMatching()
        guard roomWall.matching else { return }
        scanTask?.cancel();scanning=true;run()
        scanTask=Task { [weak self] in
            try? await Task.sleep(for:.seconds(90))
            guard !Task.isCancelled,let self,!self.stopped else { return }
            self.roomWall.cancelMatching();self.scanning=false;self.scanTask=nil;self.run()
            self.notice="Alinhamento pausado. Abra Alinhar quarto para tentar novamente."
        }
    }
    func beginHandsFreeWall(_ style:String) {
        cancelRoomRecovery()
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) else {
            notice="Este teste automático precisa do LiDAR e de classificação da malha.";feedback(notice);return
        }
        roomWall.cancelMatching();roomWall.cancelPaint();liveWall.arm(style);measureMode = .none
        if !liveWall.capturing { feedback(liveWall.status);return }
        scanTask?.cancel();scanning=true;run();feedback(liveWall.status)
        scanTask=Task { [weak self] in
            try? await Task.sleep(for:.seconds(8))
            guard !Task.isCancelled,let self,!self.stopped else { return }
            self.liveWall.finishCapture();self.scanning=false;self.scanTask=nil;self.run()
        }
    }
    func calibrateCurrentRoom() {
        guard started,foreground,!stopped,!recoveryBusy,!fatal else { return }
        cancelRoomRecovery()
        scanTask?.cancel();endManualWallInput();liveWall.beginCalibration();scanning=true;entryScanFinished=false;entryReadiness=SpatialEntryReadiness()
        status=liveWall.status;run();feedback(status)
        scanTask=Task { [weak self] in
            try? await Task.sleep(for:.seconds(8))
            guard !Task.isCancelled,let self,!self.stopped else { return }
            let surfaces=self.liveWall.finishCapture(announce:false);self.scanning=false;self.scanTask=nil;self.entryScanFinished=true;self.run()
            self.spatial.markDirty();self.status=surfaces ? "Superfícies lidas. Confirmando a posição antes de escolher o ambiente." : self.liveWall.status
            if !surfaces { self.feedback(self.status) }
        }
    }
    private func prepareObjectPlacement() {
        if roomWall.aligned { feedback("O personagem começa pequeno. Aponte por dois segundos para uma área livre do mapa; depois ajuste com duas pinças.");return }
        if !roomRegistering,roomWall.prepare() { beginForestRegistration();return }
        guard !planes.values.contains(where:{$0.classification == .floor || $0.classification == .table}),!scanning else { return }
        toggleScan()
        feedback("Olhe para uma área livre do piso ou da mesa. Depois aponte por dois segundos para colocar o modelo.")
    }
    private func cancelLiveWallCapture() {
        portalRequested=false
        let reading=liveWall.capturing
        liveWall.cancel()
        if reading {
            scanTask?.cancel();scanTask=nil;scanning=false;run()
        }
    }
    private func endManualWallInput() {
        if roomWall.matching { cancelRoomMatching() }
        roomWall.cancelPaint();roomSetupPresented=false
    }
    func cancelRoomMatching() {
        roomWall.cancelMatching();roomWall.cancelPaint()
        scanTask?.cancel();scanTask=nil
        if scanning { scanning=false;run() }
    }

    func beginPortal() {
        portalRequested=true;beginHandsFreeWall("white")
        guard liveWall.armed else { portalRequested=false;return }
        liveWall.onSurface = { [weak self] hit,meshes in
            guard let self else { return false }
            let placed=self.portal.place(hit,meshes:meshes)
            if placed { self.portalRequested=false }
            return placed
        }
        feedback("Aponte para uma área livre da parede por dois segundos. Vou abrir um portal para um bosque.")
    }
    private func releaseUnlocalizedMap() {
        if projectionContinuity.localizedOnce {
            localizationTimedOut=true;status="Cena preservada. Recuperando as referências sem reiniciar o mapa.";return
        }
        // A saved coordinate frame is never transplanted to a guessed camera pose.
        let resumePortal=portalRequested
        let resumeForest=forestWanted || portalGunArmed || voxelRequested
        cancelRoomRecovery();scanTask?.cancel();scanTask=nil;scanning=false;projectionContinuity.reset()
        panel.close(recordChange:false);desktop.close(recordChange:false);portal.clear(recordChange:false)
        roomWall.clear();liveWall.clear();spatial.suspendSavedMap()
        spatial.rememberScene=resumeForest || resumePortal
        if reference68.image != nil {_=reference68.startSearch(at:ProcessInfo.processInfo.systemUptime)}
        savedMapSuspended=true;initialMap=nil;mapStarted=false;planes.removeAll();occluders.values.forEach{$0.removeFromParentNode()};occluders.removeAll()
        poseStability.reset();tracking=false;interactionReady=false;run(reset:true)
        if resumePortal { beginPortal() } else if resumeForest { beginForestRegistration() } else { calibrateCurrentRoom() }
        feedback("O mapa antigo não foi reconhecido. Liberei uma sessão nova sem apagar o salvo. Diga recuperar mapa para tentar de novo; salvar mapa substitui o anterior.")
    }
    private func armRecoveryTimer() {
        guard recoveryTimer == nil,(!tracking || spatial.recovering) else { return }
        recoveryTimer=Task { [weak self] in
            try? await Task.sleep(for:self?.recoveryDelay ?? .seconds(20))
            guard !Task.isCancelled,let self,!self.stopped,(!self.tracking || self.spatial.recovering) else { return }
            if self.projectionContinuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:self.initialMap != nil,suspended:self.savedMapSuspended) {
                self.recoveryTimer=nil;self.releaseUnlocalizedMap();return
            }
            self.localizationTimedOut=true;self.status="A câmera precisa de mais detalhes e luz. O mapa salvo continua preservado."
            self.refreshSavedMaps()
            self.recoveryTimer=nil
        }
    }

    func retryLocalization() {
        guard started,!stopped,!recoveryBusy,!fatal else { return }
        recoveryTimer?.cancel();recoveryTimer=nil;localizationTimedOut=false
        if savedMapSuspended {
            recoveryBusy=true
            Task { [weak self] in
                guard let self else { return }
                do {
                    self.spatial.suspendSavedMap()
                    let map=try await self.spatial.loadMap()
                    self.portal.clear(recordChange:false);self.panel.close(recordChange:false);self.desktop.close(recordChange:false)
                    self.liveWall.clear();self.roomWall.clear();self.initialMap=map;self.savedMapSuspended=false
                    self.poseStability.reset();self.run(reset:true)
                } catch { self.notice="Não consegui ler o mapa salvo; ele foi preservado." }
                self.recoveryBusy=false
                if !self.savedMapSuspended { self.calibrateCurrentRoom() }
            }
            return
        }
        status="Retomando a mesma sessão e suas âncoras. Mostre detalhes do ambiente original."
        run() // Deliberately no resetTracking or removeExistingAnchors.
    }
    func refreshSavedMaps() {
        let location=spatial.locationHint
        Task { [weak self] in
            let files=await Task.detached { SpatialArchive.savedMaps(near:location) }.value
            guard let self,!self.stopped else { return };self.savedMaps=files
        }
    }

    func setHeadset(_ value: Bool) {
        if value { stopRoomVoxel() }
        realLife.sky.visor.resetHand()
        headset=value;hands.reset()
        view.isPlaying=videoRunning;view.rendersContinuously=view.isPlaying
        guard let scene=view.window?.windowScene else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations:value ? .landscapeRight : .portrait)) { [weak self] _ in
            Task { @MainActor in self?.notice="Gire o iPhone na horizontal e confira se o bloqueio de rotação está desligado." }
        }
        notice=value ? "VR Box: câmera única, duas vistas iguais. Deixe a câmera traseira livre; ajuste as lentes no visor." : "Modo de mão única."
    }

    func changeMap(restore source: URL?) {
        referenceEpoch68=UUID();referenceTask68?.cancel();referenceTask68=nil;reference68.stop();realLife.clearDetectionMemory68()
        guard started,!recoveryBusy else { return };recoveryBusy=true;localizationTimedOut=false
        let hadDesktop=desktop.visible,savedScale=desktop.snapshot()?.scale ?? 0.7
        scanTask?.cancel();scanTask=nil;scanning=false
        recoveryTimer?.cancel();recoveryTimer=nil
        spatial.stopMoving();frameLink?.isPaused=true;videoRunning=false;view.session.pause();view.isPlaying=false;view.rendersContinuously=false;tracking=false;interactionReady=false;poseStability.reset();_ = gate.update(normal:false,at:0);setVisible(false);desktop.setTracking(false)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.spatial.prepareMapChange(restore:source)
                guard !self.stopped else { self.spatial.finishMapChange();return }
                self.panel.close(recordChange:false);self.desktop.close(recordChange:false);self.roomWall.clear();self.liveWall.clear();self.portal.clear(recordChange:false);self.clear(silent:true)
                self.spatial.resetLiveScene(newWorld:source == nil)
                self.occluders.values.forEach { $0.removeFromParentNode() };self.occluders.removeAll();self.planes.removeAll();self.meshUpdated.removeAll()
                self.projectionContinuity.reset()
                self.initialMap=source == nil ? nil : try await self.spatial.loadMap(mappingOnly:true,resumeRememberedScene:true)
                self.desktopResume.prepare(wasOpen:hadDesktop,savedWindow:self.spatial.restoredDesktop != nil)
                self.desktopResumeScale=savedScale
                self.mapStarted=false;self.pendingMapReset=true;self.fatal=false;self.recoveryBusy=false;self.spatial.finishMapChange()
                self.status=source == nil ? "Novo mapeamento. Mostre piso, cantos e detalhes das paredes." : "Reconhecendo o mapa salvo. Volte ao ambiente onde ele foi gravado."
                if !self.stopped { self.run(reset:true) }
            } catch {
                self.recoveryBusy=false;self.spatial.finishMapChange();self.localizationTimedOut=true
                self.status="Não consegui restaurar esse mapa. \(error.localizedDescription)"
            }
            self.refreshSavedMaps()
        }
    }

    func coachingOverlayViewDidRequestSessionReset(_ coachingOverlayView: ARCoachingOverlayView) {
        localizationTimedOut=true;coachingOverlayView.setActive(false,animated:true)
        refreshSavedMaps()
    }
    #if DEBUG
    func previewRecovery(tracking: Bool,anchorsPending: Bool,delay: Duration) {
        self.tracking=tracking;recoveryDelay=delay
        if anchorsPending { spatial.restoredPanel=SpatialPanelRecord(anchor:UUID(),module:"dashboard",scale:0.5) }
        armRecoveryTimer()
    }
    #endif

    private func bindMega70() {
        powers70=PowerScene70(view:view)
        let kit=realLife.mega70
        powers70.feedback={ [weak self] text in self?.realLife.mega70.present(text) }
        powers70.hitGame70={ [weak self] point in self?.forestGame.powerShot70(at:point) }
        kit.speak={ [weak self] text in self?.realLife.identificationReply=text }
        kit.power={ [weak self] power in
            guard let self else{return}
            if power==nil {self.cancelColorTransfer(refresh:false)}
            if power != nil {self.cancelColorTransfer(refresh:false);self.cancelCreation();self.realLife.setMode(.vision);if self.panel.module == .megakit {self.panel.close(recordChange:false)}}
            self.powers70.select(power)
        }
        kit.cast={ [weak self] in self?.powers70.castVoice() }
        kit.conjuration71={ [weak self] enabled in
            guard let self else{return}
            self.powers70.setJutsu71(enabled);self.hands.jutsuEnabled71=enabled
            self.visualSeals73.setEnabled(enabled)
            self.realLife.setExclusiveJutsu72(enabled);self.desktop.suspendForMode72(enabled)
            if enabled {self.cancelRoomRecovery();self.liveWall.cancel();self.roomWall.cancelMatching();self.roomSetupPresented=false;self.cancelColorTransfer(refresh:false);self.cancelCreation();self.realLife.setMode(.vision);self.panel.close(recordChange:false)}
        }
        kit.jutsuGuide71={ [weak self] power in self?.powers70.guideJutsu71(power) }
        powers70.onJutsuHUD71={ [weak self] state in self?.realLife.mega70.ritualHUD71(state) }
        powers70.onJutsuHUD73={ [weak self] state in self?.realLife.mega70.ritualHUD73(state) }
        powers70.onJutsu71={ [weak self] power,message,enabled in
            guard let self else{return};self.hands.jutsuEnabled71=enabled;self.visualSeals73.setEnabled(enabled);self.realLife.mega70.ritualState71(power,message:message,enabled:enabled)
        }
        kit.closeMenu={ [weak self] in if self?.panel.module == .megakit {self?.panel.close(recordChange:false)} }
        kit.clearScene={ [weak self] in self?.powers70.clear();self?.bodyNode70?.removeFromParentNode();self?.bodyNode70=nil }
        kit.localGame={ [weak self] in self?.powers70.game() }
        kit.route={ [weak self] name,coordinate in self?.realLife.sky.route.begin(name,coordinate:coordinate) }
        kit.onMenu={ [weak self,weak kit] in
            guard let self,let kit else{return};let normal:Bool
            if case .normal?=self.view.session.currentFrame?.camera.trackingState {normal=true} else{normal=false}
            self.panel.open(.megakit,tracking:normal);self.panel.showResult(kit.status)
        }
        kit.onChange={ [weak self,weak kit] in
            guard let self,let kit else{return}
            let signature=(kit.group ?? "")+kit.choices.map(\.id).joined()
            if signature != self.megaMenuSignature70 {self.megaMenuSignature70=signature;self.panel.refreshMega70()}
            if self.panel.module == .megakit {self.panel.showResult(kit.status)}
        }
        kit.geometry={ [weak self,weak kit] node,movable in
            guard let self,let kit,let frame=self.view.session.currentFrame else{return}
            var pose=matrix_identity_float4x4
            let center=CGPoint(x:self.view.bounds.midX,y:self.view.bounds.height*0.62)
            if node.name=="Panorama70" {pose=frame.camera.transform}
            else if node.name=="MegaPhoto70",let upright=SpatialPanelGeometry.upright(camera:frame.camera.transform,distance:0.85) {pose=upright}
            else if let q=self.view.raycastQuery(from:center,allowing:.existingPlaneGeometry,alignment:.horizontal),let hit=self.view.session.raycast(q).first {pose=hit.worldTransform}
            else if let upright=SpatialPanelGeometry.upright(camera:frame.camera.transform,distance:0.85) {pose=upright}
            self.powers70.showGeometry(node,at:pose,movable:movable)
            if movable {kit.conjuring71=false;self.hands.jutsuEnabled71=false;kit.currentPower = .telekinesis;self.powers70.select(.telekinesis)}
            if self.panel.module == .megakit {self.panel.close(recordChange:false)}
        }
        kit.bodyPose={ [weak self] points in
            guard let self,let frame=self.view.session.currentFrame,let pose=self.bodyNode70?.parent != nil ? self.bodyNode70?.simdTransform:SpatialPanelGeometry.upright(camera:frame.camera.transform,distance:1.2) else{return}
            self.bodyNode70?.removeFromParentNode()
            let node=MegaGeometry70.body(points);self.bodyNode70=node
            self.powers70.showGeometry(node,at:pose,seconds:4.5,movable:false)
        }
        panel.megaActions70={ [weak kit] in
            guard let kit else{return []}
            var rows:[(String,String,SpatialPanelAction)]=[]
            if !kit.choices.isEmpty {rows=kit.choices.map{($0.title,"arrow.up.right",.command("megakit escolher "+$0.id))}}
            else if kit.group=="jutsus" {
                rows=JutsuRecipe73.all.map{($0.power.title+" · "+$0.sequence,"hands.sparkles",.command("jutsu guia "+$0.power.rawValue))}
            } else if kit.group=="seals" {
                rows=JutsuSeal73.allCases.map{($0.title,"hand.raised.fingers.spread",.command("jutsu selo "+$0.rawValue))}
            } else if let group=kit.group {
                rows=MegaCommand70.entries.filter{group=="powers" ? $0.power != nil:$0.integration != nil}.map{entry in
                    ("\(entry.power != nil ? entry.number:entry.number-14). "+entry.title,entry.symbol,.command("megakit item \(entry.number)"))
                }
            } else {
                rows=[("Jutsu · selos encaixados","hands.sparkles",.command("abrir modo jutsu")),("Combinações dos 14 jutsus","list.bullet",.command("catalogo de jutsus")),("Como fazer os 14 selos","hand.raised.fingers.spread",.command("selos do jutsu")),("Poderes · 14","sparkles",.command("megakit poderes")),("Integrações · 21","globe",.command("megakit integracoes")),("Configuração","gearshape",.command("configurar megakit"))]
            }
            return rows+[("Catálogo","square.grid.2x2",.command("abrir megakit")),("Mão livre","hand.raised",.command("parar poderes")),("Limpar efeitos do kit","eraser",.command("limpar mega kit"))]
        }
    }
    func setForeground(_ active: Bool) {
        if !active {realLife.mega70.suspend();powers70?.suspend()}
        if active && started { remote.start() } else if !active { remote.stop() }
        if !active { realLife.sky.suspend();realLife.suspendAdvanced67() } else {realLife.field67.resume()}
        foreground = active
        if !active && voxelRequested { roomVoxel.suspend() }
        if active && started && !recoveryBusy {
            if realLife.mode == .vision,environmentRequested,!roomWall.aligned,!roomRecovery.exhausted { beginForestRegistration() }
            else if liveWall.capturing { if portalRequested { beginPortal() } else { calibrateCurrentRoom() } }
            else { run() }
        }
        else if !active {
            cancelColorTransfer();cancelCreation();creationMessageTimer?.cancel();creationMessage=""
            SpatialCreatureAudio.shared.stop()
            frameLink?.isPaused=true
            cancelRoomRecovery();scanTask?.cancel();scanTask=nil;scanning=false
            recoveryTimer?.cancel();recoveryTimer=nil
            spatial.stopMoving()
            spatial.saveMap(force:true)
            if !projectionContinuity.localizedOnce { spatial.requireSurfaceConfirmation() }
            desktop.setTracking(false)
            videoRunning=false;view.session.pause(); view.isPlaying = false;view.rendersContinuously=false
            tracking = false;interactionReady=false;poseStability.reset(); _ = gate.update(normal:false, at:0); setVisible(false)
        }
    }

    func stop() {
        realLife.mega70.suspend();powers70?.clear()
        referenceEpoch68=UUID();referenceTask68?.cancel();referenceTask68=nil;reference68.stop()
        cancelColorTransfer(refresh:false);creationTimeout?.cancel();creationMessageTimer?.cancel();pendingCreation=nil
        remote.stop()
        realLife.stop()
        nearFieldOcclusion.stop()
        locationTask?.cancel();locationTask=nil
        frameLink?.invalidate();frameLink=nil
        if headset { setHeadset(false) }
        scanTask?.cancel();scanTask=nil;scanning=false
        recoveryTimer?.cancel();recoveryTimer=nil
        spatial.saveMap(force:true)
        stopped = true
        stopRoomVoxel(refresh: false)
        forestGame.stop();gameRequested=false
        hands.reset()
        videoRunning=false;view.session.pause(); view.isPlaying = false;view.rendersContinuously=false
        view.session.delegate = nil; view.delegate = nil
        onFeedback = nil
        // The asynchronous world-map snapshot still needs these anchors.
        panel.close(recordChange:false,preserveAnchor:true)
        desktop.close(recordChange:false,preserveAnchor:true)
        roomWall.clear(preserveAnchor:true)
        liveWall.clear()
        portal.clear(recordChange:false,preserveAnchor:true)
        spatial.stop()
        materials.removeAll(); occluders.removeAll(); planes.removeAll()
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point=gesture.location(in:view)
        tap(at:point)
    }
    func tap(at point:CGPoint) {
        if voxelRequested {
            roomVoxel.tap(point)
            return
        }
        guard interactionReady else { return }
        if panel.visible,panel.immersive,panel.contains(point) { _=panel.hit(point);return }
        if liveWall.tap(point) { return }
        if roomWall.tap(point) { return }
        if desktop.tap(point) { return }
        if panel.visible && !panel.immersive { _=panel.hit(point);return }
        if measureMode != .none { addPoint(at:point) }
        else if spatial.active { spatial.tap(point,tracking:tracking) }
        else { select(at:point) }
    }

    @discardableResult func select(at point: CGPoint? = nil) -> Bool {
        guard prepared, tracking, !fatal else { status = "Aguarde o rastreamento estabilizar antes de selecionar."; return false }
        let position = point ?? CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        guard let query = view.raycastQuery(from:position, allowing:.existingPlaneGeometry, alignment:.vertical),
              let hit = view.session.raycast(query).first,
              let plane = hit.anchor as? ARPlaneAnchor,
              plane.classification != .door, plane.classification != .window,
              plane.extent.x > 0.25, plane.extent.z > 0.25 else {
            status = "Ainda não encontrei uma parede nesse ponto. Mostre também os cantos e tente de novo."; return false
        }
        clear(silent:true)
        spatial.active=false
        let root=SCNNode(); root.simdTransform=plane.transform
        let surface=SCNNode()
        if let frame=view.session.currentFrame {
            let localCamera=simd_inverse(plane.transform) * frame.camera.transform.columns.3
            surface.position.y=localCamera.y>=0 ? 0.025 : -0.025
        }
        root.addChildNode(surface)
        markers=SCNNode(); markers.position.y=surface.position.y*1.3; root.addChildNode(markers)
        let anchor=ARAnchor(name:"JarvisMeasuredWall",transform:plane.transform)
        worldAnchor=anchor; painted=root
        view.scene.rootNode.addChildNode(root); view.session.add(anchor:anchor)
        selected=true; comparing=false; history=[]; approved=false
        outline=[]; draft=[]; openings=[]; pointsCount=0; openingsCount=0
        measureMode = .outline
        status="Marque os cantos em ordem com a mira e Adicionar ponto. A parede ainda não foi pintada."
        notice="Exclua portas, janelas e armários antes de Aplicar. Regiões sem profundidade confiável ficam sem pintura."
        return true
    }

    /// Use meters directly, not ARKit's changing normalized texture coordinates.
    static func surface(_ outline: [SIMD2<Float>]) -> SCNGeometry? {
        let indices = WallBoundary.triangles(outline)
        guard !indices.isEmpty else { return nil }
        let vertices = outline.map { SCNVector3($0.x,0,$0.y) }
        let uv = outline.map { CGPoint(x:CGFloat($0.x),y:CGFloat($0.y)) }
        let normals = outline.map { _ in SCNVector3(0,1,0) }
        return SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),SCNGeometrySource(textureCoordinates:uv)],
                           elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
    }

    private func boundaries(for wall: ARPlaneAnchor) -> [WallEdge] {
        let origin = SIMD3<Float>(wall.transform.columns.3.x,wall.transform.columns.3.y,wall.transform.columns.3.z)
        let axisX = SIMD3<Float>(wall.transform.columns.0.x,wall.transform.columns.0.y,wall.transform.columns.0.z)
        let axisZ = SIMD3<Float>(wall.transform.columns.2.x,wall.transform.columns.2.y,wall.transform.columns.2.z)
        let inverse = simd_inverse(wall.transform)
        let center = SIMD2<Float>(wall.center.x,wall.center.z)
        var edges: [WallEdge] = []
        for other in planes.values where other.identifier != wall.identifier {
            guard other.classification == .ceiling || other.classification == .floor || other.classification == .wall else { continue }
            // Only planes whose measured footprint reaches this wall define a corner.
            let footprint = other.geometry.boundaryVertices.map { inverse * other.transform * SIMD4<Float>($0.x,$0.y,$0.z,1) }
            guard !footprint.isEmpty,
                  (footprint.map { $0.y }.min() ?? 1) <= 0.25,
                  (footprint.map { $0.y }.max() ?? -1) >= -0.25 else { continue }
            let n = SIMD3<Float>(other.transform.columns.1.x,other.transform.columns.1.y,other.transform.columns.1.z)
            let p = SIMD3<Float>(other.transform.columns.3.x,other.transform.columns.3.y,other.transform.columns.3.z)
            var normal = SIMD2<Float>(simd_dot(n,axisX),simd_dot(n,axisZ))
            let length = simd_length(normal)
            guard length > 0.5 else { continue }
            normal /= length
            var offset = simd_dot(n,origin-p)/length
            if simd_dot(normal,center)+offset < 0 { normal = -normal; offset = -offset }
            edges.append(WallEdge(normal:normal,offset:offset,ceiling:other.classification == .ceiling))
        }
        return edges
    }

    func applyMeasuredMaterial67(to node:SCNNode) {if let measuredMaterial67 {_=measuredMaterial67.apply(to:node)}}
    private var measuredMaterial67:SurfaceMaterialReady67?
    private var colorArmed = false
    private var colorBusy = false
    private var colorGeneration = UUID()
    private var colorGesture = ColorCarryGesture()
    private var colorFistMenu = SpatialFistMenuGesture()
    private var colorSamples: [(Double, CameraSwatch)] = []
    private var lastColor: CameraSwatch?
    private var holdingColor = false
    private var lastColorPoint: (CGPoint, Double)?
    var onSampledLight: ((String) -> Void)?

    fileprivate func cancelColorTransfer(refresh: Bool = true) {
        guard colorArmed else { return }
        if colorBusy { liveWall.cancel() }
        colorGeneration = UUID();colorArmed = false;colorBusy = false;holdingColor = false
        hands.samplingColor = false;hands.carriedColor = nil
        colorGesture = ColorCarryGesture();colorFistMenu = SpatialFistMenuGesture();colorSamples.removeAll();lastColorPoint = nil
        creationMessageTimer?.cancel();creationMessage = ""
        if refresh, started, foreground, !stopped { run() }
    }

    private func handleColor(_ action: ColorTransferCommand) {
        switch action {
        case .pick:
            cancelCreation();cancelColorTransfer(refresh:false)
            cancelLiveWallCapture();roomWall.cancelPaint();endManualWallInput()
            realLife.setMode(.vision)
            if realLife.paused { realLife.setPaused(false) }
            panel.close(recordChange:false)
            panel.hand(nil);_=desktop.hand(nil);spatial.hand(nil);_=portal.hand(nil)
            realLife.ambientHand(nil,size:view.bounds.size,blocked:true)
            colorArmed = true;hands.samplingColor = true
            run()
            showCreationMessage("Mire o círculo na parede, roupa ou objeto. Feche a pinça para copiar. Punho fechado abre ferramentas.",hold:true)
        case .cancel:
            cancelColorTransfer()
            showCreationMessage("Conta-gotas fechado.")
        case .paint:
            guard let color = lastColor, holdingColor || !colorArmed else {
                showCreationMessage("Diga pega a cor da blusa e faça a pinça primeiro.");return
            }
            let aim = lastColorPoint.flatMap { ProcessInfo.processInfo.systemUptime-$0.1 < 0.45 ? $0.0 : nil }
                ?? CGPoint(x:view.bounds.midX,y:view.bounds.midY)
            if !colorArmed { colorArmed = true;holdingColor = true;hands.samplingColor = true;hands.carriedColor = color.uiColor;run() }
            dropColor(color, at:aim, allowLight:false)
        case .light:
            guard let color = lastColor, holdingColor || !colorArmed else {
                showCreationMessage("Pegue uma cor primeiro.");return
            }
            cancelColorTransfer()
            onSampledLight?(color.style)
        }
    }

    private func handleColorHand(_ sample: SpatialHandSample?) -> Bool {
        guard colorArmed else { return false }
        let time = sample?.time ?? ProcessInfo.processInfo.systemUptime
        if colorFistMenu.update(closed:sample.map { $0.closedFist },time:time) {
            fistMenu=colorFistMenu
            cancelColorTransfer()
            if interactionReady { panel.open(.creation,tracking:true) }
            else { showCreationMessage("Mão livre. Cor guardada. Diga cores e gestos para abrir as ferramentas.") }
            hands.showProgress(0)
            return true
        }
        guard !colorBusy else { return true }
        colorSamples.removeAll { time-$0.0 > 0.33 }
        if let sample {
            lastColorPoint = (sample.point, time)
            if let swatch = sample.cameraSwatch, !holdingColor { colorSamples.append((time,swatch)) }
        }
        let event = colorGesture.update(ratio:sample?.closedFist == true ? .nan : sample?.ratio ?? .nan,time:time)
        switch event {
        case .pick?:
            guard let swatch = CameraSwatch.representative(colorSamples.map { $0.1 }), colorSamples.count >= 2 else {
                colorGesture = ColorCarryGesture()
                showCreationMessage("Abra a pinça e mantenha o círculo sobre a cor que quer copiar.",hold:true)
                return true
            }
            lastColor = swatch;holdingColor = true;hands.carriedColor = swatch.uiColor
            showCreationMessage("Cor \(swatch.style) na mão. Abra a pinça na parede. Punho fechado abre ferramentas.",hold:true)
        case .drop?:
            if holdingColor, let color = lastColor, let point = sample?.point { dropColor(color,at:point) }
        case nil: break
        }
        return true
    }

    private func dropColor(_ color: CameraSwatch, at point: CGPoint, allowLight: Bool = true) {
        guard !colorBusy else { return }
        if allowLight, interactionReady, realLife.workbench.lightTarget(at:point) {
            cancelColorTransfer()
            onSampledLight?(color.style)
            return
        }
        let token = colorGeneration
        let didPaint: (Bool) -> Void = { [weak self] painted in
            guard let self, self.colorGeneration == token else { return }
            self.colorBusy = false
            if painted {
                self.cancelColorTransfer()
                self.showCreationMessage("Cor da amostra aplicada à parede.")
            } else {
                self.showCreationMessage("Cor guardada. Mostre uma parede e repita a pinça, ou diga aplique essa cor na parede.",hold:true)
            }
        }
        guard !recoveryBusy, interactionReady else { didPaint(false);return }
        if tracking, roomWall.applySwatch(color, at:point) {
            liveWall.clear();spatial.markDirty();didPaint(true);return
        }
        colorBusy = true
        liveWall.applySwatch(color, at:point) { [weak self] ok in
            if ok { self?.roomWall.clearPaint() }
            didPaint(ok)
        }
    }

    private var pendingCreation:LiveCreation?
    private var creationTimeout:Task<Void,Never>?
    private var creationMessageTimer:Task<Void,Never>?
    @Published private(set) var creationMessage=""
    private var groundLock=LiveGroundLock()
    private var lastGroundProbe=0.0

    private func showCreationMessage(_ text:String, spoken:Bool=true, hold:Bool=false) {
        creationMessageTimer?.cancel()
        creationMessage=text
        if spoken { feedback(text) }
        if !hold {
            creationMessageTimer=Task { [weak self] in
                try? await Task.sleep(for:.seconds(5))
                if !Task.isCancelled { self?.creationMessage="" }
            }
        }
    }
    fileprivate func cancelCreation() {
        creationTimeout?.cancel();creationTimeout=nil
        guard pendingCreation != nil else { return }
        pendingCreation=nil;groundLock=LiveGroundLock();creationMessage=""
        if started && foreground && !stopped { run() }
    }
    private func beginCreation(_ recipe:LiveCreation) {
        cancelCreation()
        modelSelectionTask?.cancel();spatial.placing=false
        if spatial.objectCount>=6 && !spatial.recovering && tracking {
            showCreationMessage("Já há seis objetos. Remova um antes de criar outro.");return
        }
        cancelRoomRecovery();endManualWallInput();cancelLiveWallCapture()
        pendingCreation=recipe;lastGroundProbe = -.infinity
        // Never stamp street coordinates into the bedroom archive. Keep a located room's current session.
        let reset = initialMap != nil && (!tracking || spatial.recovering || view.session.currentFrame.map {
            if case .normal=$0.camera.trackingState { return false };return true
        } != false)
        if reset {
            recoveryTimer?.cancel();recoveryTimer=nil;scanTask?.cancel();scanTask=nil;scanning=false
            explicitEnvironmentSelection=false;forestWanted=false;portalRequested=false;portalGunArmed=false;gameRequested=false;forestGame.stop()
            desktop.close(recordChange:false);panel.close(recordChange:false);portal.clear(recordChange:false)
            roomWall.clear();liveWall.clear();spatial.suspendSavedMap();savedMapSuspended=true;initialMap=nil
            projectionContinuity.reset();poseStability.reset();planes.removeAll()
            occluders.values.forEach{$0.removeFromParentNode()};occluders.removeAll()
            tracking=false;interactionReady=false
        }
        run(reset:reset)
        showCreationMessage(recipe.onTable ? "Mostre um trecho livre da mesa.":"Aponte para um trecho livre do chão.",spoken:false,hold:true)
        creationTimeout=Task { [weak self] in
            try? await Task.sleep(for:.seconds(20))
            guard !Task.isCancelled,let self,self.pendingCreation != nil else { return }
            self.cancelCreation()
            self.showCreationMessage(recipe.onTable ? "Não confirmei a superfície da mesa. Mostre o tampo e repita.":"Não confirmei espaço no chão. Aponte um pouco mais para baixo e repita o pedido.")
        }
    }
    private func updateCreation(_ frame:ARFrame,stable:Bool) {
        guard let recipe=pendingCreation else { return }
        guard stable && !comparing && !spatial.recovering else { groundLock=LiveGroundLock();return }
        guard frame.timestamp-lastGroundProbe>=0.10 else { return }
        lastGroundProbe=frame.timestamp
        guard let hit=spatial.liveFloor(recipe,camera:frame.camera.transform) else { groundLock=LiveGroundLock();return }
        let p=hit.0.columns.3
        guard groundLock.accepts(hit.1,SIMD3(p.x,p.y,p.z),at:frame.timestamp) else { return }
        cancelCreation()
        do {
            try spatial.placeLive(recipe,at:hit)
            if let subject = recipe.searchSubject {
                let response = realLife.visualMemory.perform(.search(subject))
                showCreationMessage((recipe.onTable ? "Robô na mesa. ":"Robô no chão. ") + response)
                return
            }
            showCreationMessage("\(recipe.shape.title) \(recipe.onTable ? "na mesa" : "no chão"). Altura de \(recipe.cm) centímetros.")
        } catch { showCreationMessage(error.localizedDescription) }
    }
    private var modelSelectionTask:Task<Void,Never>?
    private func chooseTheme(_ theme:SpatialTheme) {
        modelSelectionTask?.cancel()
        guard !theme.libraryModels.isEmpty else { spatial.setTheme(theme);prepareObjectPlacement();return }
        modelSelectionTask=Task { @MainActor in
            do {
                status="Preparando \(theme.title)…"
                for id in theme.libraryModels where !SpatialAssets.isBundled(id) { try await SpatialCloudLibrary.shared.ensure(id) }
                try Task.checkCancellation();guard !stopped else { return }
                spatial.setTheme(theme);prepareObjectPlacement()
            } catch is CancellationError {} catch { status="Não consegui baixar o cenário. Os cenários locais continuam disponíveis." }
        }
    }
    private func chooseModel(_ id:String) {
        portalGunArmed=false;portalTrigger.reset()
        modelSelectionTask?.cancel()
        if SpatialAssets.isBundled(id) { spatial.setModel(id);prepareObjectPlacement();return }
        modelSelectionTask=Task { @MainActor in
            do {
                status="Carregando modelo da biblioteca…"
                try await SpatialCloudLibrary.shared.ensure(id)
                try Task.checkCancellation()
                guard !stopped else { return }
                spatial.setModel(id);prepareObjectPlacement()
            } catch is CancellationError {} catch { status="Não consegui baixar este modelo. Os modelos locais continuam disponíveis." }
        }
    }
    func apply(_ command: WallARCommand) {
        if realLife.mega70.conjuring71 {
            switch command {case .headset,.lens:break;default:realLife.mega70.stop()}
        }
        if case .reference68(let text)=command {handleReference68(text);return}

        if command == .handTools {
            cancelColorTransfer()
            realLife.setMode(.vision)
            panel.open(.creation,tracking:interactionReady)
            return
        }
        if case .solarVisor(let action) = command {
            switch action {
            case .arm:
                cancelColorTransfer(refresh:false)
                realLife.setMode(.vision)
                if realLife.paused { realLife.setPaused(false) }
                realLife.sky.armSolarVisor()
                feedback("Use a imagem da câmera. Faça a pinça sobre o Sol quando ele estiver marcado.")
            case .daylight:
                realLife.sky.visor.daylight()
                feedback("Modo luz.")
            }
            return
        }
        if case .colorTransfer(let action) = command {
            handleColor(action);return
        }
        if command.requiresSpatialWorkspace { cancelColorTransfer() }
        if recoveryBusy {
            if case .createHere = command { showCreationMessage("Aguarde a troca de mapa e repita o pedido.") }
            return
        }
        if case .createHere(let recipe)=command { realLife.setMode(.vision);beginCreation(recipe);return }
        if command.requiresSpatialWorkspace { cancelCreation() }
        if command.requiresSpatialWorkspace { realLife.setMode(.vision);spatial.rememberScene=true;spatial.markDirty() }
        switch command {
        case .createHere, .colorTransfer, .solarVisor, .handTools, .reference68:break
        case .creationHelp:
            cancelCreation()
            showCreationMessage("Posso montar um robô, uma árvore ou uma luminária de 10 a 300 centímetros. Diga, por exemplo, cria um robô azul de 80 centímetros.")
        case .forestGame(let action):
            switch action {
            case "start": desiredCyberpunk=false;roomWall.selectCyberpunk(false);panel.close();spatial.placing=false;gameRequested=true;portalGunArmed=false;setRoomForest(true);if roomWall.aligned { forestGame.start(room:roomWall);run() }
            case "pause": forestGame.pause(true);feedback("Jogo pausado.")
            case "resume": portalGunArmed=false;portalTrigger.reset();forestGame.pause(false);feedback("Jogo retomado.")
            case "score": forestGame.showScore()
            default: gameRequested=false;forestGame.stop();run();feedback("Jogo encerrado.")
            }
        case .doorPortal: armDoorPortal()
        case .roomCyberpunk(let value):
            desiredCyberpunk=true
            if value { panel.close(recordChange:false);roomWall.selectCyberpunk(true);setRoomForest(true);if roomWall.aligned,let door=roomWall.cyberDoorway { _=portal.placeDoorway(door) } }
            else { setRoomForest(false) }
        case .roomForest(let value): if value { desiredCyberpunk=false;roomWall.selectCyberpunk(false) };setRoomForest(value)
        case .registerForest: registrationRestarted=false;beginForestRegistration(force:true)
        case .portal: beginPortal()
        case .closePortal: portalGunArmed=false;portalTrigger.reset();cancelLiveWallCapture();portal.clear();setRoomForest(false,announce:false);run();feedback("Portal fechado.")
        case .calibrate: if voxelRequested || forestWanted || portalGunArmed || gameRequested { registrationRestarted=false;beginForestRegistration(force:true) } else { calibrateCurrentRoom() }
        case .effects: panel.openEffectsRadial(tracking:interactionReady)
        case .roomSetup:
            cancelLiveWallCapture();roomWall.cancelPaint()
            if roomWall.prepare() { roomWall.resetSource();roomSetupPresented=true }
            else { notice=roomWall.status;feedback(notice) }
        case .roomWall(let style):
            portalRequested=false
            if roomWall.aligned { roomWall.arm(style);notice=roomWall.status }
            else { beginHandsFreeWall(style) }
        case .roomClear: cancelLiveWallCapture();roomWall.clearPaint();liveWall.clear();notice="Pintura removida."
        case .open: break
        case .headset(let enabled): setHeadset(enabled)
        case .recover: panel.close(recordChange:false);retryLocalization();feedback(status)
        case .lens(let ultra): selectLens(ultra:ultra)
        case .scanSurface: toggleScan()
        case .addObject: spatial.addAnother()
        case .undoPoint: undoPoint()
        case .refreshLibrary:
            Task { [weak self] in
                await SpatialCloudLibrary.shared.refresh(force:true)
                guard let self,!self.stopped else { return }
                self.panel.showResult(SpatialCloudLibrary.shared.status)
            }
        case .remoteHybrid(let enabled): remote.enabled=enabled;feedback(enabled ? remote.status : "Controle desligado. Gestos nas duas mãos.")
        case .remoteKeyboard(let enabled): remote.keyboardPointer=enabled;feedback(remote.status)
        case .signHand(let hand): remote.signHand=hand;feedback("Sinais na mão "+hand.title.lowercased()+".")
        case .keyboard(let show):
            if show && !desktop.visible { desktop.open(tracking:tracking) }
            desktop.showKeyboard(show);feedback(show ? "Teclado projetado na janela do computador." : "Teclado recolhido.")
        case .select:
            if select() { feedback("Marque os cantos da parede e as áreas que devem ficar livres.") }
            else { feedback(status) }
        case .finish(let value):
            if roomWall.aligned,value == .white,!selected { roomWall.arm("white");notice=roomWall.status;return }
            if value == .white,!selected { beginHandsFreeWall("white");return }
            let old = finish
            finish = value
            if selected && approved {
                if old != value { history.append(old); if history.count > 20 { history.removeFirst() } }
                painted?.childNodes.first?.geometry?.materials = [materials[value] ?? WallMaterials.make(value)]
                comparing = false; setVisible(tracking)
                status = "\(value.title) aplicado à mesma parede."
                feedback(status)
            } else {
                status="\(value.title) escolhido. Marque a parede e as exclusões; depois toque em Aplicar."
                feedback(status)
            }
        case .undo:
            guard let previous = history.popLast() else { feedback("Não há outra cor para desfazer nesta parede."); return }
            finish = previous; painted?.childNodes.first?.geometry?.materials = [materials[previous] ?? WallMaterials.make(previous)]
            comparing = false; setVisible(tracking); status = "Voltei para \(previous.title)."; feedback(status)
        case .clear: cancelColorTransfer();roomWall.clearPaint();liveWall.clear();clear(); feedback("Pintura removida.")
        case .compare: comparing.toggle(); setVisible(tracking && !comparing); status = comparing ? "Parede original." : "Pintura AR." 
        case .panel(let module): panel.open(module,tracking:interactionReady && spatial.restoredPanel == nil)
        case .navigate(let text): panel.interpret(text)
        case .measure: beginOutline()
        case .point: addPoint()
        case .opening: beginOpening()
        case .approve: confirm()
        case .theme(let theme): measureMode = .none;endManualWallInput();cancelLiveWallCapture();chooseTheme(theme)
        case .interact: spatial.interact()
        case .removeObject: spatial.removeSelected()
        case .model(let id): measureMode = .none;endManualWallInput();cancelLiveWallCapture();chooseModel(id)
        case .resizeObject(let factor): spatial.resizeSelected(factor)
        case .moveObject(let x,let z): spatial.moveSelected(x:x,z:z)
        case .saveMap:
            if savedMapSuspended { spatial.approveLiveMapReplacement();savedMapSuspended=false;feedback("Vou salvar este ambiente como o mapa atual.") }
            spatial.saveMap()
        case .room(let name): spatial.chooseRoom(name)
        case .desktop: desktop.open(tracking:interactionReady && spatial.restoredDesktop == nil)
        case .wristMenu: cancelColorTransfer();panel.openWristMenu(tracking:interactionReady)
        case .character(let action):
            if spatial.creatureCommand(action) { notice=spatial.status;return }
            if action == "walk" { spatial.walk() }
            else if action == "stop" { spatial.stopMoving() }
            else if action == "run" { spatial.walk(running:true) }
            else if action == "impact" { requestWallAttack() }
            else if action == "repair" { repairWall() }
            else { spatial.animate(action) }
        case .close: break
        }
    }

    private func handleReference68(_ text:String) {
        guard let action=LocalWorkspace68.parse(text) else{return}
        if action == .forgetReference {reference68.forget();run();return}
        if action == .recover {
            guard !referenceApplying68 else{return}
            if reference68.startSearch(at:ProcessInfo.processInfo.systemUptime) {run()}
            return
        }
        guard action == .remember,!referenceApplying68 else{return}
        referenceTask68?.cancel()
        let own=referenceEpoch68
        referenceTask68=Task { [weak self] in
            guard let self else{return}
            let world=self.spatial.referenceWorldID68
            let anchor=await self.reference68.capture(view:self.view,world:world,localized:self.interactionReady && self.roomWall.aligned && !self.scanning)
            guard !Task.isCancelled,!self.stopped,self.referenceEpoch68==own,self.spatial.referenceWorldID68==world,let anchor else{return}
            for old in self.view.session.currentFrame?.anchors ?? [] where old.name==RoomReference68.name {self.view.session.remove(anchor:old)}
            self.view.session.add(anchor:anchor);self.spatial.markDirty();self.spatial.saveMap(force:true)
        }
    }
    private func restoreReference68(_ delta:simd_float4x4) {
        guard !referenceApplying68,let record=reference68.record else{return}
        // If the same map already recovered normally, don't move its origin again.
        if tracking,projectionContinuity.localizedOnce,!spatial.recovering,!savedMapSuspended {
            notice="Referência encontrada. O quarto já está localizado; mantive o alinhamento atual.";feedback(notice);run();return
        }
        referenceApplying68=true;let own=referenceEpoch68
        referenceTask68=Task { [weak self] in
            guard let self else{return}
            defer {self.referenceApplying68=false}
            do {
                let archive=try await Task.detached(priority:.utility){try SpatialArchive.load()}.value
                guard !Task.isCancelled,!self.stopped,self.foreground,self.referenceEpoch68==own,archive?.world==record.world else {
                    self.notice="A referência pertence a outro mapa. Cadastre novamente depois de alinhar o quarto.";self.run();return
                }
                // Load records only after matching the private map identity.
                self.spatial.stopMoving();self.panel.close(recordChange:false);self.desktop.close(recordChange:false);self.portal.clear(recordChange:false);self.roomWall.clear()
                self.spatial.resetLiveScene(newWorld:false)
                let resume=self.environmentRequested || archive?.rememberScene == true
                guard let map=try await self.spatial.loadMap(mappingOnly:!resume,resumeRememberedScene:resume),self.spatial.referenceWorldID68==record.world else {self.run();return}
                guard !Task.isCancelled,!self.stopped,self.foreground,self.referenceEpoch68==own else{return}
                self.view.session.setWorldOrigin(relativeTransform:delta)
                self.initialMap=nil;self.savedMapSuspended=false;self.mapStarted=true
                self.poseStability.reset();self.tracking=false;self.interactionReady=false;self.projectionContinuity.reset();self.realLife.clearDetectionMemory68()
                for anchor in map.anchors where !(anchor is ARImageAnchor) {self.view.session.add(anchor:anchor)}
                self.recoveryTimer?.cancel();self.recoveryTimer=nil;self.localizationTimedOut=false
                self.run();self.notice="Referência reconhecida. Conferindo as âncoras do quarto antes de liberar os objetos.";self.feedback(self.notice)
            } catch {self.notice="Não consegui recuperar a referência. O mapa salvo foi preservado.";self.run();self.feedback(self.notice)}
        }
    }

    func feedback(_ text: String) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastFeedback > 0.8 else { return }
        lastFeedback = now; onFeedback?(text)
    }
    private func clear(silent: Bool = false) {
        if let anchor = worldAnchor { view.session.remove(anchor:anchor) }
        worldAnchor = nil; painted?.removeFromParentNode(); painted = nil;measuredMaterial67=nil
        selected=false; approved=false; comparing=false; history.removeAll()
        measureMode = .none; outline=[]; draft=[]; openings=[]; paintRevision += 1
        depthEvidence=WallDepthEvidence(); pointsCount=0; openingsCount=0; measuredArea=0; measurement=""
        if !silent { status = "Pintura removida. Escolha outra parede." }
    }
    private func setVisible(_ visible: Bool) {
        // No fade, camera tween, flashing reticle or screen-space fallback.
        // Gate has a dwell time, preventing normal/limited oscillation flicker.
        painted?.isHidden = !visible
        spatial.setVisible(visible)
        panel.setTracking(visible)
        roomWall.setTracking(visible,preserveProjection:foreground && projectionContinuity.localizedOnce && !comparing)
        liveWall.setTracking(visible)
        if !visible { hands.showProgress(0) }
    }

    fileprivate func pollFrame() {
        guard foreground,!stopped,!fatal,let frame=view.session.currentFrame else { return }
        receive(frame)
    }
    func session(_ session: ARSession, didUpdate frame: ARFrame) { receive(frame) }
    private func receive(_ input: ARFrame) {
        guard foreground,!stopped,!fatal else{return}
        let current=view.session.currentFrame
        let frame=current.flatMap{$0.timestamp>input.timestamp ? $0:nil} ?? input
        guard frameInput.accept(frame.timestamp) else{return}
        if headset {onHeadsetCamera72?(frame)}
        updateRecognitionPriority()
        hands.update(frame,view:view,enabled:!webWindowVisible && !fatal && !roomWall.matching && !roomSetupPresented)
        // A street scene can never match the saved bedroom. Its live 2D pixels remain valid.
        realLife.frame(frame,view:view)
        let megaStable:Bool
        if case .normal=frame.camera.trackingState {megaStable=true} else{megaStable=false}
        powers70?.frame(time:frame.timestamp,stable:megaStable)
        let jutsuActive=powers70?.jutsuEnabled71==true
        let jutsuReady=jutsuActive && megaStable && !realLife.paused && !realLife.mode.capturesHands && !webWindowVisible && !fatal && !roomSetupPresented && !realLife.mega70.configuration
        if jutsuActive && !jutsuReady {powers70?.suspend()}
        visualSeals73.update(frame,view:view,enabled:jutsuReady)
        spatial.aimScout(at: realLife.visualMemory.target, frame: frame) {
            realLife.visualMemory.measuredSearchPoint(frame: frame, view: view)
        }
        guard !recoveryBusy else { return }
        // Reading existing anchor poses is distinct from scanning surfaces or
        // rebuilding meshes. This also recovers callbacks hidden by a renderer.
        receiveTrackedAnchors(frame.anchors)
        if reference68.tick(at:frame.timestamp) {run()}
        if reference68.searching,!referenceApplying68,case .normal=frame.camera.trackingState {
            for image in frame.anchors.compactMap({$0 as? ARImageAnchor}) {
                if let delta=reference68.observe(image,at:frame.timestamp) {restoreReference68(delta);break}
            }
        }

        let normal: Bool,transient: Bool
        switch frame.camera.trackingState {
        case .normal: normal=true;transient=false
        case .limited(.insufficientFeatures),.limited(.excessiveMotion): normal=false;transient=true
        default: normal=false;transient=false
        }
        let pose=frame.camera.transform
        let stablePose=poseStability.update(position:SIMD3(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z),forward:SIMD3(pose.columns.2.x,pose.columns.2.y,pose.columns.2.z),time:frame.timestamp)
        let good = gate.update(normal:normal,at:frame.timestamp,transient:transient)
        nearFieldOcclusion.update(frame,enabled:good && !comparing)
        interactionReady=good && normal && stablePose
        let readiness=spatial.readiness(cameraStable:good),worldReady=readiness.localized
        let projected=projectionContinuity.update(localized:worldReady || (good && roomWall.aligned))
        if desktopResume.consume(cameraStable:interactionReady,savedWindowPending:spatial.restoredDesktop != nil) {
            desktop.open(tracking:true);desktop.resize(desktopResumeScale/0.7)
            notice="Esse mapa antigo não tinha a janela do PC. Ela foi reaberta à sua frente."
        }
        if realLife.mode != .vision || projected { if coaching.isActive { coaching.setActive(false,animated:false) } }
        else if coaching.isActive == good { coaching.setActive(!good,animated:true) }
        if good && !spatial.recovering { recoveryTimer?.cancel();recoveryTimer=nil;localizationTimedOut=false }
        // Extend the visual map once after walking into another area and stopping.
        // This does not restart surface reconstruction or update meshes per frame.
        spatial.persistenceTick(frame,allowExpansion:interactionReady)
        spatial.setVisible(projected && !comparing && !realLife.exclusiveJutsu72 && !voxelRequested)
        if voxelRequested {
            roomVoxel.update(roomPose: roomWall.pose, frame: frame,
                             available: good && normal && projected && !roomRegistering && !roomWall.matching &&
                                        !headset && !comparing && !realLife.exclusiveJutsu72)
        }
        updateCreation(frame,stable:interactionReady && projected)
        if good && normal && !comparing {
            if scanning { spatial.validateSupports(frame) }
            else { spatial.reuseLocalizedSupports() }
        }
        if good && !comparing && !realLife.exclusiveJutsu72 { spatial.stepSimulation(frame.timestamp);roomWall.frameCyberpunk(frame) }
        panel.setTracking(panel.wristMenu ? interactionReady : readiness.panelReady)
        desktop.setTracking(readiness.desktopReady)
        roomWall.setTracking(good && !realLife.exclusiveJutsu72,preserveProjection:projected && !comparing && !realLife.exclusiveJutsu72)
        liveWall.setTracking(good)
        portal.frame(frame,stable:interactionReady && !realLife.exclusiveJutsu72)
        forestGame.frame(time:frame.timestamp,stable:interactionReady && !realLife.exclusiveJutsu72 && roomWall.forestActive && !panel.visible && !spatial.placing)
        if !realLife.exclusiveJutsu72,gameRequested,roomWall.aligned,!forestGame.enabled { forestGame.start(room:roomWall);run() }
        if !realLife.exclusiveJutsu72,interactionReady,forestWanted,roomWall.aligned,!roomWall.forestActive { setRoomForest(true,announce:false) }
        // Vision's 2D skeleton does not need a mapped room or an active module.
        // Spatial actions remain gated in onSample above, separately from drawing.
        if headset { onHeadsetFrame?(frame) }
        remote.render(in:view,enabled:interactionReady && !webWindowVisible && !fatal && !roomWall.matching && !roomSetupPresented)
        if tracking != worldReady {
            if !good && !projectionContinuity.localizedOnce { spatial.requireSurfaceConfirmation() }
            tracking = worldReady;painted?.isHidden = !projected || comparing
            if !worldReady { armRecoveryTimer() }
            status = worldReady ? (selected ? "Parede fixada. Pode mudar o material por voz." : scanning ? "Lendo novas superfícies." : "Mapa localizado e referências recuperadas.") : "Recuperando as referências do mapa. Mostre o ambiente salvo."
        }
        if good,spatial.recovering {
            let text="Câmera estável · recuperando \(spatial.pendingReferenceCount) referências salvas."
            if status != text { status=text };armRecoveryTimer()
        }
        if good,spatial.objectCount>0,!spatial.supportsConfirmed { status=spatial.persistenceStatus }
        if !environmentRequested,entryReadiness.update(scanFinished:entryScanFinished && !scanning,surfaces:liveWall.capturedSurfaces,localized:worldReady) {
            status="Pronto. Escolha um ambiente por voz ou pelo catálogo."
            feedback(status)
        }
        if scanning && approved && good && frame.timestamp-lastDepthUpdate>0.5 { updateDepth(frame) }
        cameraFrames += 1
        if frame.timestamp-lastMetric >= 1 {
            let fps = performance.sample()
            if headset {
                if normal && stablePose { headsetStatus=spatial.recovering ? "Câmera ativa · mostre o cômodo salvo" : "AR · câmera ativa" }
                else if normal { headsetStatus="Câmera ativa · estabilizando movimento" }
                else {
                    switch frame.camera.trackingState {
                    case .limited(.insufficientFeatures):headsetStatus="Aponte para cantos com boa luz"
                    case .limited(.excessiveMotion):headsetStatus="Mova a cabeça mais devagar"
                    case .limited(.relocalizing):headsetStatus="Câmera ativa · reconhecendo cômodo"
                    default:headsetStatus="Câmera ativa · iniciando rastreamento"
                    }
                }
                NSLog("[SpatialVR] normal=%d stable=%d recovering=%d renderedFPS=%d",normal ? 1 : 0,stablePose ? 1 : 0,spatial.recovering ? 1 : 0,fps)
            }
            if scanning { spatial.recordPerformance(fps:fps,frame:frame,handLatencyMS:hands.latencyMS,handFound:hands.hasHand,handDepth:hands.hasDepth) }
            let mode=scanning ? "leitura temporária" : "ambiente fixo"
            metrics = fps > 0 ? "\(fps) FPS · \(mode)" : mode
            lastMetric = frame.timestamp; cameraFrames = 0
            let thermal = ProcessInfo.processInfo.thermalState
            if thermal == .critical {
                fatal = true;frameLink?.isPaused=true;interactionReady=false;tracking=false; setVisible(false); videoRunning=false;view.session.pause(); view.isPlaying = false;view.rendersContinuously=false
                status = "iPhone quente. AR pausado; feche e deixe o aparelho esfriar."; return
            }
            spatial.setThermal(thermal)
            view.preferredFramesPerSecond = thermal == .serious || ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
            frameLink?.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:Float(view.preferredFramesPerSecond),preferred:Float(view.preferredFramesPerSecond))
            if thermal == .serious { notice = "iPhone aquecendo: renderização limitada a 30 FPS." }
            if let estimate = frame.lightEstimate {
                let target = CGFloat(min(600,max(120,estimate.ambientIntensity * 0.35)))
                stableLight += (target-stableLight)*0.12; light.intensity = stableLight
            }
        }
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { update(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { update(anchors) }
    func roomRecordForRestoration(_ saved:SpatialScannedRoomRecord)->SpatialScannedRoomRecord {
        var current=saved
        if let explicitEnvironmentSelection {
            current.forest=explicitEnvironmentSelection
            if let desiredCyberpunk { current.cyberpunk=desiredCyberpunk }
            if !explicitEnvironmentSelection { current.kitchen=false }
        }
        return current
    }
    func receiveTrackedAnchors(_ anchors:[ARAnchor]) { update(anchors) }
    private func update(_ anchors: [ARAnchor]) {
        guard !stopped else { return }
        for anchor in anchors {
            if anchor.identifier == worldAnchor?.identifier { worldAnchor=anchor; painted?.simdTransform = anchor.transform }
            if let plane = anchor as? ARPlaneAnchor {
                if scanning || planes[plane.identifier] == nil {
                    planes[plane.identifier]=plane;spatial.update(plane)
                    if scanning && approved && (plane.classification == .door || plane.classification == .window) { refreshAutomaticOpenings() }
                }
                continue
            }
            if let mesh=anchor as? ARMeshAnchor {
                liveWall.remember(mesh)
                if roomRegistering,roomMeshes[mesh.identifier] != nil || roomMeshes.count<64 { roomMeshes[mesh.identifier]=mesh;roomMeshRevision74 &+= 1 }
                continue
            }
            panel.update(anchor)
            desktop.update(anchor)
            liveWall.update(anchor)
            portal.update(anchor)
            powers70?.update(anchor)
            if let saved=spatial.restoredPortal,saved.anchor==anchor.identifier {
                if portal.restore(saved,anchor:anchor) { spatial.restoredPortal=nil }
            }
            roomWall.update(anchor)
            if let saved=spatial.restoredScannedRoom,saved.anchor==anchor.identifier {
                if !roomWall.restore(roomRecordForRestoration(saved),anchor:anchor) { notice=roomWall.status } else { portal.rebindRoom() }
                spatial.restoredScannedRoom=nil
            }
            if let saved=spatial.restoredDesktop,saved.anchor==anchor.identifier {
                desktop.restore(saved,anchor:anchor);spatial.restoredDesktop=nil
            }
            if let saved=spatial.restoredPanel,saved.anchor==anchor.identifier {
                panel.restore(saved,anchor:anchor);spatial.restoredPanel=nil
            }
            spatial.update(anchor)
        }
    }
    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors {
            if anchor is ARMeshAnchor,roomMeshes.removeValue(forKey:anchor.identifier) != nil {roomMeshRevision74 &+= 1}
            if !scanning && anchor is ARPlaneAnchor { continue }
            spatial.remove(anchor)
            planes.removeValue(forKey:anchor.identifier)
            occluders.removeValue(forKey:anchor.identifier)?.removeFromParentNode()
            meshUpdated.removeValue(forKey:anchor.identifier)
        }
    }
    func sessionWasInterrupted(_ session: ARSession) {
        view.isPlaying=false;view.rendersContinuously=false
        interactionReady=false;poseStability.reset()
        spatial.requireSurfaceConfirmation()
        tracking = false; _ = gate.update(normal:false,at:0); setVisible(false)
        status = "AR interrompido. A pintura reaparece após recuperar a posição."
    }
    func sessionInterruptionEnded(_ session: ARSession) { if foreground { run() } }
    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }
    func session(_ session: ARSession,cameraDidChangeTrackingState camera: ARCamera) {
        switch camera.trackingState {
        case .normal: break // Only the stable frame gate ends recovery.
        case .limited(.insufficientFeatures),.limited(.excessiveMotion):
            // The frame gate tolerates a short hand occlusion, without resetting Vision.
            if !tracking { armRecoveryTimer() }
        default:
            interactionReady=false;poseStability.reset()
            spatial.requireSurfaceConfirmation()
            tracking=false;_ = gate.update(normal:false,at:0);setVisible(false)
            status="Relocalizando. Volte ao ambiente anterior e mostre o piso e detalhes das paredes."
            armRecoveryTimer()
        }
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        frameLink?.isPaused=true;tracking=false
        view.isPlaying=false;view.rendersContinuously=false
        interactionReady=false
        fatal = true; setVisible(false); status = "AR indisponível: \(error.localizedDescription). Feche e reabra este modo."
    }

    private func updateOccluder(_ anchor: ARMeshAnchor) {
        let now = ProcessInfo.processInfo.systemUptime
        let interval=hands.hasHand && tracking ? 1.5 : 0.5
        guard now-(meshUpdated[anchor.identifier] ?? 0) > interval else { return }
        guard occluders[anchor.identifier] != nil || occluders.count < 48 else { return }
        guard pendingMeshes.count < 4, !pendingMeshes.contains(anchor.identifier) else { return }
        meshUpdated[anchor.identifier] = now
        pendingMeshes.insert(anchor.identifier)
        // Do not enumerate/rebuild LiDAR triangles on the UI/rendering thread.
        // Bounded pending work drops intermediate meshes instead of accumulating lag.
        meshQueue.async { [weak self] in
            let geometry = Self.occlusionGeometry(anchor.geometry)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingMeshes.remove(anchor.identifier)
                guard !self.stopped, self.meshUpdated[anchor.identifier] != nil else { return }
                guard let geometry else { self.occluders.removeValue(forKey:anchor.identifier)?.removeFromParentNode(); return }
                let node = self.occluders[anchor.identifier] ?? SCNNode()
                node.geometry = geometry; node.simdTransform = anchor.transform; node.renderingOrder = -100;node.categoryBitMask=2
                if node.parent == nil { self.view.scene.rootNode.addChildNode(node) }
                self.occluders[anchor.identifier] = node
            }
        }
    }

    nonisolated static func occlusionGeometry(_ mesh: ARMeshGeometry) -> SCNGeometry? {
        let vertices = SCNGeometrySource(buffer:mesh.vertices.buffer, vertexFormat:mesh.vertices.format, semantic:.vertex,
                                         vertexCount:mesh.vertices.count, dataOffset:mesh.vertices.offset, dataStride:mesh.vertices.stride)
        var indices: [UInt32] = []
        for face in 0..<mesh.faces.count {
            guard let classes = mesh.classification else { continue }
            let raw = classes.buffer.contents().advanced(by:classes.offset + classes.stride*face).load(as:UInt8.self)
            let kind = ARMeshClassification(rawValue:Int(raw)) ?? .none
            // Walls and unclassified foreground also occlude spatial objects.
            // Paint is offset and independently gated by observed scene depth.
            guard [.wall,.none,.table,.seat,.door,.window,.floor,.ceiling].contains(kind) else { continue }
            for corner in 0..<mesh.faces.indexCountPerPrimitive {
                let offset = (face*mesh.faces.indexCountPerPrimitive+corner)*mesh.faces.bytesPerIndex
                let pointer = mesh.faces.buffer.contents().advanced(by:offset)
                indices.append(mesh.faces.bytesPerIndex == 2 ? UInt32(pointer.load(as:UInt16.self)) : pointer.load(as:UInt32.self))
            }
        }
        guard !indices.isEmpty else { return nil }
        let geometry = SCNGeometry(sources:[vertices],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let depth = SCNMaterial(); depth.colorBufferWriteMask = []; depth.isDoubleSided = true
        depth.writesToDepthBuffer = true; depth.readsFromDepthBuffer = true
        geometry.materials = [depth]
        return geometry
    }
}

/// Render callbacks are on SceneKit's render thread. Publish only a one-second sample.
@MainActor private final class WallFrameTicker:NSObject {
    weak var owner:WallARController?
    @objc func tick(_ link:CADisplayLink) { owner?.pollFrame() }
}

private final class WallRenderMeter: NSObject, ARSCNViewDelegate {
    private let lock = NSLock()
    private var count = 0
    private var start = ProcessInfo.processInfo.systemUptime
    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        lock.lock(); count += 1; lock.unlock()
    }
    func sample() -> Int {
        lock.lock(); defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        let value = Int((Double(count)/max(0.01,now-start)).rounded())
        start = now; count = 0; return value
    }
}

@MainActor private struct SpatialRecoveryControls:View {
    @ObservedObject var controller:WallARController
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Label("Ambiente atual · leitura de 8 segundos",systemImage:"viewfinder")
            Text(controller.status).font(.caption)
            Text("Olhe devagar para piso e paredes. Também pode dizer calibrar ambiente, sem tocar no iPhone.").font(.caption)
            HStack {
                Button("Repetir leitura de 8 s") { controller.apply(.calibrate) }
                Button("Recuperar posição atual") { controller.retryLocalization() }
            }.buttonStyle(.bordered).controlSize(.small)
        }.padding(14).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
    }
}

struct WallCameraView: UIViewRepresentable {
    let controller: WallARController
    let headset:Bool
    func makeUIView(context: Context) -> SpatialHeadsetSurface {
        let view=SpatialHeadsetSurface(controller:controller)
        view.configure(headset:headset)
        return view
    }
    func updateUIView(_ view: SpatialHeadsetSurface, context: Context) { view.configure(headset:headset) }
}

@MainActor struct WallARStudio: View {
    @ObservedObject var model: RemoteAssistant
    @StateObject private var controller = WallARController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var immersive=false
    @State private var panelVisible = false
    @State private var webModule: SpatialModule?
    @State private var menuSheet: SpatialSheet?
    @State private var confirmAction: PhoneAction?
    @State private var importVoxelSelection = false
    private var cameraLayers: some View {
        ZStack {
            WallCameraView(controller:controller,headset:controller.headset).frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay { SolarVisorHUD(visor:controller.realLife.sky.visor,headset:controller.headset) }
                .ignoresSafeArea(edges:controller.headset || immersive ? .all : .bottom).allowsHitTesting(webModule == nil && !controller.recoveryBusy)
            if !controller.headset && !immersive && !panelVisible && controller.measureMode != .none {
                Image(systemName:"plus").font(.title.weight(.ultraLight)).foregroundStyle(.white)
                    .shadow(color:.black,radius:2).allowsHitTesting(false)
            }
            if let webModule {
                SpatialWebWindow(module:webModule) { self.webModule=nil;controller.panel.open(.dashboard,tracking:controller.tracking) }.id(webModule.rawValue)
            } else if !controller.headset {
            VStack(spacing:10) {
                HStack(spacing:12) {
                    if !immersive {
                    Button { model.studioMode=nil } label: { Image(systemName:"xmark").frame(width:36,height:36) }.accessibilityLabel("Fechar Cenário 3D")
                    VStack(alignment:.leading,spacing:2) {
                        Text("Vida Real").font(.subheadline.weight(.semibold))
                        Text(controller.tracking ? "Mapa localizado" : controller.spatial.recovering ? "Recuperando mapa" : "Mapeando")
                            .font(.caption2).foregroundStyle(controller.tracking ? .cyan : .secondary)
                    }
                    }
                    Spacer(minLength:0)
                    HStack(spacing:6) {
                    Button {
                        if controller.voxelRequested || controller.hasRoomVoxelSelection { controller.toggleRoomVoxel() }
                        else { importVoxelSelection = true }
                    } label: {
                        if controller.voxelRequested {
                            Label("Câmera limpa", systemImage: "camera").font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).frame(height: 36)
                        } else {
                            Image(systemName: "cube.fill").frame(width: 36, height: 36)
                                .accessibilityLabel("Quarto Voxel")
                        }
                    }.accessibilityIdentifier("jarvis.room.voxel")
                    Button { controller.panel.open(.dashboard,tracking:controller.tracking) } label: {
                        Image(systemName:"square.grid.2x2").frame(width:36,height:36)
                    }.accessibilityLabel("Abrir menu projetado")
                    Button { controller.setHeadset(true) } label: {
                        Image(systemName:"visionpro").frame(width:36,height:36)
                    }.accessibilityLabel("Ativar VR Box").accessibilityIdentifier("jarvis.vrbox.activate")
                    }.padding(immersive ? 4:0).background(.black.opacity(immersive ? 0.65:0),in:Capsule())
                }.padding(10).background(.black.opacity(immersive ? 0:0.72),in:RoundedRectangle(cornerRadius:16))
                if !immersive,model.realLifeMode == .vision && (controller.localizationTimedOut || controller.recoveryBusy) {
                    SpatialRecoveryControls(controller:controller)
                }
                if controller.voxelRequested {
                    HStack(spacing: 8) {
                        Text(controller.voxelStatus).font(.caption).allowsHitTesting(false)
                        Button("Trocar seleção") { importVoxelSelection = true }
                            .font(.caption.weight(.semibold))
                    }.padding(8).background(.black.opacity(0.72), in: Capsule())
                }
                Spacer()
                if !immersive && !controller.voxelRequested { SpatialDesktopControls(desktop:controller.desktop) }

            }.padding(12)
            }
            RealLifeOverlay(engine:controller.realLife,assistant:model,headset:controller.headset,clean:immersive)
            JarvisVisorFrame(headset:controller.headset,label:controller.lensLabel+" · AR")
            if !controller.creationMessage.isEmpty {
                GeometryReader { bounds in
                    let eyes=controller.headset ? SpatialEyeLayout.frames(size:bounds.size) : [CGRect(origin:.zero,size:bounds.size)]
                    ForEach(eyes.indices,id:\.self) { i in
                        let eye=eyes[i]
                        Text(controller.creationMessage).font(.caption.weight(.medium)).multilineTextAlignment(.center)
                            .padding(8).background(.black.opacity(0.75),in:Capsule())
                            .frame(width:eye.width*0.8).position(x:eye.midX,y:eye.minY+eye.height*0.72)
                    }
                }.allowsHitTesting(false)
            }
            if controller.headset && !immersive {
                GeometryReader { bounds in
                    let eyes=SpatialEyeLayout.frames(size:bounds.size)
                    ForEach(eyes.indices,id:\.self) { index in
                        let eye=eyes[index]
                        HStack {
                            Button("Sair VR") { controller.setHeadset(false) }.buttonStyle(.bordered)
                            Spacer()
                            Text(controller.headsetStatus).font(.caption2)
                        }.padding(12).frame(width:eye.width,height:48).position(x:eye.midX,y:eye.minY+24)
                    }
                }
            }
        }.background(.black).foregroundStyle(.white)
    }
    private var presentedCamera: some View {
        cameraLayers
            .toolbar(controller.headset || immersive ? .hidden : .visible,for:.navigationBar)
            .statusBarHidden(controller.headset || immersive)
            .task {
                controller.onFeedback = { text in model.wallARFeedback(text) }
                controller.onSampledLight = { hex in model.requestSampledLight(hex) }
                controller.panel.onWeb = { target in
                    controller.spatial.hand(nil)
                    controller.hands.reset()
                    controller.webWindowVisible=true
                    webModule=target
                }
                controller.panel.onSpotify = { job in model.requestSpatialSpotify(job) }
                controller.desktop.send = { job in model.requestDesktop(job) }
                controller.panel.onAction = { action in
                    switch action {
                    case .editor(.directory): controller.panel.open(.dashboard,tracking:controller.tracking)
                    case .editor(let sheet): menuSheet=sheet
                    case .instrument(let instrument):
                        if model.openStudio("music",instrument:instrument) { controller.panel.close() }
                    case .wall(let command):
                        if command == .saveMap { controller.apply(command);return }
                        if controller.panel.immersive { controller.panel.cleanInterface() } else { controller.panel.close() };controller.apply(command)
                    case .systemAction(let action):
                        if [.wifiOff,.bluetoothOff,.cellularOff,.lock].contains(action) { confirmAction=action }
                        else { runPhoneAction(action) }
                    case .activateSpotify: model.showSpotify()
                    case .model(let id): controller.apply(.model(id));if controller.panel.immersive { controller.panel.cleanInterface() } else { controller.panel.close() }
                    case .scene(let theme): controller.apply(.theme(theme));if controller.panel.immersive { controller.panel.cleanInterface() } else { controller.panel.close() }
                    case .studio(let mode): controller.panel.close();model.openStudio(mode)
                    case .command(let text): Task { await model.runSpatialCommand(text) }
                    default: break
                    }
                }
                let liveOnly:Bool
                switch model.wallARRequest?.command {
                case .createHere?, .colorTransfer?, .solarVisor?, .handTools?: liveOnly=true
                default: liveOnly=false
                }
                await controller.start(liveOnly:liveOnly)
                controller.realLife.setMode(model.realLifeMode)
                consume()
            }
            .sheet(isPresented:$controller.roomSetupPresented) {
                ScannedRoomSetup(room:controller.roomWall) { controller.beginRoomMatching() }
            }
            .background {MegaConfigHost70(kit:controller.realLife.mega70)}
            .overlay(alignment:.bottom) {
                VStack {
                    if !controller.headset {
                        LiveWallPrompt(wall:controller.liveWall)
                        ScannedRoomPrompt(room:controller.roomWall) { controller.cancelRoomMatching() }
                    }
                }.padding(.bottom,controller.headset ? 12 : 22)
            }
            .sheet(item:$menuSheet) { sheet in
                switch sheet {
                case .note: NoteEditor(controller:.shared)
                case .notes: NotesView(controller:.shared)
                case .reminder: ReminderEditor(controller:.shared)
                case .directory:
                    EmptyView().task { menuSheet=nil;controller.panel.open(.dashboard,tracking:controller.tracking) }

                }
            }
            .confirmationDialog("Confirmar no iPhone?",isPresented:Binding(get:{ confirmAction != nil },set:{ if !$0 { confirmAction=nil } }),presenting:confirmAction) { action in
                Button(action.title) { runPhoneAction(action) }
                Button("Cancelar",role:.cancel) {}
            }
    }
    var body: some View {
        presentedCamera
            .fileImporter(isPresented: $importVoxelSelection, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { controller.importRoomVoxelSelection(url) }
            }
            .onChange(of:menuSheet) { _,_ in syncOverlay() }
            .onChange(of:confirmAction) { _,_ in syncOverlay() }
            .onChange(of:model.wallARRequest) { _,_ in consume() }
            .onChange(of:webModule) { _,target in
                syncOverlay()
            }
            .onReceive(controller.panel.$visible) { panelVisible=$0;controller.spatial.panelBlocking=($0 && !immersive) || overlayVisible }
            .onReceive(controller.panel.$immersive) {
                immersive=$0;controller.hands.setSkeletonVisible(!$0 || model.realLifeMode != .vision || controller.roomWall.forestActive || controller.forestGame.enabled)
                controller.spatial.panelBlocking=(panelVisible && !$0) || overlayVisible
            }
            .onChange(of:model.spatialPanelResponse) { _,data in if let data { controller.panel.receive(data) } }
            .onChange(of:model.desktopResponse) { _,data in if let data { controller.desktop.receive(data) } }
            .onChange(of:model.message) { _,text in controller.panel.showResult(text) }
            .onChange(of:model.studioInstrument,initial:true) { _,instrument in controller.realLife.instrument=instrument }
            .onChange(of:model.realLifeMode) { _,mode in
                if mode.capturesHands {
                    controller.cancelRoomRecovery()
                    if controller.roomWall.matching { controller.cancelRoomMatching() }
                    controller.roomSetupPresented=false
                }
                controller.hands.reset();controller.spatial.stopMoving()
                controller.panel.hand(nil);_=controller.desktop.hand(nil);controller.spatial.hand(nil)
                if mode != .vision { controller.stopRoomVoxel();controller.cancelColorTransfer();controller.cancelCreation() }
                controller.realLife.setMode(mode)
                if mode != .vision,!controller.realLife.mega70.conjuring71 {model.wallARFeedback("Modo "+mode.title+" ativado.")}
                controller.hands.setSkeletonVisible(mode != .camera && (!immersive || mode != .vision))
                if mode.capturesHands { controller.panel.close(recordChange:false) }
                else { controller.resumeRoomRecoveryIfNeeded() }
            }
            .onChange(of:controller.realLife.mode) { _,mode in
                if model.realLifeMode != mode { model.realLifeMode=mode }
            }
            .onReceive(controller.realLife.materials67.$results.dropFirst()) { _ in controller.panel.refreshCatalog67() }
            .onReceive(controller.realLife.sound67.$choices.dropFirst()) { _ in controller.panel.refreshCatalog67() }
            .onReceive(controller.realLife.sound67.$enabled.dropFirst()) { _ in controller.panel.refreshCatalog67() }
            .onReceive(controller.realLife.materials67.$isPresented.dropFirst()) { _ in controller.panel.refreshCatalog67() }
            .onChange(of:model.realLifeAction,initial:true) { _,action in
                guard let action else { return };model.realLifeAction=nil
                if let reply=controller.realLife.handleAction(action) { model.wallARFeedback(reply) }
            }
            .onChange(of:model.realLifeSigningText) { _,text in controller.realLife.signingText=text }
            .onChange(of:controller.realLife.identificationReply) { _,text in
                guard let text else { return };controller.realLife.identificationReply=nil
                model.wallARFeedback(text)
            }
            .onChange(of:scenePhase) { _,phase in controller.setForeground(phase == .active) }
            .onDisappear { controller.stop() }
    }
    private var overlayVisible: Bool { webModule != nil || menuSheet != nil || confirmAction != nil || controller.realLife.mega70.configuration }
    private func syncOverlay() {
        controller.webWindowVisible=overlayVisible
        controller.spatial.panelBlocking=overlayVisible || (panelVisible && !immersive)
        if overlayVisible { controller.hands.reset() }
    }
    private func runPhoneAction(_ action:PhoneAction) {
        Task {
            let phone=PhoneController.shared
            await phone.run(action)
            controller.panel.showResult(phone.message)
        }
    }
    private func consume() {
        guard controller.started, let request = model.wallARRequest else { return }
        model.wallARRequest = nil
        switch request.command {
        case .createHere,.colorTransfer,.solarVisor,.handTools,.headset: webModule=nil;menuSheet=nil
        default:break
        }
        if case .panel(let target) = request.command {
            if controller.realLife.mega70.conjuring71 {controller.realLife.mega70.stop()}
            if target == .youtube || target == .browser { controller.panel.open(target,tracking:controller.tracking);return }
            webModule=nil
        }
        if case .panel = request.command, !controller.tracking {
            // Opening a panel by voice must wait for AR tracking, not consume the request.
            Task { @MainActor in
                for _ in 0..<80 {
                    try? await Task.sleep(for:.milliseconds(100))
                    if controller.stopped { return }
                    if controller.tracking { controller.apply(request.command);return }
                }
                controller.status="Não consegui fixar o painel. Mostre detalhes do ambiente e tente novamente."
            }
            return
        }
        controller.apply(request.command)
    }
    @ViewBuilder private func swatch(_ finish: WallFinish) -> some View {
        if finish == .wood || finish == .concrete,
           let path = Bundle.main.path(forResource:"AR_\(finish.texture)_Color",ofType:"jpg"),
           let image = UIImage(contentsOfFile:path) { Image(uiImage:image).resizable().scaledToFill() }
        else { let (r,g,b) = finish.rgb; Color(red:r,green:g,blue:b) }
    }
}

/// A screen-relative media window stays reachable when looking straight up.
@MainActor private struct SpatialWebWindow: View {
    let module: SpatialModule
    let close: () -> Void
    @State private var address = ""
    @State private var destination: URL?
    var body: some View {
        VStack(spacing:8) {
            HStack {
                Label(module.title,systemImage:module.symbol).font(.headline)
                Spacer()
                Button("Voltar ao painel",action:close)
            }
            HStack {
                TextField(module == .youtube ? "Buscar vídeo" : "Endereço ou busca",text:$address)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search).onSubmit(search)
                Button("Ir",action:search)
            }.textFieldStyle(.roundedBorder)
            SpatialWebContent(url:destination ?? URL(string:module == .youtube ? "https://m.youtube.com/" : "https://duckduckgo.com/")!)
                .frame(maxHeight:360).clipShape(RoundedRectangle(cornerRadius:12))
        }.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)).padding(12)
    }
    private func search() {
        let query = address.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if module == .browser, !query.contains(" "), query.contains("."),
           let url=URL(string:query.contains("://") ? query : "https://"+query),url.scheme=="https",url.host != nil {
            destination=url;return
        }
        var parts=URLComponents(string:module == .youtube ? "https://m.youtube.com/results" : "https://duckduckgo.com/")!
        parts.queryItems=[URLQueryItem(name:module == .youtube ? "search_query" : "q",value:query)]
        destination=parts.url
    }
}
private struct SpatialWebContent: UIViewRepresentable {
    let url:URL
    final class Coordinator: NSObject, WKNavigationDelegate {
        var requested:URL?
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            guard let url=action.request.url else { decisionHandler(.cancel);return }
            if action.targetFrame?.isMainFrame != false && url.scheme != "https" { decisionHandler(.cancel);return }
            if action.targetFrame == nil { decisionHandler(.cancel);webView.load(action.request);return }
            decisionHandler(.allow)
        }
    }
    func makeCoordinator()->Coordinator { Coordinator() }
    func makeUIView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback=true
        let web=WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate=context.coordinator
        web.allowsBackForwardNavigationGestures=true
        return web
    }
    func updateUIView(_ web:WKWebView,context:Context) {
        guard context.coordinator.requested != url else { return }
        context.coordinator.requested=url;web.load(URLRequest(url:url))
    }
    static func dismantleUIView(_ web:WKWebView,coordinator:Coordinator) {
        web.pauseAllMediaPlayback {};web.stopLoading()
    }
}

/// Peripheral graphics only: stable, low contrast and no pulsing or central mask.
struct JarvisVisorFrame:View {
    var headset:Bool
    var label:String
    var body:some View {
        GeometryReader { geometry in
            let eyes=headset ? SpatialEyeLayout.frames(size:geometry.size):[CGRect(origin:.zero,size:geometry.size)]
            ForEach(eyes.indices,id:\.self) { index in
                let eye=eyes[index]
                ZStack {
                    Canvas { context,size in
                        let inset:CGFloat=12,length=min(35,size.width*0.09)
                        var path=Path()
                        for (x,y,sx,sy) in [(inset,inset,CGFloat(1),CGFloat(1)),(size.width-inset,inset,-1,1),(inset,size.height-inset,1,-1),(size.width-inset,size.height-inset,-1,-1)] {
                            path.move(to:CGPoint(x:x+sx*length,y:y));path.addLine(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:x,y:y+sy*length))
                        }
                        for side in [inset,size.width-inset] {
                            for i in 0..<5 { let y=size.height*0.44+CGFloat(i)*5;path.move(to:CGPoint(x:side,y:y));path.addLine(to:CGPoint(x:side+(side==inset ? 4:-4),y:y)) }
                        }
                        context.stroke(path,with:.color(.cyan.opacity(0.30)),lineWidth:0.8)
                    }
                    VStack {
                        HStack { Text("J.A.R.V.I.S.");Spacer();Image(systemName:"waveform") }
                        Spacer()
                        HStack { Text(label);Spacer();Text("XLV") }
                    }.font(.system(size:8,weight:.medium,design:.monospaced)).foregroundStyle(.cyan.opacity(0.55)).padding(22)
                }.frame(width:eye.width,height:eye.height).position(x:eye.midX,y:eye.midY)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
