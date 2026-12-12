from pathlib import Path
import hashlib,plistlib,re
root=Path(__file__).resolve().parents[1]
project=root/'JarvisPhone.xcodeproj/project.pbxproj';text=project.read_text('utf-8');refs=[]
for file in ['JarvisPhone/Core/Latency72.swift','JarvisPhone/Services/SpatialDesktopLAN72.swift','JarvisPhoneTests/Latency72Tests.swift']:
    ref=hashlib.sha256(('ref72:'+file).encode()).hexdigest()[:24].upper();build=hashlib.sha256(('build72:'+file).encode()).hexdigest()[:24].upper()
    if ref in text:continue
    refs += [f'{ref} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{file}"; sourceTree = SOURCE_ROOT;}};',f'{build} = {{isa = PBXBuildFile; fileRef = {ref};}};']
    phase='DEE94446A282611C16F7781C' if file.startswith('JarvisPhoneTests/') else 'AFF87A50730392B6633ACECE'
    text,count=re.subn('('+phase+r' = \{isa = PBX\w+BuildPhase;.*?files = \()',r'\g<1>'+build+', ',text,count=1);assert count==1
    text,count=re.subn(r'(0A3E27B8CA818264D75C8D81 = \{isa = PBXGroup; children = \()',r'\g<1>'+ref+', ',text,count=1);assert count==1
text=text.replace('objects = {','objects = {\n'+'\n'.join(refs),1).replace('CURRENT_PROJECT_VERSION = 71;','CURRENT_PROJECT_VERSION = 72;')
project.write_text(text,'utf-8',newline='\n')
for name in ['JarvisPhone/Info.plist','Support/Phone.plist','Support/WakeWidget.plist']:
    file=root/name
    if not file.exists():continue
    d=plistlib.loads(file.read_bytes())
    if d.get('CFBundleVersion')=='71':d['CFBundleVersion']='72'
    if 'NSLocalNetworkUsageDescription' in d:d['NSLocalNetworkUsageDescription']='Transmitir a tela do seu PC pela rede local, conectar WLED/Home Assistant e trocar tokens UWB quando você ativa esses recursos.'
    file.write_bytes(plistlib.dumps(d,sort_keys=False))
print('Latency sources and revision 72 registered. Existing camera/microphone and hand detector preserved.')
