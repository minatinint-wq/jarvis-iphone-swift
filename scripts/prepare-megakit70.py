"""Tiny original power cues and a licensed ready-made portal background.

No private room scan is used or uploaded. All generated sound waveforms are
original deterministic synthesis, separate from the ElevenLabs UI cues in 69.
"""
from pathlib import Path
import hashlib,json,math,random,subprocess,urllib.request,wave

root=Path(__file__).resolve().parents[1];dest=root/'JarvisPhone/Resources';dest.mkdir(exist_ok=True)
names='repulsor lightning energy shield telekinesis whip ice shockwave fire rift swarm bow build transform'.split()
for index,name in enumerate(names):
    target=dest/('power70-'+name+'.wav')
    if target.exists():continue
    rng=random.Random(700+index);sample_rate=32000;duration=.38 if name not in ('energy','rift','shield') else .62
    samples=[];filtered=0
    for i in range(int(sample_rate*duration)):
        t=i/sample_rate;u=t/duration;envelope=min(1,t/.012)*(1-u)**1.8
        filtered=.9*filtered+.1*rng.uniform(-1,1)
        pitch=130+index*13;chirp=math.sin(2*math.pi*(pitch*t+(350 if index%2 else -55)*t*t))
        body=math.sin(2*math.pi*(65+index*2)*t)*math.exp(-7*t)
        value=.18*envelope*(.45*chirp+.35*body+.2*filtered)
        samples.append(max(-32767,min(32767,round(value*32767))))
    import struct
    with wave.open(str(target),'wb') as out:
        out.setnchannels(1);out.setsampwidth(2);out.setframerate(sample_rate);out.writeframes(struct.pack('<'+'h'*len(samples),*samples))

image=dest/'Mega70_portal.jpg'
if not image.exists():
    request=urllib.request.Request('https://api.polyhaven.com/files/kiara_1_dawn',headers={'User-Agent':'JARVIS-MegaKit/70 personal-ar'})
    spec=json.load(urllib.request.urlopen(request,timeout=30));url=spec['hdri']['1k']['hdr']['url']
    assert url.startswith('https://dl.polyhaven.org/')
    temp=root.parent/'megakit70-kiara.hdr'
    with urllib.request.urlopen(url,timeout=40) as response:
        data=response.read(12_000_001)
    assert len(data)<=12_000_000;temp.write_bytes(data)
    subprocess.run(['ffmpeg','-y','-v','error','-i',str(temp),'-vf',
        'v360=input=equirect:output=flat:h_fov=90:v_fov=90:yaw=40,scale=768:768',
        '-frames:v','1','-q:v','3',str(image)],check=True)
    temp.unlink()

credits={'portal':{'title':'Kiara 1 Dawn','source':'https://polyhaven.com/a/kiara_1_dawn','license':'CC0-1.0','processing':'1K HDR to 768px perspective crop'},
    'power_audio':{'source':'Original deterministic JARVIS synthesis','license':'project original','files':names},
    'museum':{'source':'https://www.si.edu/spotlight/openaccesshighlights','license':'CC0 for the curated Triceratops/Mammuthus/Apollo/Discovery specimens'},
    'kenney':{'source':'https://kenney.nl/assets/minigolf-kit','license':'CC0-1.0','status':'Optional source pack; current target simulation uses original local primitives'}}
specimen=dest/'Mega70_triceratops.usdz'
if specimen.exists():credits['museum']['bundled_model']='Triceratops horridus Marsh, 1889 · Triceratops-150k.usdz'
credits['bundled']=[{'file':p.name,'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in [image]+sorted(dest.glob('power70-*.wav'))+([specimen] if specimen.exists() else [])]
(dest/'Mega70_assets.json').write_text(json.dumps(credits,indent=2),'utf-8',newline='\n')
print(json.dumps({'sounds':len(names),'portal_bytes':image.stat().st_size,'audio_bytes':sum(p.stat().st_size for p in dest.glob('power70-*.wav'))}))
