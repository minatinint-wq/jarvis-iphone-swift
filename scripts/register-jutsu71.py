"""Register gesture-only jutsus; preserve all existing resources and private maps."""
from pathlib import Path
import hashlib,plistlib,re
root=Path(__file__).resolve().parents[1]
project=root/'JarvisPhone.xcodeproj/project.pbxproj';text=project.read_text('utf-8');refs=[]
for file in ['JarvisPhone/Core/Jutsu71.swift','JarvisPhone/Views/JutsuScene71.swift','JarvisPhoneTests/Jutsu71Tests.swift']:
 ref=hashlib.sha256(('ref71:'+file).encode()).hexdigest()[:24].upper();build=hashlib.sha256(('build71:'+file).encode()).hexdigest()[:24].upper()
 if ref in text:continue
 refs += [f'{ref} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{file}"; sourceTree = SOURCE_ROOT;}};',f'{build} = {{isa = PBXBuildFile; fileRef = {ref};}};']
 phase='DEE94446A282611C16F7781C' if file.startswith('JarvisPhoneTests/') else 'AFF87A50730392B6633ACECE'
 text,count=re.subn('('+phase+r' = \{isa = PBX\w+BuildPhase;.*?files = \()',r'\g<1>'+build+', ',text,count=1);assert count==1
 text,count=re.subn(r'(0A3E27B8CA818264D75C8D81 = \{isa = PBXGroup; children = \()',r'\g<1>'+ref+', ',text,count=1);assert count==1
text=text.replace('objects = {','objects = {\n'+'\n'.join(refs),1).replace('CURRENT_PROJECT_VERSION = 70;','CURRENT_PROJECT_VERSION = 71;')
project.write_text(text,'utf-8',newline='\n')
for name in ['JarvisPhone/Info.plist','Support/Phone.plist','Support/WakeWidget.plist']:
 p=root/name
 if p.exists():
  d=plistlib.loads(p.read_bytes())
  if d.get('CFBundleVersion')=='70':d['CFBundleVersion']='71'
  p.write_bytes(plistlib.dumps(d,sort_keys=False))
print('Jutsu sources and revision 71 registered; no new camera, microphone or permission.')
