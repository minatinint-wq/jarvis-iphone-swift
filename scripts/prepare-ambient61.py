"""Stage the unmodified BirdNET+ v3.0.1 Core ML model and localized names for offline inference."""
import csv
import hashlib
import os
from pathlib import Path
import shutil
import tempfile
import time
from urllib.parse import quote
from urllib.request import Request, urlopen
import zipfile


RESOURCES = Path(__file__).resolve().parents[1] / "JarvisPhone" / "Resources"
CACHE = Path(os.environ.get("JARVIS_BIRDNET_CACHE", Path(tempfile.gettempdir()) / "jarvis-birdnet-3.0.1"))
RECORD = "https://zenodo.org/records/24362980"
MODEL = "BirdNET+_V3.0_Global_12K_FP16.mlpackage"
LABELS = "BirdNET+_V3.0_Global_12K_Labels.csv"
TAXONOMY_LICENSE = "https://raw.githubusercontent.com/birdnet-team/birdnet-taxonomy/047431696fd53a3a7fbf95dc6777c87c058bd8fb/LICENSE-DATA.md"
ASSETS = {
    MODEL + ".zip": "74791818c86f5073c4739b347d0307311d1db19c057a6337abefb6f45d8322d0",
    LABELS: "88d976477fac81127ac8ac4c215c37749d0a6537944112ea606d321317cb7640",
    "MODEL_LICENSE.txt": "42ee5f54ac7992463b34c9b4676923f955a3ce86c187fcf35ec8f009cc278dbc",
    "ACCEPTABLE_USE.txt": "4495ebf9a088a83f902bbbef95ec17f635b51c94ade5d95b5d248646ea70a04e",
    "LICENSE-DATA.md": "b13248ac1bea55059c3802ddb343a82ed0e52806df2c77a8f8763b394f25aedd",
}


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fetch(name, digest):
    path = CACHE / name
    if path.is_file() and sha256(path) == digest:
        return path
    urls = [TAXONOMY_LICENSE] if name == "LICENSE-DATA.md" else [
        f"{RECORD}/files/{quote(name)}?download=1",
        f"https://zenodo.org/api/records/24362980/files/{quote(name)}/content",
    ]
    for attempt in range(4):
        url = urls[attempt % len(urls)]
        with tempfile.NamedTemporaryFile(dir=CACHE, delete=False) as temp:
            tmp = Path(temp.name)
        try:
            req = Request(url, headers={"User-Agent": "Jarvis-iOS/BirdNET-build"})
            with urlopen(req, timeout=180) as response, tmp.open("wb") as out:
                shutil.copyfileobj(response, out, 1024 * 1024)
            if sha256(tmp) != digest:
                raise ValueError(f"Checksum mismatch for {name}")
            tmp.replace(path)
            return path
        except (OSError, ValueError) as exc:
            print(f"{name}: {exc}", flush=True)
            if attempt == 3:
                raise
            time.sleep(2 ** attempt)
        finally:
            tmp.unlink(missing_ok=True)


def stage():
    CACHE.mkdir(parents=True, exist_ok=True)
    RESOURCES.mkdir(parents=True, exist_ok=True)
    assets = {name: fetch(name, digest) for name, digest in ASSETS.items()}
    # Only copy standard MLPackage members from the checksum-pinned official export.
    package = RESOURCES / "BirdSound61.mlpackage"
    with zipfile.ZipFile(assets[MODEL + ".zip"]) as archive:
        for part in ("Manifest.json", "Data/com.apple.CoreML/model.mlmodel", "Data/com.apple.CoreML/weights/weight.bin"):
            dst = package / part
            dst.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=dst.parent, delete=False) as out:
                tmp = Path(out.name)
            try:
                with archive.open(MODEL + "/" + part) as src, tmp.open("wb") as out:
                    shutil.copyfileobj(src, out, 1024 * 1024)
                tmp.chmod(0o644)
                tmp.replace(dst)
            finally:
                tmp.unlink(missing_ok=True)

    with assets[LABELS].open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    birds = sum(row["taxon_group"] == "Aves" for row in rows)
    if len(rows) != 11725 or birds != 9788 or any(int(row["ix"]) != i for i, row in enumerate(rows)):
        raise ValueError("BirdNET output index or label count mismatch")
    lines = []
    for row in rows:
        if row["taxon_group"] == "Aves":
            title = row["common_name_pt"] or row["scientific_name"]
            lines.append(title + "\t" + row["scientific_name"])
        else:
            lines.append("\t")
    (RESOURCES / "BirdSound61Labels.tsv").write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    credit = (
        "BirdNET+ V3.0 Global 12K, release 3.0.1 (FP16 Core ML, original weights).\n"
        "Mario Lasseck, Maximilian Eibl, Holger Klinck and Stefan Kahl.\n"
        "Chemnitz University of Technology, Museum fuer Naturkunde Berlin, Cornell Lab of Ornithology.\n"
        "Source: https://doi.org/10.5281/zenodo.24362980\n"
        "Code and documentation: https://github.com/birdnet-team/birdnet-V3.0-dev\n\n"
        "BirdSound61Labels.tsv adapts the BirdNET+ Taxonomy v0.5 labels from this release.\n"
        "The table retains model order and Latin and Portuguese bird names; other fields are omitted.\n"
        "This adaptation is distributed under CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/\n"
        "Source: https://github.com/birdnet-team/birdnet-taxonomy\n"
    )
    for name in ("LICENSE-DATA.md", "MODEL_LICENSE.txt", "ACCEPTABLE_USE.txt"):
        credit += "\n" + name + "\n\n" + assets[name].read_text(encoding="utf-8") + "\n"
    (RESOURCES / "BirdSound61Notices.txt").write_bytes(credit.encode("utf-8"))
    print(f"BirdNET+ 3.0.1 FP16 ready: {birds} bird species, {len(rows)} aligned outputs.")


if __name__ == "__main__":
    stage()
