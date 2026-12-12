import Foundation
import simd

enum SpatialHandTarget:Equatable {
    case none,panel,desktop,object,portal,game,portalGun,liveWall,capturedWall,airStrings
    static func choose(held:Self?=nil,panel:Bool=false,desktop:Bool=false,object:Bool=false,portal:Bool=false,placing:Bool=false,gun:Bool=false,liveWall:Bool=false,capturedWall:Bool=false,game:Bool=false)->Self {
        if let held { return held }
        if panel { return .panel };if desktop { return .desktop };if portal { return .portal };if object { return .object }
        if gun { return .portalGun };if liveWall { return .liveWall };if capturedWall { return .capturedWall }
        if placing { return .object };return game ? .game : .none
    }
}

/// Save only a settled move to a new area, never a stationary stream of snapshots.
struct SpatialAreaSaveGate {
    private var saved:SIMD3<Float>?
    private var quiet:SIMD3<Float>?
    private var quietSince:Double=0
    private var lastAttempt = -Double.infinity
    mutating func record(position:SIMD3<Float>,time:Double) {
        saved=position;quiet=position;quietSince=time;lastAttempt=time
    }
    mutating func update(position:SIMD3<Float>,time:Double,stable:Bool)->Bool {
        guard time.isFinite,position.x.isFinite,position.y.isFinite,position.z.isFinite else { quiet=nil;return false }
        guard stable else { quiet=nil;return false }
        guard let saved else { record(position:position,time:time);return false }
        if quiet == nil || simd_distance(quiet!,position)>0.08 { quiet=position;quietSince=time }
        let delta=SIMD2(position.x-saved.x,position.z-saved.z)
        guard simd_length(delta)>=1.5,time-quietSince>=2,time-lastAttempt>=25 else { return false }
        lastAttempt=time;return true
    }
}

