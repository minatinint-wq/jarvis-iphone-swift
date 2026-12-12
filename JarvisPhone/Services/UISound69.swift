import AVFoundation
import Foundation

@MainActor final class UISound69 {
    enum Cue:String {case reveal,command,success,warning}
    static let shared=UISound69()
    private var players:[Cue:AVAudioPlayer]=[:]
    private var last:[Cue:TimeInterval]=[:]
    private var lastAny:TimeInterval=0
    private var recentTargets:[String:TimeInterval]=[:]
    func detected(_ keys:[String]) {
        let now=ProcessInfo.processInfo.systemUptime
        recentTargets=recentTargets.filter {now-$0.value<30}
        var appeared=false
        for key in keys.prefix(8) where recentTargets[key]==nil {recentTargets[key]=now;appeared=true}
        if appeared {play(.reveal)}
    }
    func play(_ cue:Cue) {
        guard !UserDefaults.standard.bool(forKey:"jarvis.ui69.muted") else {return}
        let now=ProcessInfo.processInfo.systemUptime
        guard now-lastAny>0.4,now-(last[cue] ?? 0)>1.1 else {return}
        let player:AVAudioPlayer
        if let cached=players[cue] {player=cached}
        else {
            guard let url=Bundle.main.url(forResource:"jarvis-ui69-"+cue.rawValue,withExtension:"wav"),
                  let sound=try? AVAudioPlayer(contentsOf:url) else {return}
            sound.prepareToPlay();players[cue]=sound;player=sound
        }
        // Share the established voice/AR session. Never reset its category,
        // microphone routing, sample rate, or speaker gain for a UI sound.
        guard AVAudioSession.sharedInstance().sampleRate>0 else {return}
        last[cue]=now;lastAny=now;player.volume=0.32;player.currentTime=0;player.play()
    }
}
