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
    if name=='finalize-life':source=source.replace("'RoomReference68Tests')","'RoomReference68Tests','Video69Tests')")
    (root/(name+'69.py')).write_text(source,'utf-8')
print('Generated private packagers; verify their revision gates before use.')