/// A metric fit is accepted only when geometry, gravity and a distinct solution agree.
enum RoomForestRegistration {
    struct Point:Sendable { var p:SIMD3<Float>;var n:SIMD3<Float>;var kind:Int }
    struct Wall:Sendable {
        var center:SIMD3<Float>;var normal:SIMD3<Float>
        var low:Float;var high:Float;var bottom:Float;var top:Float
        var tangent:SIMD3<Float> { simd_normalize(simd_cross(SIMD3<Float>(0,1,0),normal)) }
        func error(_ p:SIMD3<Float>,_ n:SIMD3<Float>)->Float {
            guard abs(simd_dot(n,normal))>0.96 else { return 10 }
            let u=simd_dot(p,tangent)
            guard u>low-0.35,u<high+0.35,p.y>bottom-0.25,p.y<top+0.25 else { return 10 }
            return abs(simd_dot(p-center,normal))
        }
    }
    struct Capture:Sendable { var floor:Float;var walls:[Wall];var points:[Point] }
    struct Match:Sendable { var pose:simd_float4x4;var support:Float;var error:Float;var margin:Float }
    private struct Cell:Hashable { var x:Int;var y:Int;var z:Int
        init(_ p:SIMD3<Float>) { x=Int(floor(p.x/0.18));y=Int(floor(p.y/0.18));z=Int(floor(p.z/0.18)) }
        init(_ x:Int,_ y:Int,_ z:Int) { self.x=x;self.y=y;self.z=z }
    }
    /// Keep independent wall constraints: several fragments of one plane must
    /// not crowd a perpendicular corner out of the bounded candidate search.
    static func structuralWalls(_ input:[Wall],limit:Int=8)->[Wall] {
        guard limit>0 else { return [] }
        var result:[Wall]=[]
        for var wall in input {
            guard wall.center.x.isFinite,wall.center.y.isFinite,wall.center.z.isFinite,
                  wall.normal.x.isFinite,wall.normal.y.isFinite,wall.normal.z.isFinite,
                  simd_length(wall.normal)>0.8 else { continue }
            wall.normal=simd_normalize(wall.normal)
            let duplicate=result.firstIndex { existing in
                abs(simd_dot(existing.normal,wall.normal))>0.996 &&
                abs(simd_dot(wall.center-existing.center,existing.normal))<0.08 &&
                abs(simd_dot(wall.center-existing.center,wall.normal))<0.08
            }
            if let index=duplicate {
                let same=simd_dot(result[index].tangent,wall.tangent)>=0
                result[index].low=min(result[index].low,same ? wall.low:-wall.high)
                result[index].high=max(result[index].high,same ? wall.high:-wall.low)
                result[index].bottom=min(result[index].bottom,wall.bottom)
                result[index].top=max(result[index].top,wall.top)
            } else if result.count<64 {result.append(wall)}
        }
        let ordered=result.enumerated().sorted { a,b in
            let aa=max(0,a.element.high-a.element.low)*max(0,a.element.top-a.element.bottom)
            let bb=max(0,b.element.high-b.element.low)*max(0,b.element.top-b.element.bottom)
            return aa==bb ? a.offset<b.offset:aa>bb
        }.map(\.element)
        guard let first=ordered.first else{return []}
        var selected=[first]
        if limit>1,let corner=ordered.dropFirst().first(where:{abs(simd_dot(first.normal,$0.normal))<0.85}) {selected.append(corner)}
        for wall in ordered.dropFirst() where selected.count<limit {
            if !selected.contains(where:{simd_distance($0.center,wall.center)<0.001 && abs(simd_dot($0.normal,wall.normal))>0.999}) {selected.append(wall)}
        }
        return Array(selected.prefix(limit))
    }
    /// Recover observed wall constraints from classified LiDAR triangles when
    /// ARKit has not yet produced two sufficiently large vertical plane anchors.
    /// This supplies measured planes only; uniqueness and furniture checks in
    /// fit() remain mandatory and symmetric rooms still cannot be guessed.
    static func measuredWalls72(_ points:[Point])->[Wall] {
        struct Key:Hashable {let angle:Int;let offset:Int}
        var groups:[Key:[Point]]=[:]
        for point in points.prefix(24000) where point.kind==1 {
            guard point.p.x.isFinite,point.p.y.isFinite,point.p.z.isFinite,
                  point.n.x.isFinite,point.n.y.isFinite,point.n.z.isFinite,abs(point.n.y)<0.3 else{continue}
            var normal=SIMD3<Float>(point.n.x,0,point.n.z)
            guard simd_length(normal)>0.8 else{continue};normal=simd_normalize(normal)
            if normal.x<0 {normal = -normal}
            let angle=Int((atan2(normal.z,normal.x)/(.pi/36)).rounded())
            let offset=Int((simd_dot(point.p,normal)/0.06).rounded())
            let key=Key(angle:angle,offset:offset)
            if groups[key]==nil,groups.count>=512 {continue}
            groups[key,default:[]].append(.init(p:point.p,n:normal,kind:1))
        }
        var walls:[Wall]=[]
        for group in groups.values where group.count>=8 {
            var center=SIMD3<Float>.zero,normal=SIMD3<Float>.zero
            for point in group {center+=point.p;normal+=point.n}
            center/=Float(group.count);normal=simd_normalize(normal)
            let tangent=simd_normalize(simd_cross(SIMD3<Float>(0,1,0),normal))
            var low=Float.infinity,high = -Float.infinity,bottom=Float.infinity,top = -Float.infinity,error:Float=0
            for point in group {
                let u=simd_dot(point.p,tangent);low=min(low,u);high=max(high,u)
                bottom=min(bottom,point.p.y);top=max(top,point.p.y)
                error+=abs(simd_dot(point.p-center,normal))
            }
            guard high-low>=0.3,top-bottom>=0.3,(high-low)*(top-bottom)>=0.20,error/Float(group.count)<0.04 else{continue}
            walls.append(.init(center:center,normal:normal,low:low,high:high,bottom:bottom,top:top))
        }
        return structuralWalls(walls)
    }
    /// Classified floor anchors are independent estimates; thousands of noisy
    /// mesh triangles must not outvote them merely because they are numerous.
    static func floorHeight(mesh:[Float],planes:[Float])->Float? {
        let anchors=planes.filter(\.isFinite).sorted()
        let values=anchors.isEmpty ? mesh.filter(\.isFinite).sorted():anchors
        guard !values.isEmpty else { return nil }
        let middle=values.count/2
        return values.count%2==0 ? (values[middle-1]+values[middle])/2:values[middle]
    }

