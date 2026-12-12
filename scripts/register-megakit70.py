"""Register the unified kit in Xcode, xtool and permission manifests."""
from pathlib import Path
import hashlib
import plistlib
import re
root=Path(__file__).resolve().parents[1]
sources=['Core/MegaKit70.swift','Services/MegaNetwork70.swift','Services/MegaKitService70.swift',
    'Services/MegaProviders70.swift','Services/MegaAudio70.swift','Services/MegaSensors70.swift',
    'Views/PowerScene70.swift','Views/MegaGeometry70.swift','Views/MegaHUD70.swift']
files=['JarvisPhone/'+s for s in sources]+['JarvisPhoneTests/MegaKit70Tests.swift']
resources=sorted(str(p.relative_to(root)).replace('\\','/') for p in (root/'JarvisPhone/Resources').glob('power70-*.wav'))
resources += ['JarvisPhone/Resources/Mega70_portal.jpg','JarvisPhone/Resources/Mega70_assets.json','JarvisPhone/Resources/Mega70_triceratops.usdz']
files+=resources
p=root/'JarvisPhone.xcodeproj/project.pbxproj';text=p.read_text('utf-8');refs=[]
for file in files:
    ref=hashlib.sha256(('ref70:'+file).encode()).hexdigest()[:24].upper()
    build=hashlib.sha256(('build70:'+file).encode()).hexdigest()[:24].upper()
    if ref in text:continue
    kind='sourcecode.swift' if file.endswith('.swift') else 'audio.wav' if file.endswith('.wav') else 'image.jpeg' if file.endswith('.jpg') else 'file.usdz' if file.endswith('.usdz') else 'text.json'
    refs += [f'{ref} = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = "{file}"; sourceTree = SOURCE_ROOT;}};',f'{build} = {{isa = PBXBuildFile; fileRef = {ref};}};']
    phase='DEE94446A282611C16F7781C' if file.startswith('JarvisPhoneTests/') else 'F9187E824FE171A6F0EFAE28' if file in resources else 'AFF87A50730392B6633ACECE'
    text,count=re.subn('('+phase+r' = \{isa = PBX\w+BuildPhase;.*?files = \()',r'\g<1>'+build+', ',text,count=1)
    assert count==1
    text,count=re.subn(r'(0A3E27B8CA818264D75C8D81 = \{isa = PBXGroup; children = \()',r'\g<1>'+ref+', ',text,count=1)
    assert count==1
text=text.replace('objects = {','objects = {\n'+'\n'.join(refs),1).replace('CURRENT_PROJECT_VERSION = 69;','CURRENT_PROJECT_VERSION = 70;')
p.write_text(text,'utf-8')
yml=root/'xtool.yml';v=yml.read_text('utf-8')
for file in resources:
    if '\n- '+file+'\n' not in v:v+='\n- '+file+'\n'
yml.write_text(v,'utf-8')
for relative in ['JarvisPhone/Info.plist','Support/Phone.plist','Support/WakeWidget.plist']:
    p=root/relative
    if not p.exists():continue
    d=plistlib.loads(p.read_bytes())
    if d.get('CFBundleVersion')=='69':d['CFBundleVersion']='70'
    if not relative.endswith('WakeWidget.plist'):
        d['NSLocalNetworkUsageDescription']='Conectar aos seus aparelhos WLED/Home Assistant e trocar tokens UWB com outro Jarvis quando você ativa o localizador.'
        d['NSNearbyInteractionUsageDescription']='Medir distância e direção até outro aparelho participante quando você ativa o localizador do Mega Kit.'
        d['NSBonjourServices']=sorted(set(d.get('NSBonjourServices',[])+['_jarvis-kit70._tcp','_jarvis-kit70._udp']))
        d.setdefault('NSAppTransportSecurity',{})['NSAllowsLocalNetworking']=True
    p.write_bytes(plistlib.dumps(d,sort_keys=False))
print('Registered 35 kit entries and native sources for revision 70.')
