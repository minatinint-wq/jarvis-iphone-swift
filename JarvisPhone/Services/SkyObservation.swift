import ARKit
import CoreLocation
import CoreMotion
import JavaScriptCore
import SwiftUI

struct SkyDirection {
    let name:String
    let kind:String
    let azimuth:Double
    let altitude:Double
    var id:String { kind+"|"+name }

    // Core Motion true-north reference axes: north, west, up.
    var vector:SIMD3<Double> {
        let a=azimuth * .pi/180, h=altitude * .pi/180
        return SIMD3(cos(h)*cos(a),-cos(h)*sin(a),sin(h))
    }
}

struct SkyFlight {
    let id:String, name:String
    let lat:Double, lon:Double, height:Double, positionTime:Double
    let speed:Double, course:Double, climb:Double

    static func decode(_ data:Data,now:Double)throws->[Self] {
        guard let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let milliseconds=object["now"] as? Double,
              let rows=object["ac"] as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
        let snapshot=milliseconds/1000
        return rows.compactMap { row in
            guard let id=row["hex"] as? String, !id.isEmpty,
                  let type=row["type"] as? String,type.hasPrefix("adsb_"),
                  let seconds=row["seen_pos"] as? Double,seconds>=0,seconds<=35,
                  let lon=row["lon"] as? Double,let lat=row["lat"] as? Double,
                  (-180...180).contains(lon),(-90...90).contains(lat),
                  (row["alt_baro"] as? String) != "ground",
                  let feet=row["alt_geom"] as? Double,feet.isFinite else { return nil }
            let ts=snapshot-seconds
            guard now-ts >= -3,now-ts<=35 else { return nil }
            let call=(row["flight"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            let course=row["track"] as? Double
            let knots=course != nil ? row["gs"] as? Double ?? 0 : 0
            return Self(id:id,name:call.isEmpty ? "Avião":String(call.prefix(10)),lat:lat,lon:lon,height:feet*0.3048,positionTime:ts,
                        speed:knots*0.514444,course:course ?? 0,climb:(row["geom_rate"] as? Double ?? 0)*0.3048/60)
        }
    }

    // Local tangent plane including Earth curvature, using geometric altitude.
    func bearing(from observer:CLLocation,now:Double)->(SkyDirection,Double,Int)? {
        let age=now-positionTime
        guard age >= -3,age<=35 else { return nil }
        let radians=Double.pi/180,lat0=observer.coordinate.latitude*radians,lon0=observer.coordinate.longitude*radians
        func ecef(_ lat:Double,_ lon:Double,_ h:Double)->SIMD3<Double> {
            let eccentricity=0.00669437999014,n=6378137.0/sqrt(1-eccentricity*sin(lat)*sin(lat))
            return SIMD3((n+h)*cos(lat)*cos(lon),(n+h)*cos(lat)*sin(lon),(n*(1-eccentricity)+h)*sin(lat))
        }
        let d=ecef(lat*radians,lon*radians,height)-ecef(lat0,lon0,observer.ellipsoidalAltitude)
        let dt=min(max(age,0),15),track=course*radians
        let east=simd_dot(d,SIMD3(-sin(lon0),cos(lon0),0))+dt*speed*sin(track)
        let north=simd_dot(d,SIMD3(-sin(lat0)*cos(lon0),-sin(lat0)*sin(lon0),cos(lat0)))+dt*speed*cos(track)
        let up=simd_dot(d,SIMD3(cos(lat0)*cos(lon0),cos(lat0)*sin(lon0),sin(lat0)))+dt*climb
        let distance=hypot(hypot(east,north),up)
        guard up>0,distance>=30,distance<=70_000 else { return nil }
        // A coarse location can put the marker degrees away from a nearby aircraft.
        let uncertainty=hypot(max(0,observer.horizontalAccuracy),max(0,observer.verticalAccuracy))
        guard atan2(uncertainty,distance)<=5*radians else { return nil }
        return (SkyDirection(name:name,kind:"avião",azimuth:atan2(east,north)/radians,altitude:atan2(up,hypot(east,north))/radians),distance/1000,Int(max(0,age)))
    }
}

struct SkyMarker:Identifiable {
    let id:String, name:String, detail:String, aircraft:Bool
    let point:CGPoint
    var edgeAngle:Double?=nil
}

@MainActor final class SkyObservation:ObservableObject {
    @Published private(set) var marks:[SkyMarker]=[]
    @Published private(set) var status=""
    let route=WalkingRouteGuide()
    let visor=SolarVisor()

    func armSolarVisor() {
        visor.arm()
        requestedLocation=true
        nextGPS = .distantPast
        nextFrame = -.infinity
    }
    private let location=LocationService(accuracy:kCLLocationAccuracyBest)
    private let motion=CMMotionManager()
    private var script:JSContext?
    private var catalog:[[Any]]=[]
    private var sky:[SkyDirection]=[]
    private var aircraft:[SkyFlight]=[]
    private var gps:Task<Void,Never>?, fetch:Task<Void,Never>?
    private var nextGPS=Date.distantPast, nextFlights=Date.distantPast, nextStars=Date.distantPast
    private var nextFrame = -Double.infinity
    private var enabled=true, requested=false
    private var networkState="adsb.lol · ODbL"
    private var requestedLocation=false
    private var skyLocation:CLLocation?
    private var issFocus=false
    private var orbitTask:Task<Void,Never>?,loadedOrbit:Data?
    private var orbitDirection:SkyDirection?,orbitHint=""
    private var lastOrbitTick=Date.distantPast,nextPassCheck=Date.distantPast
    private var lastPassSite:CLLocation?,nextPass:Date?
    private var nextOrbitAttempt=Date.distantPast
    private let defaults=UserDefaults.standard

    func focusISS() { select(true);issFocus=true }

    func select(_ value:Bool) {
        issFocus=false
        enabled=value;requested=value;requestedLocation=value
        if !value && !visor.guide && !visor.night { visor.unavailable("") }
        if value { nextGPS = .distantPast } else {
            fetch?.cancel();fetch=nil;orbitTask?.cancel();orbitTask=nil;clearHUD()
            if !route.active && !visor.guide && !visor.night { motion.stopDeviceMotionUpdates() }
        }
    }

    func suspend() {
        motion.stopDeviceMotionUpdates()
        route.pause();orbitTask?.cancel();orbitTask=nil
        gps?.cancel();gps=nil;fetch?.cancel();fetch=nil
        visor.daylight()
        marks=[];status="";nextFrame = -.infinity
    }

    private func refreshPosition() {
        let auth=CLLocationManager().authorizationStatus
        guard auth == .authorizedWhenInUse || auth == .authorizedAlways || (auth == .notDetermined && requestedLocation) else {
            if requested { status="Permita a localização durante o uso para alinhar o céu." }
            skyLocation=nil;return
        }
        guard gps==nil,Date()>=nextGPS else { return }
        requestedLocation=false;nextGPS=Date().addingTimeInterval(45)
        gps=Task { [weak self] in
            guard let self else { return }
            _=try? await self.location.currentCoordinate()
            guard !Task.isCancelled else { return }
            self.skyLocation=self.location.latestLocation
            self.gps=nil;self.nextStars = .distantPast
        }
    }

    private func ephemeris(at loc:CLLocation,now:Date) {
        guard now>=nextStars else { return }
        nextStars=now.addingTimeInterval(30)
        if script==nil {
            guard let js=JSContext() else { return }
            for file in ["astronomy.browser.min","satellite.min","SkyEphemeris"] {
                guard let url=Bundle.main.url(forResource:file,withExtension:"js"),let code=try? String(contentsOf:url,encoding:.utf8) else { return }
                js.evaluateScript(code);guard js.exception==nil else { return }
            }
            guard let url=Bundle.main.url(forResource:"SkyStars",withExtension:"json"),
                  let data=try? Data(contentsOf:url),let rows=(try? JSONSerialization.jsonObject(with:data)) as? [[Any]] else { return }
            catalog=rows;script=js
        }
        let args:[Any]=[now.timeIntervalSince1970*1000,loc.coordinate.latitude,loc.coordinate.longitude,loc.altitude,catalog]
        let rows=script?.objectForKeyedSubscript("skyAt")?.call(withArguments:args)?.toArray() as? [[Any]]
        sky=(rows ?? []).compactMap { r in
            guard r.count==4,let n=r[0] as? String,let k=r[1] as? String,let a=r[2] as? Double,let h=r[3] as? Double else { return nil }
            return SkyDirection(name:n,kind:k,azimuth:a,altitude:h)
        }
    }

    private func updateISS(at loc:CLLocation,now:Date) {
        guard let script,now.timeIntervalSince(lastOrbitTick)>=1 else { return }
        lastOrbitTick=now
        let fetched=defaults.object(forKey:"sky.iss.fetched") as? Date ?? .distantPast
        if orbitTask==nil,now>=nextOrbitAttempt,now.timeIntervalSince(fetched)>=6*3600 {
            nextOrbitAttempt=now.addingTimeInterval(600)
            orbitTask=Task { [weak self] in
                guard let self else { return }
                do {
                    let url=URL(string:"https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=JSON")!
                    let (data,raw)=try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:8))
                    guard !Task.isCancelled else { return }
                    if (raw as? HTTPURLResponse)?.statusCode==200,data.count<=64000,
                       let rows=(try? JSONSerialization.jsonObject(with:data)) as? [[String:Any]],let row=rows.first,
                       script.objectForKeyedSubscript("loadISS")?.call(withArguments:[row,Date().timeIntervalSince1970*1000])?.toBool()==true {
                        defaults.set(data,forKey:"sky.iss.omm");defaults.set(Date(),forKey:"sky.iss.fetched")
                        loadedOrbit=data;nextPassCheck = .distantPast
                    }
                } catch { if Task.isCancelled { return } }
                orbitTask=nil
            }
        }
        let data=defaults.data(forKey:"sky.iss.omm")
        guard now.timeIntervalSince(fetched)<3*86400,let data,
              let rows=(try? JSONSerialization.jsonObject(with:data)) as? [[String:Any]],let row=rows.first else {
            orbitDirection=nil;orbitHint=orbitTask==nil ? "Órbita recente da ISS indisponível":"Buscando a órbita da ISS…";return
        }
        if loadedOrbit != data || now>=nextPassCheck {
            guard script.objectForKeyedSubscript("loadISS")?.call(withArguments:[row,now.timeIntervalSince1970*1000])?.toBool()==true else {
                orbitDirection=nil;orbitHint="Órbita da ISS desatualizada";return
            }
            if loadedOrbit != data { nextPassCheck = .distantPast }
            loadedOrbit=data
        }
        let args:[Any]=[now.timeIntervalSince1970*1000,loc.coordinate.latitude,loc.coordinate.longitude,loc.altitude]
        guard let a=script.objectForKeyedSubscript("issAt")?.call(withArguments:args)?.toArray() as? [Double],a.count==3 else {
            orbitDirection=nil;orbitHint="Órbita da ISS indisponível";return
        }
        if a[1]>0 {
            orbitDirection=SkyDirection(name:"ISS",kind:"satélite",azimuth:a[0],altitude:a[1])
            orbitHint="ISS · \(Int(a[1].rounded()))° · \(Int(a[2].rounded())) km"
            nextPass=nil;nextPassCheck = .distantPast
        } else {
            orbitDirection=nil
            guard issFocus else { return }
            if now>=nextPassCheck || (lastPassSite?.distance(from:loc) ?? .infinity)>10_000 {
                let value=script.objectForKeyedSubscript("nextISSPass")?.call(withArguments:args)
                nextPass=value?.isNumber==true ? Date(timeIntervalSince1970:value!.toDouble()/1000):nil
                nextPassCheck=nextPass ?? now.addingTimeInterval(1800);lastPassSite=loc
            }
            if let nextPass {
                let when=DateFormatter();when.locale=Locale(identifier:"pt_BR");when.doesRelativeDateFormatting=true
                when.dateStyle = .short;when.timeStyle = .short
                orbitHint="ISS abaixo do horizonte · passagem prevista "+when.string(from:nextPass)
            } else { orbitHint="ISS abaixo do horizonte · sem passagem nas próximas 36 h" }
        }
    }