    static func fit(source:Capture,live:Capture)->Match? {
        guard source.floor.isFinite,live.floor.isFinite,source.walls.count>=2,live.walls.count>=2,
              source.points.count>=100,live.points.count>=100 else { return nil }
        let walls=structuralWalls(live.walls)
        guard walls.count>=2 else { return nil }
        var candidates:[(simd_float4x4,Float)]=[]
        for i in walls.indices { for j in walls.indices where j>i {
            let a=walls[i],b=walls[j],det=a.normal.x*b.normal.z-a.normal.z*b.normal.x
            guard abs(det)>0.35 else { continue }
            for c in source.walls { for d in source.walls {
                guard abs(simd_dot(c.normal,d.normal))<0.92 else { continue }
                for sign:Float in [-1,1] {
                    let angle=atan2(c.normal.z,c.normal.x)-atan2(a.normal.z*sign,a.normal.x*sign)
                    var pose=simd_float4x4(simd_quatf(angle:angle,axis:SIMD3(0,1,0)))
                    let rn=pose*SIMD4(d.normal,0)
                    guard abs(simd_dot(SIMD3(rn.x,rn.y,rn.z),b.normal))>0.985 else { continue }
                    let ca=pose*SIMD4(c.center,1),db=pose*SIMD4(d.center,1)
                    let x=simd_dot(a.center-SIMD3(ca.x,ca.y,ca.z),a.normal)
                    let y=simd_dot(b.center-SIMD3(db.x,db.y,db.z),b.normal)
                    pose.columns.3=SIMD4((x*b.normal.z-y*a.normal.z)/det,live.floor-source.floor,(a.normal.x*y-b.normal.x*x)/det,1)
                    let inverse=simd_inverse(pose)
                    var error:Float=0,matched=0
                    for wall in walls {
                        let p=inverse*SIMD4(wall.center,1),n=inverse*SIMD4(wall.normal,0)
                        let e=source.walls.map{$0.error(SIMD3(p.x,p.y,p.z),SIMD3(n.x,n.y,n.z))}.min() ?? 10
                        if e<0.18 { matched+=1 };error+=min(0.5,e)
                    }
                    guard matched>=min(3,walls.count),matched*4>=walls.count*3 else { continue }
                    if candidates.contains(where:{simd_distance($0.0.columns.3,pose.columns.3)<0.12 && simd_dot($0.0.columns.0,pose.columns.0)>0.999}) { continue }
                    candidates.append((pose,error/Float(walls.count)))
                }
            }}
        }}
        candidates.sort{$0.1<$1.1};candidates=Array(candidates.prefix(walls.count==2 ? 96 : 32))
        var grid:[Cell:[Point]]=[:]
        for point in source.points { grid[Cell(point.p),default:[]].append(point) }
        let step=max(1,live.points.count/1600),sample=stride(from:0,to:live.points.count,by:step).map{live.points[$0]}
        func evaluate(_ pose:simd_float4x4,maximumError:Float)->Match? {
            let inverse=simd_inverse(pose)
            var hits=0,distance:Float=0,wallHits=0,wallCount=0,detailHits=0,detailCount=0
            for point in sample {
                let q=inverse*SIMD4(point.p,1),n=inverse*SIMD4(point.n,0),p=SIMD3(q.x,q.y,q.z),normal=SIMD3(n.x,n.y,n.z),cell=Cell(p)
                var best:Float=0.18
                for x in -1...1 { for y in -1...1 { for z in -1...1 {
                    for s in grid[Cell(cell.x+x,cell.y+y,cell.z+z)] ?? [] {
                        guard point.kind==0 || s.kind==point.kind,abs(simd_dot(s.n,normal))>0.7 else { continue }
                        best=min(best,simd_distance(p,s.p))
                    }
                }}}
                if point.kind==1 { wallCount+=1 };if point.kind==0 { detailCount+=1 }
                if best<0.18 {
                    hits+=1;distance+=best
                    if point.kind==1 { wallHits+=1 };if point.kind==0 { detailHits+=1 }
                }
            }
            guard wallCount>=50,hits>=80 else { return nil }
            let fraction=Float(hits)/Float(sample.count),wallFraction=Float(wallHits)/Float(wallCount)
            // Furniture provides the asymmetry needed to disambiguate similar corners.
            let detailFraction=detailCount>30 ? Float(detailHits)/Float(detailCount) : fraction
            let support=fraction*0.45+wallFraction*0.35+detailFraction*0.20,error=distance/Float(hits)
            guard support>=0.72,wallFraction>=0.70,error<maximumError else { return nil }
            return Match(pose:pose,support:support,error:error,margin:0)
        }
        var results=candidates.compactMap{evaluate($0.0,maximumError:0.12)}
        results.sort{($0.support-$0.error)>($1.support-$1.error)}
        // Refine only plausible fits, once per requested scan. No per-frame remapping.
        results=results.prefix(4).compactMap { match in
            let refined=refine(pose:match.pose,source:source,sample:sample,grid:grid,liveFloor:live.floor)
            return evaluate(refined,maximumError:0.06)
        }
        results.sort{($0.support-$0.error)>($1.support-$1.error)}
        guard var best=results.first else { return nil }
        let other=results.dropFirst().first { simd_distance($0.pose.columns.3,best.pose.columns.3)>0.30 || simd_dot($0.pose.columns.0,best.pose.columns.0)<0.98 }
        best.margin=other.map{(best.support-best.error)-($0.support-$0.error)} ?? 1
        guard best.margin>=0.055 else { return nil };return best
    }

