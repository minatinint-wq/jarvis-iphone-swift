"""Fit only a conservative probability calibration; test on different photos.
This does NOT retrain the neural-network weights. Runs the production Swift
preprocessing and Core ML classifier on a Mac, never a cloud inference API.
"""
from pathlib import Path
import subprocess,tempfile,json,math,statistics,shutil

root=Path(__file__).resolve().parents[1];resources=root/'JarvisPhone/Resources'
fixtures=root/'JarvisPhoneTests/Resources/CarVision';out=root/'CarVisualEvidence';out.mkdir(exist_ok=True)
rows_meta=json.loads((fixtures/'fixtures.json').read_text())
assert len(rows_meta)==6 and len({r['file'] for r in rows_meta})==6
with tempfile.TemporaryDirectory(prefix='jarvis-car-') as t:
 work=Path(t)
 subprocess.run(['xcrun','coremlcompiler','compile',str(resources/'AutoVisionCars.mlpackage'),str(work)],check=True)
 shutil.copy2(root/'scripts/car-visual-probe.swift',work/'main.swift')
 subprocess.run(['xcrun','swiftc',str(root/'JarvisPhone/Core/CarVisualRecognition.swift'),str(root/'JarvisPhone/Services/CarVisualClassifier.swift'),str(work/'main.swift'),'-o',str(work/'probe')],check=True)
 subprocess.run([str(work/'probe'),str(resources),str(fixtures),str(work/'AutoVisionCars.mlmodelc'),str(out/'raw.json')],check=True)
rows=json.loads((out/'raw.json').read_text());labels=json.loads((resources/'CarVisualClasses.json').read_text());index={x['class_name']:x['index'] for x in labels}
train=[r for r in rows if r['split']=='calibration'];test=[r for r in rows if r['split']=='test']
assert len(train)==15 and len(test)==15 and not ({r['file'] for r in train}&{r['file'] for r in test})
def probabilities(logits,temp):
 maximum=max(logits);e=[math.exp((x-maximum)/temp) for x in logits];total=sum(e);return [v/total for v in e]
def loss(temp):return statistics.mean(-math.log(max(1e-12,probabilities(r['logits'],temp)[index[r['label']]])) for r in train)
temperature=min([round(1+i*.05,2) for i in range(41)],key=loss)
wrong=[]
for r in train:
 p=probabilities(r['logits'],temperature);best=max(range(len(p)),key=p.__getitem__)
 if labels[best]['class_name']!=r['label'] and labels[best]['rarity']!='BACKGROUND':wrong.append(p[best])
minimum=round(max(.65,min(.99,max(wrong,default=0)+.03)),4)
calibration={'temperature':temperature,'minimumProbability':minimum,'scope':'Probability calibration only; original model weights unchanged','calibrationPhotos':3,'testPhotos':3,'variantsPerPhoto':5,'originalTrainingOverlap':'Unknown: public photos might have appeared in upstream pretraining'}
(resources/'CarVisualCalibration.json').write_text(json.dumps(calibration,indent=2)+'\n')
pairs=json.loads((resources/'CarVisualConfusions.json').read_text())
details=[]
for r in rows:
 p=probabilities(r['logits'],temperature);order=sorted(range(len(p)),key=p.__getitem__,reverse=True);i=order[0];row=labels[i]
 accepted=row['rarity']!='BACKGROUND' and p[i]>=max(minimum,{'COMMON':.4,'UNCOMMON':.5,'RARE':.6,'ULTRA_RARE':.65,'EPIC':.67,'LEGENDARY':.7}.get(row['rarity'],.7)) and p[i]-p[order[1]]>=max(.12,next((pair.get('margin_threshold') or .12 for pair in pairs if {pair['class_a'],pair['class_b']}=={row['class_name'],labels[order[1]]['class_name']}),.12))
 details.append({k:v for k,v in r.items() if k!='logits'}|{'predicted':row['class_name'],'confidence':round(p[i],5),'correct':row['class_name']==r['label'],'accepted':accepted})
evaluation=[r for r in details if r['split']=='test'];clean=[r for r in evaluation if r['variant']=='clean']
summary={'scope':'Six public, labeled car photographs; not a broad accuracy benchmark or physical iPhone measurement','calibration':calibration,'testCases':len(evaluation),'testTop1Correct':sum(r['correct'] for r in evaluation),'testAccepted':sum(r['accepted'] for r in evaluation),'testAcceptedWrong':sum(r['accepted'] and not r['correct'] for r in evaluation),'cleanCorrect':sum(r['correct'] for r in clean),'medianCPUInferenceMs':round(statistics.median(r['milliseconds'] for r in details),2),'cases':details}
(out/'report.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps({k:v for k,v in summary.items() if k!='cases'}))
assert summary['cleanCorrect']>=2,'Production Core ML path failed the small clean-photo smoke benchmark'
assert summary['testAcceptedWrong']==0,'Confident incorrect classifications in held-out perturbations; needs investigation'
