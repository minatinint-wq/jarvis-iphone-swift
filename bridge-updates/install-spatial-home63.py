"""Install the rev63 typed controls in an existing Jarvis phone bridge, preserving other hooks."""
import os
from pathlib import Path
import sys
import tempfile

root = Path(sys.argv[1]).resolve(strict=True)
kernel, session = root / "handset.py", root / "session.cjs"
js, py = session.read_text(encoding="utf8"), kernel.read_text(encoding="utf8")
needle = "    if(this.spatialProbe){reply("
before = """    if(job.action==='home63'){
      if(this.closed)return;
      if(this.spatialProbe){reply({ok:false,message:'Aguarde a consulta em andamento.'});return;}
      const probe=this.handsetFactory();this.spatialProbe=probe;
      try{
        const ans=await probe.ask({kind:'spatial-home63',control:job.control,color:job.color,installation,requestId});
        if(!this.closed&&this.installationId===installation)reply(ans.spatialPanel||{ok:false,message:'Sem confirmação da Tuya.'});
      }catch{if(!this.closed&&this.installationId===installation)reply({ok:false,message:'Falha ao consultar a Tuya.'});}
      finally{probe.stop();if(this.spatialProbe===probe)this.spatialProbe=null;}
      return;
    }
"""
phase = "    if(job.action==='home63'){"
if phase in js:
    start = js.index(phase)
    end = js.index("\n    }",start) + len("\n    }")
    if js.count(phase) != 1 or "kind:'spatial-home63'" not in js[start:end]:
        raise SystemExit("Hook de sessão inesperado.")
    js = js[:start]+before.rstrip("\n")+js[end:]
else:
    if js.count(needle) != 1:
        raise SystemExit("Ponto de integração do painel não identificado.")
    js = js.replace(needle,before+needle)
hook = '        if job.get("kind") == "spatial-interpret":'
src = '''        if job.get("kind") == "spatial-home63":
            from spatial_home63 import run
            return {"spatialPanel": run(self.tools, job.get("control"), job.get("color"),
                                         installation=job.get("installation"), request_id=job.get("requestId"),
                                         journal=root / "config" / ".spatial-home63.sqlite3")}
'''
stage = '        if job.get("kind") == "spatial-home63":'
if py.count(hook) != 1 or py.count(stage) > 1:
    raise SystemExit("Ponto de integração do iPhone não identificado.")
if stage in py:
    start,end = py.index(stage),py.index(hook)
    if start>=end or "from spatial_home63 import run" not in py[start:end] or py[start:end].count('if job.get("kind")') != 1:
        raise SystemExit("Hook de ferramentas inesperado.")
    py = py[:start]+src+py[end:]
else:
    py=py.replace(hook,src+hook)

def install(dest, data):
    if dest.exists() and dest.read_bytes()==data:
        return
    with tempfile.NamedTemporaryFile(dir=root,delete=False) as tmp:
        tmp.write(data)
        name=tmp.name
    try:
        os.replace(name,dest)
    finally:
        Path(name).unlink(missing_ok=True)

helper=Path(__file__).with_name("spatial_home63.py")
install(root/helper.name,helper.read_bytes())
install(kernel,py.encode("utf8"))
install(session,js.encode("utf8"))
