import Foundation

enum SpatialWorkspace72:Equatable {
    case normal,jutsu
    static func parse(_ input:String)->Self? {
        let s=PhoneIntentPhrases.normalized(input)
            .replacingOccurrences(of:#"^(?:(?:oi|ei|hey) )?jarvis "#,with:"",options:.regularExpression)
        if ["reset","resetar","resetar modos","modo normal","voltar ao modo normal","voltar pro normal","modo multi","modo multi ui"].contains(s) {return .normal}
        if ["modo jutsu","abrir modo jutsu","ativar modo jutsu","abrir conjuracoes","modo conjuracoes"].contains(s) {return .jutsu}
        return nil
    }
}

enum DesktopNetwork72 {
    static func privateIPv4(_ host:String)->Bool {
        let parts=host.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==4,parts.allSatisfy({!$0.isEmpty && $0.allSatisfy(\.isNumber) && $0.count<=3}),
              parts.allSatisfy({Int($0).map{(0...255).contains($0)} ?? false}) else{return false}
        let a=Int(parts[0])!,b=Int(parts[1])!
        return a==10 || a==172 && (16...31).contains(b) || a==192 && b==168 || a==127
    }
    static func endpoint(_ raw:String)->URL? {
        guard let url=URL(string:raw),url.scheme=="https",let host=url.host,privateIPv4(host),
              url.user==nil,url.password==nil,url.query==nil,url.fragment==nil,
              let port=url.port,(1024...65535).contains(port),url.path=="/desktop72" else{return nil}
        return url
    }
    static func token(_ raw:String)->Bool {
        raw.utf8.count==43 && raw.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-" || $0=="_")}
    }
    static func frameInterval(elapsed:Double)->Double {
        guard elapsed.isFinite,elapsed>=0 else{return 0.1}
        return max(0.001,1.0/30-elapsed)
    }
}

/// Bounded measurements, independent of labels or a claimed network ping.
struct LatencySamples72 {
    private(set) var values:[Double]=[]
    mutating func observe(_ milliseconds:Double) {
        guard milliseconds.isFinite,milliseconds>=0,milliseconds<10000 else{return}
        values.append(milliseconds);if values.count>64 {values.removeFirst(values.count-64)}
    }
    func percentile(_ fraction:Double)->Double {
        guard !values.isEmpty,fraction.isFinite else{return 0}
        let sorted=values.sorted(),index=Int((Double(sorted.count-1)*min(1,max(0,fraction))).rounded(.up))
        return sorted[index]
    }
}

/// Change only the transparent 3D layer resolution; video, hands and HUD retain
/// their native dimensions. Slow GPU frames lower cost without adding a queue.
struct HeadsetBudget72 {
    private(set) var scale:Double=0.85
    private var pressure=0,spare=0
    mutating func observe(milliseconds:Double,thermal:Int)->Bool {
        let previous=scale
        guard milliseconds.isFinite,milliseconds>=0 else{return false}
        if thermal>=2 {scale=min(scale,0.70);pressure=0;spare=0}
        else if milliseconds>21 {
            pressure+=1;spare=0
            if pressure>=12 {scale=max(0.65,scale-0.05);pressure=0}
        } else if milliseconds<12 {
            spare+=1;pressure=0
            if spare>=180 {scale=min(0.90,scale+0.05);spare=0}
        } else {pressure=max(0,pressure-1);spare=0}
        return abs(scale-previous)>0.001
    }
}
