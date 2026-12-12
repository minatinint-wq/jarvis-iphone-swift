"""Emit a portable Swift probe from the actual production core and test fixtures."""
from pathlib import Path
import argparse
p=argparse.ArgumentParser();p.add_argument('--emit',required=True);a=p.parse_args()
root=Path(__file__).resolve().parents[1];out=Path(a.emit);out.mkdir(parents=True,exist_ok=True)
power=(root/'JarvisPhone/Core/MegaKit70.swift').read_text('utf-8').split('enum Integration70:')[0]
core=(root/'JarvisPhone/Core/Jutsu71.swift').read_text('utf-8')
tests=(root/'JarvisPhoneTests/Jutsu71Tests.swift').read_text('utf-8')
fixtures=tests[tests.index('enum JutsuFixture71'):tests.index('final class Jutsu71Tests')]
probe=r'''
var checks=0
func check(_ good:Bool,_ message:String){checks+=1;if !good {fatalError(message)}}
check(JutsuRecipe71.all.count==14,"14 existing powers")
for seal in JutsuSeal71.allCases {
    for scale in [0.1,1.0,100.0] {for rotation in [-0.3,0.0,0.3] {
        check(JutsuPose71.observe(JutsuFixture71.hands(seal,scale:scale,rotation:rotation)).seal==seal,"Pose "+seal.rawValue)
    }}
}
for recipe in JutsuRecipe71.all {
    var state=JutsuState71(),hud=JutsuHUD71(),time=1.0
    let events=JutsuFixture71.prepare(recipe,state:&state,time:&time)
    for event in events {hud.update(event)}
    check(hud.seals==recipe.seals && hud.phase == .prepared,"Confirmed HUD seals")
    check(hud.powerText=="Poder reconhecido: "+recipe.title,"Recognized power HUD")
    check(hud.progressText=="3/3","HUD progression")
    check(events.contains(.prepared(recipe.power)),"Recipe "+recipe.title)
    check(!events.contains(.cast(recipe.power)),"Premature cast")
    var casts=0
    for _ in 0..<15 {time+=0.1;if state.update(JutsuFixture71.observation(.bird),time:time,blocked:false) == .cast(recipe.power) {casts+=1}}
    check(casts==1,"Exactly one cast "+recipe.title)
    for event in [JutsuState71.Event.reset,.mismatch,.exit] {
        var interrupted=hud;interrupted.update(event)
        check(interrupted.powerText==nil && interrupted.seals.isEmpty,"HUD interrupted")
    }
}
check(!JutsuPose71.observe([JutsuFixture71.hand(.open)]).paired,"Single hand")
var held=JutsuState71(),time=1.0
for _ in 0..<30 {time+=0.1;_=held.update(JutsuFixture71.observation(.horse),time:time,blocked:false)}
check(held.prefix == [.horse] && held.prepared==nil,"Held pose")
for fault in 0..<4 {
    var state=JutsuState71(),time=1.0
    _=JutsuFixture71.prepare(JutsuRecipe71.recipe(.fire),state:&state,time:&time)
    let timestamp=fault==0 ? Double.nan:fault==1 ? time-1:fault==2 ? time+1:time+0.1
    check(state.update(JutsuFixture71.observation(.bird),time:timestamp,blocked:fault==3) == .reset,"Discontinuity/UI")
}
var filter=JointSmoother71(),rawError=0.0,smoothError=0.0
for index in 0..<120 {
    var joints=JutsuFixture71.hand(.open);let noise=index%2==0 ? 0.02:-0.02
    joints[8] = .init(-0.35+noise,2.5)
    let value=filter.update(joints,time:Double(index)/15)
    if index>10 {rawError+=noise*noise;smoothError+=pow((value[8]?.x ?? 100)+0.35,2)}
}
check(smoothError<rawError*0.9,"Smoothing jitter")
var moved=JutsuFixture71.hand(.open);moved[8] = .init(0.65,2.5)
let stepError=abs((filter.update(moved,time:8.01)[8]?.x ?? 100)-0.65)
check(stepError<0.02,"Adaptive movement latency")
let input=JutsuFixture71.hands(.tiger),begin=Date()
for _ in 0..<10000 {check(JutsuPose71.observe(input).seal == .tiger,"Benchmark")}
let milliseconds=Date().timeIntervalSince(begin)*1000
let report:[String:Any]=["checks":checks,"production_swift_core":true,"synthetic_landmarks_only":true,
    "host_core_10000_observations_ms":milliseconds,"jitter_squared_error_ratio":smoothError/rawError,
    "one_frame_motion_error_in_fixture_units":stepError,"iphone_latency_measured":false]
let data=try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys])
print(String(data:data,encoding:.utf8)!)
'''
(out/'main.swift').write_text(power+'\n'+core+'\n'+fixtures+'\n'+probe,'utf-8',newline='\n')
print(out/'main.swift')