    /// Robust horizontal rigid fit: preserve gravity, metric scale and floor height.
    private static func refine(pose:simd_float4x4,source:Capture,sample:[Point],grid:[Cell:[Point]],liveFloor:Float)->simd_float4x4 {
        var pose=pose
        for _ in 0..<8 {
            let inverse=simd_inverse(pose)
            var pairs:[(SIMD2<Float>,SIMD2<Float>,Float)]=[]
            var a=SIMD2<Float>.zero,b=SIMD2<Float>.zero,total:Float=0
            for point in sample {
                let q=inverse*SIMD4(point.p,1),n=inverse*SIMD4(point.n,0),p=SIMD3(q.x,q.y,q.z),cell=Cell(p)
                var best:Point?,distance:Float=0.18
                for x in -1...1 { for y in -1...1 { for z in -1...1 {
                    for candidate in grid[Cell(cell.x+x,cell.y+y,cell.z+z)] ?? [] {
                        guard point.kind==0 || candidate.kind==point.kind,abs(simd_dot(candidate.n,SIMD3(n.x,n.y,n.z)))>0.7 else { continue }
                        let d=simd_distance(p,candidate.p)
                        if d<distance { distance=d;best=candidate }
                    }
                }}}
                guard let best else { continue }
                let weight:Float=(point.kind==0 ? 2 : 1)/(1+pow(distance/0.06,2))
                let from=SIMD2(best.p.x,best.p.z),to=SIMD2(point.p.x,point.p.z)
                pairs.append((from,to,weight));a+=from*weight;b+=to*weight;total+=weight
            }
            guard pairs.count>=80,total>0 else { return pose }
            a/=total;b/=total
            var dot:Float=0,cross:Float=0
            for (from,to,weight) in pairs {
                let u=from-a,v=to-b;dot+=weight*simd_dot(u,v);cross+=weight*(u.y*v.x-u.x*v.y)
            }
            guard abs(dot)+abs(cross)>0.00001 else { return pose }
            var next=simd_float4x4(simd_quatf(angle:atan2(cross,dot),axis:SIMD3(0,1,0)))
            let center=next*SIMD4(a.x,source.floor,a.y,1)
            next.columns.3=SIMD4(b.x-center.x,liveFloor-source.floor,b.y-center.z,1)
            guard simd_distance(next.columns.3,pose.columns.3)<0.25,simd_dot(next.columns.0,pose.columns.0)>0.98 else { return pose }
            let settled=simd_distance(next.columns.3,pose.columns.3)<0.0005 && simd_dot(next.columns.0,pose.columns.0)>0.999999
            pose=next;if settled { break }
        }
        return pose
    }
}

/// Deliberate thumb trigger after a stable gun pose; loss never fires a shot.
struct SpatialPortalTrigger {
    private var readyAt:Double?
    private var primed=false
    private var lastTime:Double?
    private var lastShot = -Double.infinity
    mutating func reset() { readyAt=nil;primed=false;lastTime=nil }
    mutating func update(gun:Bool?,thumbRaised:Bool,time:Double)->Bool {
        guard time.isFinite else { reset();return false }
        if let lastTime,time<lastTime || time-lastTime>0.4 { reset() }
        lastTime=time
        guard gun==true,time-lastShot>0.7 else { readyAt=nil;primed=false;return false }
        if thumbRaised {
            if readyAt==nil { readyAt=time }
            if time-(readyAt ?? time)>=0.3 { primed=true }
            return false
        }
        guard primed else { readyAt=nil;return false }
        lastShot=time;readyAt=nil;primed=false;return true
    }
}

struct SpatialDoorPassage {
    private var previous:(SIMD3<Float>,Double)?
    private var side:Int?
    private var crossed=false
    mutating func reset() { previous=nil;side=nil;crossed=false }
    /// +Z is the mapped room. Only a continuous path through the actual aperture counts.
    mutating func update(position p:SIMD3<Float>,time:Double,width:Float,height:Float,stable:Bool)->Bool? {
        guard stable,p.x.isFinite,p.y.isFinite,p.z.isFinite,time.isFinite else { reset();return nil }
        defer { previous=(p,time) }
        guard let (old,t)=previous,time>t,time-t<0.4,simd_distance(old,p)<0.45 else {
            side=abs(p.z)>0.18 ? (p.z>0 ? 1 : -1) : nil;crossed=false;return nil
        }
        if old.z*p.z<0 {
            let k=old.z/(old.z-p.z),at=old+(p-old)*k
            crossed=abs(at.x)<width/2+0.05 && abs(at.y)<height/2+0.05
        }
        guard abs(p.z)>0.18 else { return nil }
        let next=p.z>0 ? 1 : -1
        let oldSide=side;side=next
        guard let oldSide,oldSide != next,crossed else { crossed=false;return nil }
        crossed=false;return next==1
    }
}

enum RoomForestShot {
    static func visible(target:Float?,obstacle:Float?)->Bool {
        guard let target,target.isFinite,target>0 else { return false }
        guard let obstacle else { return true }
        guard obstacle.isFinite,obstacle>0 else { return false }
        return target<=obstacle+0.08
    }
}
