"""Pinned ONNX -> PyTorch -> Core ML conversion with numeric and detection parity."""
from pathlib import Path
import argparse,hashlib,json,urllib.request,time,zipfile
import numpy as np
import onnx,onnxruntime as ort,torch,coremltools as ct
from onnx2torch import convert
from PIL import Image

p=argparse.ArgumentParser();p.add_argument('--output',required=True);a=p.parse_args()
root=Path(a.output);root.mkdir(parents=True,exist_ok=True)
commit='07f4d3231f43f97cbd37653c793825f1dbc94d0e'
base='https://raw.githubusercontent.com/Kazuhito00/NARUTO-HandSignDetection/'+commit+'/'
model=root/'jutsu.onnx'
model.write_bytes(urllib.request.urlopen(base+'model/yolox/yolox_nano.onnx',timeout=60).read())
digest='8a12da84bdf35fa68f11a53aca1e775f49c8545995a21e54b5a32be2d19d9901'
assert hashlib.sha256(model.read_bytes()).hexdigest()==digest
license=urllib.request.urlopen(base+'LICENSE',timeout=60).read()
(root/'JutsuSeals73-LICENSE.txt').write_bytes(license)
torch.set_num_threads(2)
network=convert(onnx.load(model)).eval()
example=torch.zeros(1,3,416,416,dtype=torch.float32)
traced=torch.jit.trace(network,example,strict=False)
core=ct.convert(traced,inputs=[ct.TensorType(name='images',shape=(1,3,416,416),dtype=np.float32)],
    outputs=[ct.TensorType(name='detections')],convert_to='mlprogram',minimum_deployment_target=ct.target.iOS17,
    compute_precision=ct.precision.FLOAT16)
core.author='Kazuhito Takahashi; Core ML conversion for personal JARVIS prototype'
core.license='MIT (upstream model repository); see bundled notice'
core.short_description='YOLOX-Nano Naruto hand-seal image detector. Raw BGR 0..255, top-left pad114, 416px.'
core.user_defined_metadata['source_commit']=commit
core.user_defined_metadata['source_sha256']=digest
dest=root/'JutsuSeals73.mlpackage';core.save(str(dest))
session=ort.InferenceSession(str(model),providers=['CPUExecutionProvider'])
native=ct.models.MLModel(str(dest),compute_units=ct.ComputeUnit.CPU_ONLY)
rows=[]
for kind,value in [('zero',np.zeros((1,3,416,416),np.float32)),('gray',np.full((1,3,416,416),114,np.float32)),
                   ('noise',np.random.default_rng(73).uniform(0,255,(1,3,416,416)).astype(np.float32))]:
    reference=session.run(None,{'images':value})[0]
    with torch.no_grad():intermediate=traced(torch.from_numpy(value)).numpy()
    np.testing.assert_allclose(intermediate,reference,rtol=.0002,atol=.0002)
    start=time.perf_counter();result=native.predict({'images':value})['detections'];elapsed=(time.perf_counter()-start)*1000
    assert result.shape==(1,3549,21) and np.isfinite(result).all()
    score_ref=reference[:,:,4:5]*reference[:,:,5:]
    score_result=result[:,:,4:5]*result[:,:,5:]
    delta=float(np.max(np.abs(score_ref-score_result)))
    assert delta<.025,(kind,delta)
    assert float(np.max(np.abs(reference[:,:,:4]-result[:,:,:4])))<.25
    rows.append({'input':kind,'max_score_difference':delta,'mac_cpu_predict_ms':elapsed,'scope':'conversion parity, not iPhone performance'})
manifest={'source':'https://github.com/Kazuhito00/NARUTO-HandSignDetection','source_commit':commit,'onnx_sha256':digest,
 'onnx_bytes':model.stat().st_size,'input':'float32 [1,3,416,416] BGR 0..255, aspect-preserving top-left pad114',
 'output':'float32 [1,3549,21]; raw YOLOX; grids8/16/32; objectness*class; labels skip initial None',
 'classes':['rat','ox','tiger','hare','dragon','snake','horse','ram','monkey','bird','dog','boar','clasp','unknown','mizunoe'],
 'unmapped_output_class':15,'conversion_parity':rows,'iphone_validation':'pending',
 'files':[{'file':str(f.relative_to(dest)).replace('\\','/'),'bytes':f.stat().st_size,'sha256':hashlib.sha256(f.read_bytes()).hexdigest()} for f in sorted(dest.rglob('*')) if f.is_file()]}
(root/'JutsuSeals73.json').write_text(json.dumps(manifest,indent=2),'utf-8')
print(json.dumps({'model':str(dest),'parity':rows}))
