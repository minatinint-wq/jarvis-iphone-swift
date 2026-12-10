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
}

@MainActor final class SkyObservation:ObservableObject {
    @Published private(set) var marks:[SkyMarker]=[]
    @Published private(set) var status=""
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

    func select(_ value:Bool) {
        enabled=value;requested=value;requestedLocation=value
        if value { nextGPS = .distantPast } else { suspend() }
    }

    func suspend() {
        motion.stopDeviceMotionUpdates()
        gps?.cancel();gps=nil;fetch?.cancel();fetch=nil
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
            for file in ["astronomy.browser.min","SkyEphemeris"] {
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
        guard enabled,frame.timestamp>=nextFrame,size.width>0,size.height>0 else { return }
        nextFrame=frame.timestamp+0.10
        let elevation=asin(min(1,max(-1,-frame.camera.transform.columns.2.y)))*180 / .pi
        guard elevation >= (requested ? -12:15) else {
            if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() };clearHUD();return
        }
        refreshPosition()
        guard let loc=skyLocation,loc.horizontalAccuracy>=0,loc.horizontalAccuracy<=5000,abs(loc.timestamp.timeIntervalSinceNow)<180 else {
            if requested && status.isEmpty { status="Aguardando localização do iPhone" };if !marks.isEmpty { marks=[] };return
        }
        if !motion.isDeviceMotionActive, CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) {
            motion.deviceMotionUpdateInterval=1.0/30
            motion.startDeviceMotionUpdates(using:.xTrueNorthZVertical)
        }
        guard let sample=motion.deviceMotion,abs(sample.timestamp-frame.timestamp)<0.4,sample.magneticField.accuracy != .uncalibrated else {
            status="Aguardando orientação da bússola";marks=[];return
        }
        let now=Date()
        ephemeris(at:loc,now:now);refreshFlights(at:loc,now:now)
        let rot=sample.attitude.rotationMatrix
        let portraitToWorld=simd_inverse(frame.camera.viewMatrix(for:.portrait))
        let display=frame.displayTransform(for:orientation,viewportSize:size).inverted()
        let depth=frame.sceneDepth ?? frame.smoothedSceneDepth
        var items:[SkyMarker]=[]
        func project(_ d:SkyDirection,id:String,detail:String,isPlane:Bool) {
            let v=d.vector
            let x=rot.m11*v.x+rot.m12*v.y+rot.m13*v.z
            let y=rot.m21*v.x+rot.m22*v.y+rot.m23*v.z
            let z=rot.m31*v.x+rot.m32*v.y+rot.m33*v.z
            guard z < -0.05 else { return }
            let w=portraitToWorld*SIMD4(Float(x)*20,Float(y)*20,Float(z)*20,1)
            let screen=frame.camera.projectPoint(SIMD3(w.x,w.y,w.z),orientation:orientation,viewportSize:size)
            let p=CGPoint(x:screen.x/size.width,y:screen.y/size.height)
            guard (0.02...0.98).contains(p.x),(0.04...0.96).contains(p.y),
                  !Self.occluded(depth,pixel:p.applying(display)) else { return }
            items.append(SkyMarker(id:id,name:d.name,detail:detail,aircraft:isPlane,point:p))
        }
        for flight in aircraft where loc.verticalAccuracy>=0 {
            if let (d,km,age)=flight.bearing(from:loc,now:now.timeIntervalSince1970) {
                project(d,id:flight.id,detail:"ADS-B · \(Int(km.rounded())) km · \(age)s",isPlane:true)
            }
        }
        for d in sky { project(d,id:d.id,detail:"\(d.kind.capitalized) · previsto",isPlane:false) }
        marks=Array(items.prefix(10))
        status=loc.verticalAccuracy<0 || loc.horizontalAccuracy>500
            ? "GPS impreciso para aviões · "+networkState : networkState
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
                    Image(systemName:m.aircraft ? "airplane":"sparkle")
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
