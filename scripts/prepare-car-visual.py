"""Fetch pinned, personally licensed Core ML assets; no inference/cloud keys."""
from pathlib import Path
import hashlib,json,urllib.request,zipfile,shutil

root=Path(__file__).resolve().parents[1];resources=root/'JarvisPhone/Resources'
cache=root/'.car-model-cache';cache.mkdir(exist_ok=True)
base='https://github.com/bmoldo/carvision/releases/download/v5.13.0/'
assets={
 'car_classifier_coreml_fp16.mlpackage.zip':('104cefdc786559ae30303cdfa1e9c1883c0134dd17aaddc4e1884d2d5b887ff7',None),
 'class_mapping.json':('ec5ae6e9f14553fafc5fafd529ae440af56ceede2a625240191b1ae1fc4aad0e','CarVisualClasses.json'),
 'confusion_pairs.json':('d05757b913cb345d4718fdd3e34eaca9b3eac9f86c8e0992cc6522871ac86115','CarVisualConfusions.json'),
 'model_manifest.json':('ffa64c2519326a791d3b2a7c60768e98acb2e18dc7ace9ac8f6105e59649b0fc','CarVisualManifest.json'),
}
for name,(digest,dest) in assets.items():
 file=cache/name
 if not file.exists():
  with urllib.request.urlopen(base+name,timeout=90) as response:file.write_bytes(response.read())
 assert hashlib.sha256(file.read_bytes()).hexdigest()==digest,name
 if dest:shutil.copy2(file,resources/dest)
package=resources/'AutoVisionCars.mlpackage';package.mkdir(exist_ok=True)
with zipfile.ZipFile(cache/'car_classifier_coreml_fp16.mlpackage.zip') as z:
 for entry in z.infolist():
  if entry.is_dir():continue
  rel=Path(entry.filename);assert rel.parts[0]=='car_classifier.mlpackage'
  target=(package/Path(*rel.parts[1:])).resolve();assert target.is_relative_to(package.resolve())
  target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(z.read(entry))
assert len(json.loads((resources/'CarVisualClasses.json').read_text()))==897
print('AutoVision v5.13.0: 897 classes, Core ML package hashes verified; noncommercial personal use')
