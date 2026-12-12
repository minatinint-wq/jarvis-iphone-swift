"""Register reviewed Swift sources and tiny UI sounds in both iOS build paths."""
from pathlib import Path
import hashlib
import re

root=Path(__file__).resolve().parents[1]
project=root/'JarvisPhone.xcodeproj/project.pbxproj'
text=project.read_text('utf-8')
sources=['JarvisPhone/Core/VideoJob69.swift','JarvisPhone/Services/VideoLibrary69.swift',
    'JarvisPhone/Services/UISound69.swift','JarvisPhone/Views/VideoStatusView69.swift']
tests=['JarvisPhoneTests/Video69Tests.swift']
sounds=['JarvisPhone/Resources/jarvis-ui69-'+name+'.wav' for name in ['reveal','command','success','warning']]

def uid(s):return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
refs=[]
for file in sources+tests+sounds:
    ref,build=uid('ref69:'+file),uid('build69:'+file)
    if ref in text:continue
    kind='sourcecode.swift' if file.endswith('.swift') else 'audio.wav'
    refs.extend([f'{ref} = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = "{file}"; sourceTree = SOURCE_ROOT;}};',
        f'{build} = {{isa = PBXBuildFile; fileRef = {ref};}};'])
    phase='DEE94446A282611C16F7781C' if file in tests else 'F9187E824FE171A6F0EFAE28' if file in sounds else 'AFF87A50730392B6633ACECE'
    text,count=re.subn('('+phase+r' = \{isa = PBX\w+BuildPhase;.*?files = \()',r'\g<1>'+build+', ',text,count=1)
    if count!=1:raise ValueError('Build phase missing: '+phase)
    text,count=re.subn(r'(0A3E27B8CA818264D75C8D81 = \{isa = PBXGroup; children = \()',r'\g<1>'+ref+', ',text,count=1)
    if count!=1:raise ValueError('Source group missing')
text=text.replace('objects = {','objects = {\n'+'\n'.join(refs),1)
text=re.sub(r'CURRENT_PROJECT_VERSION = 68;', 'CURRENT_PROJECT_VERSION = 69;',text)
project.write_text(text,'utf-8')
yml=root/'xtool.yml';value=yml.read_text('utf-8')
for file in sounds:
    if '\n- '+file+'\n' not in value:value+='\n- '+file+'\n'
yml.write_text(value,'utf-8')
for file in ['Support/Phone.plist','Support/WakeWidget.plist']:
    p=root/file
    if p.exists():
        s=p.read_text('utf-8');s=s.replace('<string>68</string>','<string>69</string>')
        if file.endswith('Phone.plist'):
            s=s.replace('Salvar em Fotos as imagens que você capturar pelo JARVIS.','Salvar automaticamente em Fotos os vídeos que você pedir ao JARVIS e as imagens capturadas.')
        p.write_text(s,'utf-8')
print('Registered video queue, UI sounds, and build 69.')
