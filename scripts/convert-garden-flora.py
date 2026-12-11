"""Convert Iris 9's pinned mobile graph (CC BY 4.0) to an offline Core ML classifier.
Usage: python scripts/convert-garden-flora.py <iris9-directory> <output.mlpackage>
Requires coremltools, torch, numpy, tflite and tflite-runtime (the independent oracle).
Source https://huggingface.co/brunopaiva15/iris/tree/0d5bd2131f62c7ccbb2af2dbf772e391397ab8b7
"""
import argparse
import hashlib
import json
from pathlib import Path

import coremltools as ct
import numpy as np
import tflite
import torch
import torch.nn.functional as F
from tflite_runtime.interpreter import Interpreter


class Iris9(torch.nn.Module):
    """Express exactly the operations used by the pinned TFLite graph in NCHW."""
    def __init__(self, data):
        super().__init__()
        model = tflite.Model.GetRootAsModel(data)
        graph = model.Subgraphs(0)
        names = {v: k for k, v in vars(tflite.BuiltinOperator).items() if isinstance(v, int)}
        self.operations = []
        self.constant_ids = []
        for i in range(graph.TensorsLength()):
            tensor = graph.Tensors(i)
            buf = model.Buffers(tensor.Buffer())
            if not buf.DataLength():
                continue
            dtype = {tflite.TensorType.FLOAT16: "<f2", tflite.TensorType.FLOAT32: "<f4",
                     tflite.TensorType.INT32: "<i4"}[tensor.Type()]
            value = np.frombuffer(buf.DataAsNumpy(), dtype=dtype).reshape(tuple(tensor.ShapeAsNumpy()))
            self.register_buffer(f"c{i}", torch.from_numpy(value.astype("float32")))
            self.constant_ids.append(i)
        for i in range(graph.OperatorsLength()):
            op = graph.Operators(i)
            name = names[model.OperatorCodes(op.OpcodeIndex()).BuiltinCode()]
            ins, outs = list(map(int, op.InputsAsNumpy())), list(map(int, op.OutputsAsNumpy()))
            assert len(outs) == 1
            activation, args = 0, ()
            if name in ("CONV_2D", "DEPTHWISE_CONV_2D", "ADD", "MUL", "FULLY_CONNECTED"):
                option = {"CONV_2D": tflite.Conv2DOptions, "DEPTHWISE_CONV_2D": tflite.DepthwiseConv2DOptions,
                          "ADD": tflite.AddOptions, "MUL": tflite.MulOptions,
                          "FULLY_CONNECTED": tflite.FullyConnectedOptions}[name]()
                table = op.BuiltinOptions()
                if table:
                    option.Init(table.Bytes, table.Pos)
                    activation = option.FusedActivationFunction()
                if name in ("CONV_2D", "DEPTHWISE_CONV_2D"):
                    sh, sw = option.StrideH(), option.StrideW()
                    assert option.DilationHFactor() == option.DilationWFactor() == 1
                    dims = graph.Tensors(ins[0]).ShapeAsNumpy()
                    _, kh, kw, _ = graph.Tensors(ins[1]).ShapeAsNumpy()
                    # TFLite SAME on a strided layer can add an extra trailing pixel.
                    ph, pw = (max(0, (int(n) - 1) // s * s + int(k) - int(n))
                              if option.Padding() == tflite.Padding.SAME else 0
                              for n, k, s in zip(dims[1:3], (kh, kw), (sh, sw)))
                    args = ((pw // 2, pw - pw // 2, ph // 2, ph - ph // 2),
                            (sh, sw), int(dims[3]) if name == "DEPTHWISE_CONV_2D" else 1)
            if name == "MEAN":
                assert getattr(self, f"c{ins[1]}").tolist() == [1, 2]
                args = (graph.Tensors(outs[0]).ShapeLength() == 4,)
            self.operations.append((name, ins, outs[0], activation, args))
        self.input_id, self.output_id = int(graph.Inputs(0)), int(graph.Outputs(0))

    def forward(self, image):
        values = {i: getattr(self, f"c{i}") for i in self.constant_ids}
        values[self.input_id] = image
        for name, inputs, out, activation, args in self.operations:
            x, *rest = [values[i] for i in inputs]
            if name == "DEQUANTIZE":
                result = x
            elif name in ("CONV_2D", "DEPTHWISE_CONV_2D"):
                weight, bias = rest
                pad, stride, groups = args
                order = (0, 3, 1, 2) if name == "CONV_2D" else (3, 0, 1, 2)
                result = F.conv2d(F.pad(x, pad) if any(pad) else x, weight.permute(order), bias, stride, groups=groups)
            elif name == "HARD_SWISH":
                result = F.hardswish(x)
            elif name == "MEAN":
                result = x.mean(dim=(2, 3), keepdim=args[0])
            elif name == "FULLY_CONNECTED":
                result = F.linear(x.flatten(1), *rest)
            elif name == "ADD":
                result = x + rest[0]
            elif name == "MUL":
                result = x * rest[0]
            elif name == "SOFTMAX":
                result = F.softmax(x, dim=1)
            else:
                raise ValueError(name)
            if activation == tflite.ActivationFunctionType.RELU:
                result = F.relu(result)
            elif activation == tflite.ActivationFunctionType.RELU6:
                result = F.relu6(result)
            else:
                assert activation == tflite.ActivationFunctionType.NONE, activation
            values[out] = result
        return values[self.output_id]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    def read(name, sha):
        data = (args.cache / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != sha:
            raise ValueError(f"Unexpected {name}")
        return data

    data = read("plants.tflite", "a919ae6a24f7e7717a36d5213a800a3410f7cee0f694f5014ba8eb07f0a6caa3")
    keys = read("labels.txt", "b70fe9ba0fb2d8689285764568a06bbffe8bfa013caa8e15d63a2a19dfdd77dd").decode().splitlines()
    meta = json.loads(read("model.json", "473d532bf2461e6c16ed4d5991b5d5ab6564b671f46fdcb05a4233a546533ceb"))
    labels = [meta["species"][k] for k in keys]
    assert len(set(labels)) == len(labels) == 1569
    torch.set_num_threads(2)
    net = Iris9(data).eval()
    oracle = Interpreter(model_content=data, num_threads=2)
    oracle.allocate_tensors()
    rng = np.random.default_rng(61)
    with torch.no_grad():
        for img in [rng.uniform(0, 255, (1, 320, 320, 3)).astype("float32"),
                    np.broadcast_to(np.linspace(0, 255, 320, dtype="float32")[None,:,None,None], (1,320,320,3)).copy()]:
            oracle.set_tensor(oracle.get_input_details()[0]["index"], img)
            oracle.invoke()
            expected = oracle.get_tensor(oracle.get_output_details()[0]["index"])
            sample = torch.from_numpy(img).permute(0, 3, 1, 2)
            actual = net(sample).numpy()
            np.testing.assert_allclose(actual, expected, atol=2e-5, rtol=2e-3)
            assert actual.argmax() == expected.argmax()
        traced = torch.jit.trace(net, sample, check_trace=False)
    converted = ct.convert(traced, inputs=[ct.ImageType(name="image", shape=(1, 3, 320, 320))],
                           classifier_config=ct.ClassifierConfig(labels), minimum_deployment_target=ct.target.iOS17)
    converted.author = "Bruno Paiva (Iris 9); Core ML conversion for Jarvis"
    converted.license = "CC BY 4.0 https://creativecommons.org/licenses/by/4.0/"
    converted.short_description = "Iris 9 offline plant classifier, 1,569 output classes"
    converted.save(str(args.output))


if __name__ == "__main__":
    main()

