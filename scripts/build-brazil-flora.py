"""Build the exact JBRJ Brazilian checklist crosswalk for the two bundled visual models.

Usage: python scripts/build-brazil-flora.py <jbrj-393.434.zip> <street-labels.json> <iris-model.json> <output.tsv>
The taxon/vernacular/distribution fields come from the CC BY 4.0 snapshot identified below.
Do not filter a classifier's scores to this list or renormalize them.
"""
import argparse
from collections import defaultdict
import csv
import hashlib
import io
import json
from pathlib import Path
import zipfile


def checked(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected contents: {path}")
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("archive", "street", "iris", "output"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    z = zipfile.ZipFile(io.BytesIO(checked(args.archive, "c4d5ce2d72bb4522de913ef1077ab1e6b79f9e971dff63971948f580a006d2c6")))
    def rows(table):
        return csv.DictReader(io.TextIOWrapper(z.open(table + ".txt"), encoding="utf-8"),
                              delimiter="\t", quoting=csv.QUOTE_NONE)
    taxa = {}
    by_name = defaultdict(list)
    by_authored_name = defaultdict(list)
    for row in rows("taxon"):
        if row["kingdom"] != "Plantae" or row["taxonRank"] != "ESPECIE":
            continue
        # Respect the hybrid marker when the dataset stores it in scientificName.
        name = row["genus"] + " " + row["specificEpithet"]
        if row["scientificName"].startswith(row["genus"] + " × "):
            name = row["genus"] + " × " + row["specificEpithet"]
        row["canonical"] = name
        taxa[row["id"]] = row
        by_name[name].append(row)
        by_authored_name[row["scientificName"]].append(row)
    common = defaultdict(list)
    recorded = set()
    for row in rows("vernacularname"):
        word = " ".join(row["vernacularName"].split()).strip()
        if row["language"] == "PORTUGUES" and word and word not in common[row["id"]]:
            common[row["id"]].append(word)
    for row in rows("distribution"):
        if row["countryCode"] == "BR":
            recorded.add(row["id"])

    street = [r["species"] for r in json.loads(checked(args.street, "1226fcbab5441062429cb7e332b89e657b4f15757f0d28a6db6787584c024c41"))]
    garden = list(json.loads(checked(args.iris, "473d532bf2461e6c16ed4d5991b5d5ab6564b671f46fdcb05a4233a546533ceb"))["species"].values())
    indexed = {}
    street_labels, garden_labels = set(street), set(garden)
    for label in sorted(set(street + garden)):
        words = label.split()
        name = " ".join(words[:3] if len(words) > 2 and words[1] == "×" else words[:2])
        # Skip infraspecific labels, homonyms with competing accepted identities
        # and species names without a BR distribution in the pinned snapshot.
        if any(w in ("subsp.", "var.", "f.") for w in words):
            continue
        candidates = by_authored_name.get(label) or by_name.get(name, [])
        if name == label:
            # Iris provides accepted scientific names without author citations.
            # Resolve a unique accepted spelling before considering synonyms.
            accepted_names = [r for r in candidates if r["taxonomicStatus"] == "NOME_ACEITO"]
            candidates = accepted_names or candidates
        ids = {r["id"] if r["taxonomicStatus"] == "NOME_ACEITO" else r["acceptedNameUsageID"] for r in candidates}
        if len(ids) != 1:
            continue
        ident = ids.pop()
        accepted = taxa.get(ident)
        if not accepted or accepted["taxonomicStatus"] != "NOME_ACEITO" or ident not in recorded:
            continue
        preferred = common[ident][0] if common[ident] else ""
        models = ("S" if label in street_labels else "") + ("I" if label in garden_labels else "")
        indexed[label] = (accepted["canonical"], preferred, ident, models)
    with args.output.open("w", encoding="utf-8", newline="\n") as out:
        out.write("# Flora e Funga do Brasil, Instituto de Pesquisas Jardim Botânico do Rio de Janeiro, v393.434.\n"
                  "# https://doi.org/10.15468/1mtkaw | https://ipt.jbrj.gov.br/jbrj/resource?r=lista_especies_flora_brasil&v=393.434\n"
                  "# Adapted subset: accepted Brazilian plant species, exact model-label crosswalk, first Portuguese vernacular if present.\n"
                  "# CC BY 4.0 https://creativecommons.org/licenses/by/4.0/\n"
                  "# GardenFlora61 uses Iris 9 by Bruno Paiva, converted from TFLite to Core ML.\n"
                  "# https://huggingface.co/brunopaiva15/iris/tree/0d5bd2131f62c7ccbb2af2dbf772e391397ab8b7 | CC BY 4.0\n"
                  "# model label\taccepted scientific name\tPortuguese name\tFlora do Brasil taxon ID\tmodels: S StreetFlora, I Iris\n")
        for label, values in indexed.items():
            out.write("\t".join([label, *values]) + "\n")
    for title, labels in [("StreetFlora", street), ("Iris 9", garden)]:
        records = {indexed[l][0] for l in labels if l in indexed}
        print(f"{title}: {len(labels)} classes, {len(records)} unique accepted species with BR distributions")
    print(f"{len(indexed)} class labels, {len({v[0] for v in indexed.values()})} unique accepted species")

if __name__ == "__main__":
    main()

