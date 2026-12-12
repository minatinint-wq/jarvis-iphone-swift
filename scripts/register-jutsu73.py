from pathlib import Path
import hashlib,json,plistlib,re
root=Path(__file__).resolve().parents[1]
project=root/'JarvisPhone.xcodeproj/project.pbxproj';text=project.read_text('utf-8');objects=[]
files={
 'JarvisPhone/Core/VisualJutsu73.swift':('sourcecode.swift','AFF87A50730392B6633ACECE'),
 'JarvisPhone/Services/VisualSealDetector73.swift':('sourcecode.swift','AFF87A50730392B6633ACECE'),
 'JarvisPhoneTests/VisualJutsu73Tests.swift':('sourcecode.swift','DEE94446A282611C16F7781C'),
 'JarvisPhone/Resources/JutsuSeals73.mlpackage':('folder.mlpackage','AFF87A50730392B6633ACECE'),
 'JarvisPhone/Resources/JutsuSeals73-LICENSE.txt':('text','F9187E824FE171A6F0EFAE28'),
 'JarvisPhone/Resources/JutsuSeals73.json':('text.json','F9187E824FE171A6F0EFAE28')}
manifest=json.loads((root/'JarvisPhone/Resources/JutsuSeals73.json').read_text('utf-8'))
for photo in manifest['reference_photos']:
 p=root/'JarvisPhone/Resources'/photo['file'];assert hashlib.sha256(p.read_bytes()).hexdigest()==photo['sha256']
 files['JarvisPhone/Resources/'+photo['file']]=('image.jpeg','F9187E824FE171A6F0EFAE28')
for file,(kind,phase) in files.items():
 ref=hashlib.sha256(('ref73:'+file).encode()).hexdigest()[:24].upper();build=hashlib.sha256(('build73:'+file).encode()).hexdigest()[:24].upper()
 if ref in text:continue
 objects.extend([f'{ref} = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = "{file}"; sourceTree = SOURCE_ROOT;}};',f'{build} = {{isa = PBXBuildFile; fileRef = {ref};}};'])
 text,n=re.subn('('+phase+r' = \{isa = PBX\w+BuildPhase;.*?files = \()',r'\g<1>'+build+', ',text,count=1);assert n==1
 text,n=re.subn(r'(0A3E27B8CA818264D75C8D81 = \{isa = PBXGroup; children = \()',r'\g<1>'+ref+', ',text,count=1);assert n==1
text=text.replace('objects = {','objects = {\n'+'\n'.join(objects),1).replace('CURRENT_PROJECT_VERSION = 72;','CURRENT_PROJECT_VERSION = 73;')
project.write_text(text,'utf-8',newline='\n')
for name in ['JarvisPhone/Info.plist','Support/Phone.plist','Support/WakeWidget.plist']:
 p=root/name
 if p.exists():
  data=plistlib.loads(p.read_bytes())
  if data.get('CFBundleVersion')=='72':data['CFBundleVersion']='73'
  p.write_bytes(plistlib.dumps(data,sort_keys=False))
xtool=root/'xtool.yml';y=xtool.read_text('utf-8')
for file in files:
 if file.startswith('JarvisPhone/Resources/') and '\n- '+file+'\n' not in y:y+='\n- '+file+'\n'
xtool.write_text(y,'utf-8')
print('Registered visual detector, compiled model, 14 reference photos and native tests; build 73')
