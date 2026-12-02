"""Convert pinned CC0 Quaternius GLBs to the native spatial format, using Blender.

blender -b -t 2 --python scripts/build-quaternius-library.py -- sources.json output
Only public, licensed models are inputs. Room scans must never enter this pipeline.
"""
import bpy
import hashlib
import importlib.util
import json
import re
import struct
import sys
from pathlib import Path
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
args = sys.argv[sys.argv.index("--") + 1:]
sources = json.loads(Path(args[0]).read_text(encoding="utf-8"))
OUT = Path(args[1]); OUT.mkdir(parents=True, exist_ok=True)
loader = importlib.util.spec_from_file_location("rig_baker", ROOT / "scripts/build-animated-characters.py")
baker = importlib.util.module_from_spec(loader); loader.loader.exec_module(baker)
baker.OUT = OUT
PAGES = {
    "mech_pack": "animatedmech", "cyberpunk_pack": "cyberpunkgamekit",
    "dinosaurs_pack": "animateddinosaurs", "animals_pack": "ultimateanimatedanimals",
    "single_knight_pack": "knightcharacter", "easy_enemies_pack": "easyenemy",
    "medieval_village_pack": "medievalvillage", "nature_pack": "ultimatenature",
    "house_interior_pack": "ultimatehomeinterior", "survival_pack": "survival",
}
GROUPS = {"mech_pack": "mechas", "cyberpunk_pack": "cyberpunk", "dinosaurs_pack": "dinossauros",
          "animals_pack": "animais", "single_knight_pack": "fantasia", "easy_enemies_pack": "criaturas",
          "medieval_village_pack": "medieval", "nature_pack": "natureza", "house_interior_pack": "interiores", "survival_pack": "aventura"}
TITLES = {
    "George": "Mecha George", "Leela": "Mecha Leela", "Mike": "Mecha Mike", "Stan": "Mecha Stan",
    "Character": "Explorador cyberpunk", "Enemy_2Legs": "Sentinela bípede", "Enemy_Flying": "Drone cyberpunk", "Enemy_Large": "Guardião cyberpunk",
    "Computer": "Terminal cyberpunk", "Computer_Large": "Console cyberpunk", "TV_1": "Monitor cyberpunk",
    "Tank": "Tanque de energia", "Turret_Cannon": "Torreta sci-fi", "Lootbox": "Baú tecnológico", "Light_Street_1": "Luminária neon", "Sign_1": "Letreiro cyberpunk",
    "Trex": "Tiranossauro", "Triceratops": "Tricerátopo", "Velociraptor": "Velociraptor", "Stegosaurus": "Estegossauro",
    "Husky": "Husky", "Wolf": "Lobo", "Stag": "Cervo", "Alpaca": "Alpaca", "KnightCharacter": "Cavaleiro",
    "Frog": "Sapo", "Spider": "Aranha", "Wasp": "Vespa", "Well": "Poço medieval", "Cauldron": "Caldeirão",
    "MarketStand_1": "Banca medieval", "Bonfire_Lit": "Fogueira medieval", "CommonTree_1": "Árvore verde",
    "PineTree_Snow_1": "Pinheiro nevado", "PalmTree_1": "Palmeira", "Rock_Moss_1": "Rocha de musgo", "Flowers": "Flores",
    "Light_Desk": "Luminária de mesa", "Houseplant_1": "Planta de interior", "Couch_Small1": "Poltrona",
    "Tent": "Barraca", "Radio": "Rádio de expedição", "FirstAidKit": "Kit de primeiros socorros",
}

def key(row):
    return "q_" + re.sub(r"[^a-z0-9]+", "_", row["pack"] + "_" + row["name"], flags=re.I).lower().strip("_")

