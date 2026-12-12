"""Adapt the previous verified private packaging, with explicit revision gates."""
from pathlib import Path
root=Path('D:/JARVIS/CACHE/ios-dev')
for name in ['prepare-life','finalize-life']:
    source=(root/(name+'68.py')).read_text('utf-8')
    source=source.replace('revision 68','revision 69').replace('REV67/','REV68/').replace('REV68','REV69')
    # The previous IPA remains REV68; only the new release destination is REV69.
    source=source.replace('RELEASES/REV69/Jarvis-Arc-iPhone.ipa\')','RELEASES/REV68/Jarvis-Arc-iPhone.ipa\')',1) if name=='prepare-life' else source
    source=source.replace("=='68'","=='69'").replace('=="68"','=="69"').replace("'revision':'68'","'revision':'69'")
    source=source.replace('"revision": "68"','"revision": "69"').replace("'revision': '68'","'revision': '69'")
    source=source.replace('build="68"','build="69"')
    if name=='finalize-life':source=source.replace("'RoomReference68Tests')","'RoomReference68Tests','Video69Tests')")
    if name=='prepare-life':
        check='''with ZipFile(target) as checked:
    sounds=json.loads((cache/'build-src/docs/ui-audio69.json').read_text('utf-8'))
    for cue in sounds:
        data=checked.read(prefix+cue['file'])
        assert len(data)==cue['bytes'] and hashlib.sha256(data).hexdigest()==cue['sha256']
    assert 'vídeos' in plistlib.loads(checked.read(prefix+'Info.plist'))['NSPhotoLibraryAddUsageDescription']
'''
        source=source.replace("report={'revision':'69'",check+"report={'revision':'69'",1)
    if name=='finalize-life':
        evidence='''report['video69']={'provider':'private Kaggle notebook; Wan2.2 TI2V 5B; free quota only',
    'output':'1280x704, 121 frames, 24 fps, 50 steps',
    'progress':'Measured step time after three steps; resilient SSE replay; no repeated submission',
    'phone':'Bounded authenticated chunk download with SHA256, local cache and add-only Photos permission',
    'audio':'Four offline ElevenLabs v3 cues, 0.4865s each; no audio-session or system-volume change',
    'physical_device':'Pending Photos permission, gesture/VR coexistence and subjective playback volume'}
evidence=Path('D:/JARVIS/PROJETO/work/video-ui69/video-generation-verification.json')
if evidence.exists():report['video69']['generation_test']=json.loads(evidence.read_text('utf-8'))
'''
        source=source.replace('report_file.write_text(json.dumps(report,indent=2,ensure_ascii=False)',evidence+'report_file.write_text(json.dumps(report,indent=2,ensure_ascii=False)',1)
    (root/(name+'69.py')).write_text(source,'utf-8')
print('Generated private packagers; verify their revision gates before use.')
