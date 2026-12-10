"""Convert the pinned PlantCLEF mobile model for the on-device plant recognizer."""
import argparse
import hashlib
import json
from pathlib import Path
import coremltools as ct
import timm
import torch
from safetensors.torch import load_file

parser = argparse.ArgumentParser()
parser.add_argument("cache", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
# https://huggingface.co/PlantNet/mobilenetv4-conv-s-plantclef2024
# revision 119d3f3bf1ea7029e7248288b9ad5314fa02a0bc
def checked(name, digest):
    file = args.cache / name
    if hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected file: {name}")
    return file

weights = checked("model.safetensors", "61b49d6f81b2afbe07bda80c4695aecd936298c6097c989cbf0a62c5a8c46966")
rows = json.loads(checked("labels.json", "1226fcbab5441062429cb7e332b89e657b4f15757f0d28a6db6787584c024c41").read_bytes())
config = json.loads(checked("config.json", "37e12d223771dbe88ea1cb8554dc94809e1b4ac68c2e2644f444354f8b1783b0").read_bytes())
assert [r["species_id"] for r in rows] == config["label_names"]
labels = [r["species"] for r in rows]
assert len(set(labels)) == 7806
torch.set_num_threads(2)
net = timm.create_model(config["architecture"], pretrained=False, num_classes=len(labels))
net.load_state_dict(load_file(str(weights)), strict=True)

class Classifier(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.net = net
        for key in ("mean", "std"):
            self.register_buffer(key, torch.tensor(config["pretrained_cfg"][key]).view(1, 3, 1, 1))

    def forward(self, rgb):
        return self.net((rgb - self.mean) / self.std).softmax(dim=1)

model = Classifier().eval()
with torch.no_grad():
    traced = torch.jit.trace(model, torch.zeros(1, 3, 512, 512))
converted = ct.convert(traced, inputs=[ct.ImageType(name="image", shape=(1,3,512,512), scale=1/255)],
                       classifier_config=ct.ClassifierConfig(labels), minimum_deployment_target=ct.target.iOS17)
converted.author = "Pl@ntNet; Core ML conversion for Jarvis"
converted.license = "Apache-2.0"
converted.save(str(args.output))

