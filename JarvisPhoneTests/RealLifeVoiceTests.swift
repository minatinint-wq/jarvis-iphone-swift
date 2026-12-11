import XCTest
@testable import JarvisPhone

final class RealLifeVoiceTests:XCTestCase {
    func testCreateRobotFromVoiceWithoutOpeningAStudio() {
        let blue=LiveCreation(shape:.robo,tint:.azul,cm:80)
        for phrase in ["Jarvis, cria um robô aqui", "crie um robô azul de oitenta centímetros no chão", "gera um robô de 80 cm aqui"] {
            XCTAssertEqual(WallARCommand.parse(phrase,inStudio:false),.createHere(blue))
        }
        for (phrase,height) in [("cria uma árvore de 1,20 m",120),("cria uma árvore de um metro e meio",150),
                                ("cria uma árvore de 1 25 metros",125)] {
            XCTAssertEqual(WallARCommand.parse(phrase,inStudio:true),.createHere(.init(shape:.arvore,tint:.verde,cm:height)))
        }
        XCTAssertNil(LiveCreation.command("gera uma imagem de um robô"))
        XCTAssertNil(LiveCreation.command("não cria um robô aqui"))
        XCTAssertEqual(LiveCreation.command("cria um robô de 9 metros"),.creationHelp)
        XCTAssertEqual(LiveCreation.command("cria um robô de -10 centímetros"),.creationHelp)
        XCTAssertEqual(WallARCommand.parse("coloca o robô",inStudio:true),.model("animated_robot"))
    }

    @MainActor func testGeneratedGeometryHeightAndFeetAcrossVariants() {
        for shape in [LiveCreation.Shape.robo,.arvore,.luminaria] {
            let request=LiveCreation(shape:shape,tint:.verde,cm:135)
            for variant in [0,5,15] {
                let id=request.identifier(variant:variant)
                XCTAssertEqual(LiveCreation.decode(id)?.0,request)
                XCTAssertEqual(LiveCreation.decode(id)?.1,variant)
                let node=request.node(variant:variant), bounds=node.boundingBox
                XCTAssertEqual(bounds.min.y*node.simdScale.y,0,accuracy:0.002)
                XCTAssertEqual(bounds.max.y*node.simdScale.y,1.35,accuracy:0.002)
                XCTAssertFalse(node.childNodes.isEmpty)
            }
        }
    }

    @MainActor func testLiveFloorRejectsTableAndUnstableHits() {
        XCTAssertFalse(SpatialWorld.liveGroundEligible(floor:false,unclassified:false,drop:1,lowest:0,y:0))
        XCTAssertFalse(SpatialWorld.liveGroundEligible(floor:false,unclassified:true,drop:1,lowest:0,y:0.5))
        XCTAssertTrue(SpatialWorld.liveGroundEligible(floor:false,unclassified:true,drop:1.4,lowest:0,y:0.02))
        XCTAssertTrue(SpatialWorld.liveGroundEligible(floor:true,unclassified:false,drop:0.6,lowest:nil,y:0))
        var lock=LiveGroundLock();let a=UUID(),b=UUID()
        XCTAssertFalse(lock.accepts(a,.zero,at:1));XCTAssertFalse(lock.accepts(a,.zero,at:1.1))
        XCTAssertTrue(lock.accepts(a,.zero,at:1.3));XCTAssertFalse(lock.accepts(b,.zero,at:1.4))
        XCTAssertFalse(lock.accepts(b,SIMD3(0.3,0,0),at:2))
    }

    @MainActor func testQuickGestureAndLetterProfilesRouteByVoiceWithoutTheBridge() {
        for command in ["modo gestos","modo palavras","sinais rápidos","reconhecer gestos","modo letras","letras e gestos"] {
            let words=PhoneVoiceControl.words(command)
            XCTAssertEqual(RealLifeMode.command(command),.libras)
            XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, "+command),words)
            XCTAssertNotNil(RealLifeSignProfile.command(words))
        }
        XCTAssertNil(RealLifeSignProfile.command("não modo gestos"))
        XCTAssertNil(RemoteAssistant.realLifeLocalAction("ele disse modo gestos"))
    }
    @MainActor func testAddressedArConversationKeepsGeneralCommandsAfterGreetingUntilMute() async throws {
        let listener=PhoneWakeListener()
        listener.isSpatialCommand={ WallARCommand.parse($0,inStudio:true) != nil }
        listener.setSpatialListening(true)
        var received:[String]=[]
        let greeting=expectation(description:"Greeting through production endpoint timer")
        listener.onCommand={ text in received.append(text);if text == "Oi Jarvis" { greeting.fulfill() } }
        listener.onMute={ listener.standbyAfterMute() }
        // Ambient room conversation remains ignored before the explicit call.
        listener.previewTranscript("desliga a luz")
        XCTAssertTrue(received.isEmpty)
        listener.previewTranscript("Oi Jarvis")
        await fulfillment(of:[greeting],timeout:3)
        XCTAssertTrue(listener.conversationEngaged)
        // A recognizer segment break must not throw away the verb or target.
        listener.previewTranscript("desliga a luz do quarto",latestPhrase:"do quarto")
        listener.previewTranscript("que horas são")
        listener.previewTranscript("toca música no Spotify")
        listener.previewTranscript("abrir painel")
        XCTAssertEqual(received,["Oi Jarvis","desliga a luz do quarto","que horas são","toca música no Spotify","abrir painel"])
        listener.previewTranscript("Jarvis muta")
        XCTAssertFalse(listener.conversationEngaged)
        listener.previewTranscript("desliga a luz")
        XCTAssertEqual(received.count,5)
        listener.previewTranscript("Oi Jarvis liga a luz")
        XCTAssertEqual(received.last,"liga a luz")
        listener.stop()
    }