def static(row, identifier):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=row["path"])
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bounds = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    low = Vector(tuple(min(p[i] for p in bounds) for i in range(3)))
    high = Vector(tuple(max(p[i] for p in bounds) for i in range(3)))
    extent = max(high-low); scale = 1 / extent
    center = (low+high)/2
    normalize = Matrix(((scale,0,0,-center.x*scale),(0,0,scale,-low.z*scale),(0,-scale,0,center.y*scale),(0,0,0,1)))
    parts, files, triangles = [], [], 0
    for obj in meshes:
        mesh = obj.data; mesh.calc_loop_triangles(); world = normalize @ obj.matrix_world
        normals = world.to_3x3().inverted().transposed(); uv = mesh.uv_layers.active
        for mi in sorted({t.material_index for t in mesh.loop_triangles}):
            vertices = []
            for triangle in mesh.loop_triangles:
                if triangle.material_index != mi: continue
                for li in triangle.loops:
                    v = mesh.vertices[mesh.loops[li].vertex_index]; n = normals @ v.normal; n.normalize()
                    t = uv.data[li].uv if uv else (0,0)
                    vertices.append((*(world @ v.co),*n,t[0],1-t[1]))
            stem = f"Spatial_{identifier}_{len(parts)}"; path = OUT/(stem+".mesh")
            path.write_bytes(b"JSP1"+struct.pack("<II",len(vertices),len(vertices)//3)+b"".join(struct.pack("<8f",*v) for v in vertices)+struct.pack(f"<{len(vertices)}I",*range(len(vertices))))
            files.append(baker.digest(path));part = {"mesh":path.name,"roughness":0.7,"metalness":0.05}
            material = mesh.materials[mi] if mesh.materials else None
            if material:
                part["baseColor"] = list(material.diffuse_color)
                bsdf = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"),None) if material.use_nodes else None
                if bsdf:
                    part["baseColor"] = list(bsdf.inputs["Base Color"].default_value)
                    part["roughness"] = float(bsdf.inputs["Roughness"].default_value)
                    part["metalness"] = float(bsdf.inputs["Metallic"].default_value)
                    if bsdf.inputs["Base Color"].links:
                        texture = bsdf.inputs["Base Color"].links[0].from_node
                        if texture.type == "TEX_IMAGE" and texture.image:
                            path=OUT/(stem+"_Color.texture");texture.image.filepath_raw=str(path);texture.image.file_format="PNG";texture.image.save()
                            part["Color"]=path.name;part["baseColor"]=[1,1,1,1];files.append(baker.digest(path))
            parts.append(part);triangles += len(vertices)//3
    return {"id":identifier,"parts":parts,"files":files,"triangles":triangles,"heightMeters":float((high.z-low.z)*scale)}

def animated(row, identifier):
    # Reuse the verified native skinner exporter, with a public pinned GLB input.
    source = OUT / "source-inputs"; source.mkdir(exist_ok=True)
    name=identifier.removeprefix("animated_")
    path=source/(name+".glb");path.write_bytes(Path(row["path"]).read_bytes())
    baker.SOURCES=source;baker.PROVENANCE[name]={"source":row["url"],"sha256":row["sha256"]}
    candidates={}
    for action in row["animations"]:
        label=action.split("|")[-1]
        for canonical, endings in {"Idle":["idle","idle_neutral","flying"],"Walk":["walk","walking"],"Run":["run","gallop"],"Attack":["attack","headbutt","punch","swordattackjump"],"Wave":["wave","hello"],"Dance":["dance"],"Jump":["jump"],"Death":["death","dead"]}.items():
            if any(label.lower()==v or label.lower().endswith("_"+v) for v in endings):
                candidates.setdefault(canonical,action)
    assert "Idle" in candidates,(row["name"],row["animations"])
    height = 1.65 if row["pack"] in ["mech_pack","single_knight_pack","cyberpunk_pack"] else 0.8 if row["pack"]=="dinosaurs_pack" else 0.55
    entry=baker.export(name,height,list(candidates.values()),TITLES[row["name"]],"Quaternius / Tomás Laulhé","CC0-1.0")
    rigpath=OUT/entry["rig"];rig=json.loads(rigpath.read_text());aliases={v:k for k,v in candidates.items()}
    for clip in rig["animations"]: clip["name"]=aliases[clip["name"]]
    rigpath.write_bytes(json.dumps(rig,separators=(",",":")).encode())
    entry["files"]=[baker.digest(OUT/f["file"]) for f in entry["files"]]
    entry["animations"]=list(candidates);entry["placementScale"]=0.35
    return entry

entries=[]
for row in sources:
    assert hashlib.sha256(Path(row["path"]).read_bytes()).hexdigest()==row["sha256"]
    identifier=("animated_" if row["skins"] and row["animations"] else "")+key(row)
    try:
        entry=animated(row,identifier) if row["skins"] and row["animations"] else static(row,identifier)
        entry.update(title=TITLES[row["name"]],author="Quaternius / Tomás Laulhé",license="CC0-1.0",source=row["url"],sourceSHA256=row["sha256"],licenseSource="https://quaternius.com/packs/"+PAGES[row["pack"]]+".html",pack=row["pack"],category=GROUPS[row["pack"]],aliases=[TITLES[row["name"]].lower()],footprintMeters=0.24)
        # Measure actual bind-pose extents, not a fixed radius that ignores tails.
        points=[]
        for part in entry["parts"]:
            data=(OUT/part["mesh"]).read_bytes();count=struct.unpack_from("<I",data,4)[0]
            points.extend(struct.unpack_from("<3f",data,12+i*32) for i in range(count))
        entry["footprintMeters"]=round(max((x*x+z*z)**0.5 for x,y,z in points)+0.025,4)
        assert entry["triangles"]<350000
        assert len(entry["files"])<=180 and all(f["bytes"]<25*1024*1024 for f in entry["files"])
        entries.append(entry);(OUT/"catalog-models.json").write_text(json.dumps(entries,ensure_ascii=False,indent=2),encoding="utf-8")
        print("QUATERNIUS_READY",entry["id"],entry["triangles"],flush=True)
    except Exception as error:
        print("QUATERNIUS_FAILED",row["name"],repr(error),flush=True)
        raise
print("QUATERNIUS_COMPLETE",len(entries),sum("rig" in e for e in entries),flush=True)