    private func refreshFlights(at loc:CLLocation,now:Date) {
        guard fetch==nil,now>=nextFlights else { return }
        nextFlights=now.addingTimeInterval(25)
        // Query a coarse geographic tile. Exact observer coordinates stay on-device.
        let lat=(loc.coordinate.latitude*2).rounded()/2,lon=(loc.coordinate.longitude*2).rounded()/2
        // 65 nautical miles covers the 70 km display radius and rounding of the tile center.
        guard let endpoint=URL(string:"https://api.adsb.lol/v2/lat/\(lat)/lon/\(lon)/dist/65") else { return }
        fetch=Task { [weak self] in
            guard let self else { return }
            do {
                var request=URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
                request.setValue("application/json",forHTTPHeaderField:"Accept")
                let (data,raw)=try await URLSession.shared.data(for:request)
                guard !Task.isCancelled else { return }
                guard let response=raw as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if response.statusCode==429 {
                    let delay=Double(response.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 300
                    self.nextFlights=Date().addingTimeInterval(max(25,delay));self.networkState="adsb.lol · limite de consultas"
                    self.aircraft=[]
                } else {
                    guard response.statusCode==200 else { throw URLError(.badServerResponse) }
                    self.aircraft=try SkyFlight.decode(data,now:Date().timeIntervalSince1970)
                    self.networkState=self.aircraft.isEmpty ? "Sem posições recentes · adsb.lol · ODbL":"ADS-B · adsb.lol · ODbL"
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.networkState="adsb.lol indisponível";self.aircraft=[]
            }
            self.fetch=nil
        }
    }

    private func clearHUD() {
        if !marks.isEmpty { marks=[] };if !status.isEmpty { status="" }
    }

    func update(frame:ARFrame,orientation:UIInterfaceOrientation,size:CGSize) {
        let visorWanted=visor.guide || visor.night
        guard (enabled || route.active || visorWanted),frame.timestamp>=nextFrame,size.width>0,size.height>0 else { return }
        nextFrame=frame.timestamp+0.10
        let elevation=asin(min(1,max(-1,-frame.camera.transform.columns.2.y)))*180 / .pi
        let lookingAtSky=enabled && (issFocus || elevation >= (requested ? -12:15))
        let locateSun=visorWanted && elevation > -23
        guard lookingAtSky || locateSun || route.active else {
            visor.unavailable("Sol fora do campo da câmera.")
            if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() };clearHUD();return
        }
        if route.active { route.resume() }
        if lookingAtSky || locateSun { refreshPosition() }
        if !motion.isDeviceMotionActive, CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) {
            motion.deviceMotionUpdateInterval=1.0/30
            motion.startDeviceMotionUpdates(using:.xTrueNorthZVertical)
        }
        guard let sample=motion.deviceMotion,abs(sample.timestamp-frame.timestamp)<0.4,sample.magneticField.accuracy != .uncalibrated else {
            visor.unavailable("Aguardando orientação da bússola.")
            route.setHeading(nil);status="Aguardando orientação da bússola";marks=[];return
        }
        let rot=sample.attitude.rotationMatrix
        if route.active { route.setHeading(hypot(rot.m31,rot.m32)>0.12 ? atan2(rot.m32,-rot.m31)*180 / .pi:nil) }
        guard lookingAtSky || locateSun else { visor.unavailable("");clearHUD();return }
        guard let loc=skyLocation,loc.horizontalAccuracy>=0,loc.horizontalAccuracy<=5000,abs(loc.timestamp.timeIntervalSinceNow)<180 else {
            visor.unavailable("Permita a localização e aguarde o GPS.")
            if requested && status.isEmpty { status="Aguardando localização do iPhone" };if !marks.isEmpty { marks=[] };return
        }
        let now=Date()
        ephemeris(at:loc,now:now)
        if lookingAtSky {
            updateISS(at:loc,now:now)
            if !issFocus || elevation>0 { refreshFlights(at:loc,now:now) }
        }
        let portraitToWorld=simd_inverse(frame.camera.viewMatrix(for:.portrait))
        let display=frame.displayTransform(for:orientation,viewportSize:size).inverted()
        let depth=frame.sceneDepth ?? frame.smoothedSceneDepth
        var attemptedSun=false
        var items:[SkyMarker]=[]
        func project(_ d:SkyDirection,id:String,detail:String,isPlane:Bool) {
            let v=d.vector
            let x=rot.m11*v.x+rot.m12*v.y+rot.m13*v.z
            let y=rot.m21*v.x+rot.m22*v.y+rot.m23*v.z
            let z=rot.m31*v.x+rot.m32*v.y+rot.m33*v.z
            let guide=issFocus && id=="iss"
            guard z < -0.05 || guide else { return }
            let w=portraitToWorld*SIMD4(Float(x)*20,Float(y)*20,Float(min(-0.05,z))*20,1)
            let screen=frame.camera.projectPoint(SIMD3(w.x,w.y,w.z),orientation:orientation,viewportSize:size)
            let p=CGPoint(x:screen.x/size.width,y:screen.y/size.height)
            if id=="astro|Sol", z < -0.05, (0...1).contains(p.x), (0...1).contains(p.y) {
                let pixel=p.applying(display)
                let blocked=Self.occluded(depth,pixel:pixel)
                let disc=blocked ? nil : SunDisc.locate(in:frame.capturedImage,near:pixel)
                visor.observe(predicted:p,seen:disc?.applying(display.inverted()),time:frame.timestamp)
                attemptedSun=true
            }
            if z >= -0.05 || !(0.06...0.94).contains(p.x) || !(0.08...0.9).contains(p.y) {
                guard guide else { return }
                var dx=screen.x-size.width/2,dy=screen.y-size.height/2
                if hypot(dx,dy)<2 { dx=size.width;dy=0 }
                let scale=min(size.width*0.36/max(0.01,abs(dx)),size.height*0.32/max(0.01,abs(dy)))
                items.append(SkyMarker(id:id,name:"ISS",detail:"Gire nesta direção",aircraft:false,
                    point:CGPoint(x:0.5+dx*scale/size.width,y:0.5+dy*scale/size.height),edgeAngle:Double(atan2(dx,-dy))*180 / .pi))
                return
            }
            guard !Self.occluded(depth,pixel:p.applying(display)) else { return }
            items.append(SkyMarker(id:id,name:d.name,detail:detail,aircraft:isPlane,point:p))
        }
        if let sun=sky.first(where:{$0.id=="astro|Sol"}) {
            project(sun,id:sun.id,detail:"Posição prevista",isPlane:false)
            if !attemptedSun { visor.unavailable("Sol fora do campo da câmera.") }
        } else {
            visor.unavailable(script == nil ? "Aguardando a posição do Sol." : "Sol abaixo do horizonte.")
        }
        guard lookingAtSky else { clearHUD();return }
        if let d=orbitDirection { project(d,id:"iss",detail:"Órbita prevista",isPlane:false) }
        for flight in aircraft where loc.verticalAccuracy>=0 {
            if let (d,km,age)=flight.bearing(from:loc,now:now.timeIntervalSince1970) {
                project(d,id:flight.id,detail:"ADS-B · \(Int(km.rounded())) km · \(age)s",isPlane:true)
            }
        }
        for d in sky where d.id != "astro|Sol" { project(d,id:d.id,detail:"\(d.kind.capitalized) · previsto",isPlane:false) }
        marks=Array(items.prefix(10))
        status=loc.verticalAccuracy<0 || loc.horizontalAccuracy>500
            ? "GPS impreciso para aviões · "+networkState : networkState
        if issFocus { status=orbitHint }
    }

