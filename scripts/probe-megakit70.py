"""Read-only public API/schema checks, no personal GPS or credentials."""
from pathlib import Path
import concurrent.futures,json,time,urllib.request,urllib.parse

out=Path('D:/JARVIS/PROJETO/work/megakit70');out.mkdir(parents=True,exist_ok=True)
def url(base,**params):return base+'?'+urllib.parse.urlencode(params)
checks={
 'museum':url('https://3d-api.si.edu/api/v1.0/content/file/search',q='Triceratops',file_type='usdz'),
 'panorama': 'https://api.polyhaven.com/files/kiara_1_dawn',
 'molecule':url('https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/caffeine/record/JSON',record_type='3d'),
 'terrain':url('https://api.opentopodata.org/v1/mapzen',locations='-23.55,-46.63|-23.551,-46.631'),
 'street':url('https://api.panoramax.xyz/api/search',bbox='-46.64,-23.56,-46.62,-23.54',limit=1),
 'nature':url('https://api.inaturalist.org/v1/observations/species_counts',lat=-23.55,lng=-46.63,radius=5,quality_grade='research',per_page=2),
 'books':url('https://openlibrary.org/search.json',q='Machado de Assis',limit=2,fields='key,title,author_name,first_publish_year,isbn'),
 'marine':url('https://marine-api.open-meteo.com/v1/marine',latitude=-23.97,longitude=-46.32,current='wave_height,wave_direction,wave_period,sea_surface_temperature',cell_selection='sea'),
 'radar':'https://api.rainviewer.com/public/weather-maps.json',
 'radio':url('https://de1.api.radio-browser.info/json/stations/search',name='jazz',limit=2,hidebroken='true'),
 'series':url('https://api.tvmaze.com/search/shows',q='The Expanse'),
 'solar':url('https://ccmc.gsfc.nasa.gov/DONKI/WS/get/FLR',startDate='2026-12-05',endDate='2026-12-12')}
def run(pair):
 name,endpoint=pair;start=time.monotonic()
 try:
  req=urllib.request.Request(endpoint,headers={'User-Agent':'JARVIS-MegaKit70 personal research'})
  with urllib.request.urlopen(req,timeout=35) as r:raw=r.read(2_000_001)
  assert len(raw)<=2_000_000
  body=json.loads(raw);(out/(name+'.json')).write_bytes(raw)
  if name=='museum':ok=bool(body.get('rows')) and all(r['content']['file_type']=='usdz' for r in body['rows'])
  elif name=='panorama':ok='url' in body['hdri']['1k']['hdr']
  elif name=='molecule':ok=bool(body['PC_Compounds'][0]['coords'][0]['conformers'][0]['z'])
  elif name=='terrain':ok=len(body['results'])==2
  elif name=='street':ok=isinstance(body.get('features'),list)
  elif name=='nature':ok=isinstance(body.get('results'),list)
  elif name=='books':ok=bool(body.get('docs'))
  elif name=='marine':ok=isinstance(body.get('current',{}).get('wave_height'),(int,float))
  elif name=='radar':ok=bool(body.get('radar',{}).get('past'))
  elif name=='radio':ok=bool(body) and 'url_resolved' in body[0]
  elif name=='series':ok=bool(body) and 'show' in body[0]
  else:ok=isinstance(body,list)
  return {'feature':name,'schema_ok':ok,'bytes':len(raw),'seconds':round(time.monotonic()-start,2)}
 except Exception as exc:return {'feature':name,'schema_ok':False,'error':type(exc).__name__,'http':getattr(exc,'code',None)}
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:results=list(pool.map(run,checks.items()))
report={'synthetic_location':'City-centre test coordinates, not user GPS','results':results,'requires_device_or_setup':['music','custom_audio','body','uwb','headphones','ocm_key','wled','home_assistant'],'physical_iphone_test':False}
(out/'api-verification.json').write_text(json.dumps(report,indent=2),'utf-8')
print(json.dumps(report,indent=2))