    @MainActor func testGeneralRequestsInArReachAssistantInsteadOfSpatialInterpreter() {
        for phrase in ["desliga a luz","desligar a luz do quarto","liga a cafeteira","que horas são","qual a previsão do tempo"] {
            XCTAssertNil(WallARCommand.parse(phrase,inStudio:true),phrase)
            XCTAssertFalse(WallARCommand.needsInterpretation(phrase),phrase)
            XCTAssertNil(RemoteAssistant.realLifeLocalAction(phrase),phrase)
            XCTAssertTrue(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,knownCommand:false,echo:false,conversationEngaged:true))
        }
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,knownCommand:false,echo:true,conversationEngaged:true))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:true,addressed:false,knownCommand:false,echo:false,conversationEngaged:true))
    }

    func testSpatialWindowDoesNotExpireAfterSilenceOrLongReplies() {
        var window=WakeConversationWindow()
        window.setContinuous(true,at:0)
        for time:Double in [61,600,3600,86_400] {
            window.expire(at:time)
            XCTAssertEqual(window.phase,.listening(until:.infinity))
            window.pause(at:time);XCTAssertEqual(window.phase,.answering)
            window.resume(at:time+120)
            XCTAssertEqual(window.phase,.listening(until:.infinity))
        }
    }

    func testLeavingSpatialModeRestoresWakeOnlyAndNormalFollowUpTimeout() {
        var window=WakeConversationWindow()
        window.setContinuous(true,at:0)
        window.setContinuous(false,at:600)
        XCTAssertEqual(window.phase,.standby)
        window.resume(at:601);XCTAssertEqual(window.phase,.standby,"Leaving AR must not keep an unaddressed conversation open")
        window.listen(at:700)
        window.expire(at:759.9);XCTAssertEqual(window.phase,.listening(until:760))
        window.expire(at:760);XCTAssertEqual(window.phase,.standby)
    }

    @MainActor func testMuteClosesPinnedWindowWithoutStartingMicrophone() {
        let listener=PhoneWakeListener()
        listener.setSpatialListening(true)
        XCTAssertTrue(listener.conversationOpen);XCTAssertFalse(listener.running)
        listener.standbyAfterMute()
        XCTAssertFalse(listener.conversationOpen);XCTAssertFalse(listener.running)
        listener.endConversation();XCTAssertFalse(listener.conversationOpen)
        listener.stop()
    }

    func testContinuousListeningRequiresActiveAuthorizedUnmutedCameraWorkspace() {
        XCTAssertTrue(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:true,muted:false,enabled:true,authorized:true,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:false,foreground:true,muted:false,enabled:true,authorized:true,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:false,muted:false,enabled:true,authorized:true,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:true,muted:true,enabled:true,authorized:true,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:true,muted:false,enabled:false,authorized:true,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:true,muted:false,enabled:true,authorized:false,interrupted:false))
        XCTAssertFalse(WakeSpeechGate.continuousListeningRequested(studioActive:true,foreground:true,muted:false,enabled:true,authorized:true,interrupted:true))
    }

    func testSpatialCommandsDoNotReactToAmbientSpeechAndMuteStillRequiresWake() {
        XCTAssertTrue(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,knownCommand:true,echo:false))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,knownCommand:false,echo:false))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:false,muted:false,addressed:false,knownCommand:true,echo:false))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:true,addressed:false,knownCommand:true,echo:false))
        XCTAssertTrue(WakeSpeechGate.accepts(spatial:true,muted:true,addressed:true,knownCommand:false,echo:false))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:true,knownCommand:true,echo:true))
    }

    func testJarvisAloneAndAddressedCommandsWakeButMentionsDoNot() {
        XCTAssertEqual(PhoneVoiceControl.wakeBody("Jarvis"),"")
        XCTAssertEqual(PhoneVoiceControl.wakeBody("Oi, Járvis, modo Libras!"),"modo libras")
        XCTAssertEqual(PhoneVoiceControl.wakeBody("Ei Jarves, que horas são?"),"que horas sao")
        for phrase in ["fale sobre Jarvis","o Jarvis respondeu","coloca a música Jarvis","jarvistas"] {
            XCTAssertNil(PhoneVoiceControl.wakeBody(phrase),phrase)
        }
    }

    @MainActor func testSharedCameraActionsHaveAClosedLocalVocabulary() {
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, o que é isso?"),"identificar cena")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, qual é esse bicho?"),"identificar animal")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, qual esse carro?"),"identificar veiculo")
        XCTAssertNil(RemoteAssistant.realLifeLocalAction("não identifica esse bicho"))
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, o que estou vendo?"),"o que estou vendo")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("escaneia esse carro pra mim"),"escanear carro")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("desfazer o último traço"),"desfazer desenho")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("traduz para inglês"),"traduzir para ingles")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("leia esse sinal"),"ler sinal")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, soletra BOM DIA"),"soletrar bom dia")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("soletre lucas"),"soletrar lucas")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("soletrar "+String(repeating:"a",count:200)),"soletrar "+String(repeating:"a",count:80))
        for phrase in ["não tirar foto","ele falou para gravar vídeo","o que essa pessoa comprou","salve a placa no histórico"] {
            XCTAssertNil(RemoteAssistant.realLifeLocalAction(phrase),phrase)
        }
        XCTAssertTrue(RemoteAssistant.isRealLifeCloseCommand("Jarvis, fechar modo visão"))
        XCTAssertFalse(RemoteAssistant.isRealLifeCloseCommand("não fechar modo visão"))
        XCTAssertNil(RemoteAssistant.realLifeLocalAction("não soletrar lucas"))
    }
}