    static func occluded(_ depth:ARDepthData?,pixel:CGPoint)->Bool {
        guard let depth,let quality=depth.confidenceMap else { return false }
        return occluded(map:depth.depthMap,quality:quality,pixel:pixel)
    }

    static func occluded(map:CVPixelBuffer,quality:CVPixelBuffer,pixel:CGPoint)->Bool {
        guard (0..<1).contains(pixel.x),(0..<1).contains(pixel.y),
              CVPixelBufferGetPixelFormatType(map)==kCVPixelFormatType_DepthFloat32,
              CVPixelBufferGetPixelFormatType(quality)==kCVPixelFormatType_OneComponent8 else { return false }
        CVPixelBufferLockBaseAddress(map,.readOnly);CVPixelBufferLockBaseAddress(quality,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(quality,.readOnly);CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let db=CVPixelBufferGetBaseAddress(map),let qb=CVPixelBufferGetBaseAddress(quality) else { return false }
        let x=Int(pixel.x*CGFloat(CVPixelBufferGetWidth(map))),y=Int(pixel.y*CGFloat(CVPixelBufferGetHeight(map)))
        let qx=Int(pixel.x*CGFloat(CVPixelBufferGetWidth(quality))),qy=Int(pixel.y*CGFloat(CVPixelBufferGetHeight(quality)))
        let q=qb.advanced(by:qy*CVPixelBufferGetBytesPerRow(quality)).assumingMemoryBound(to:UInt8.self)[qx]
        let meters=db.advanced(by:y*CVPixelBufferGetBytesPerRow(map)).assumingMemoryBound(to:Float.self)[x]
        return q>=ARConfidenceLevel.medium.rawValue && meters.isFinite && meters>0.12 && meters<4.5
    }
}

struct SkyHUD:View {
    @ObservedObject var tracker:SkyObservation
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.topTrailing) {
                if !tracker.status.isEmpty {
                    Text(tracker.status).font(.system(size:9,weight:.semibold,design:.monospaced))
                        .padding(5).background(.black.opacity(0.70),in:Capsule()).padding(.top,18).padding(.trailing,8)
                        .frame(maxWidth:.infinity,alignment:.trailing)
                }
                ForEach(tracker.marks) { m in
                    Image(systemName:m.edgeAngle != nil ? "arrow.up.circle.fill" : m.id=="iss" ? "scope":m.aircraft ? "airplane":"sparkle")
                        .rotationEffect(.degrees(m.edgeAngle ?? 0))
                        .font(.system(size:13)).foregroundStyle(m.aircraft ? Color.cyan:Color.white)
                        .shadow(color:.black,radius:2)
                        .overlay(alignment:.top) {
                            VStack(spacing:1) { Text(m.name).font(.caption.bold());Text(m.detail).font(.system(size:8,design:.monospaced)) }
                                .fixedSize().padding(3).background(.black.opacity(0.68),in:RoundedRectangle(cornerRadius:5)).offset(y:15)
                        }
                        .position(x:m.point.x*geo.size.width,y:m.point.y*geo.size.height)
                }
            }.frame(width:geo.size.width,height:geo.size.height)
        }.allowsHitTesting(false)
    }
}
