"""Shape-only analysis of the 41.7.0 sample. No weights read or executed."""
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import sys
import zipfile

BASE = "Payload/Aweme.app/videonnsr.bundle/model_rgb_tiny_400x300_inIOI.mlmodel/model.espresso."


def inspect(ipa):
    with zipfile.ZipFile(ipa) as z:
        raw = {kind: z.read(BASE + kind) for kind in ("net", "shape")}
    shapes = json.loads(raw["shape"])["layer_shapes"]
    layers = json.loads(raw["net"])["layers"]
    source = layers[0]["bottom"]
    names = [source] + [layer["top"] for layer in layers]
    assert len(set(names)) == len(names)
    ops = []
    for n, layer in enumerate(layers, 1):
        inputs = [names.index(x) for x in layer["bottom"].split(",")]
        assert all(i < n for i in inputs)
        row = dict(op=layer["type"], inputs=inputs)
        if row["op"] in ("convolution", "deconvolution"):
            row.update(kernel=[layer["Nx"], layer["Ny"]], groups=layer["n_groups"])
        if row["op"] == "deconvolution":
            row["stride"] = [layer["stride_x"], layer["stride_y"]]
        ops.append(row)
    return dict(digests={k: hashlib.sha256(v).hexdigest() for k, v in raw.items()},
                whc=[[shapes[name][k] for k in ("w", "h", "k")] for name in names],
                operations=ops)


def analyse(graph, order=None):
    whc = graph["whc"]
    ops = graph["operations"]
    sizes = [math.prod(d) for d in whc]
    assert len(whc) == len(ops) + 1 and whc[0] == [300, 400, 3]
    assert whc[-1] == [600, 800, 3]
    future = Counter(x for row in ops for x in row["inputs"])
    live = {0}
    peaks, coefficients = [], []
    for i in order or range(1, len(ops) + 1):
        row = ops[i - 1]
        inputs = row["inputs"]
        assert set(inputs) <= live
        if row["op"] == "elementwise":
            assert all(whc[j] == whc[i] for j in inputs)
        if "kernel" in row:
            assert row["groups"] == 1
            weights = math.prod(row["kernel"]) * whc[inputs[0]][2] * whc[i][2]
            coefficients.append(weights)
        live.add(i)
        peaks.append(sum(sizes[j] for j in live))
        for j in inputs:
            future[j] -= 1
            if not future[j]:
                live.remove(j)
    assert live == {len(ops)} and coefficients == [216, 864, 96, 384]
    return dict(kernelElements=coefficients, liveElements=peaks,
                fp16Peak=2 * max(peaks), fp32Peak=4 * max(peaks))


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--inspect":
        print(json.dumps(inspect(sys.argv[2]), indent=2))
    else:
        path = Path(__file__).resolve().parents[2] / "evidence/super-resolution-41.7.0.json"
        graph = json.loads(path.read_text())["graph"]
        if len(sys.argv) == 2:
            assert inspect(sys.argv[1]) == graph
        for label, order in [("file order", None), ("late upsample", [2, 3, 4, 5, 6, 1, 7, 8])]:
            print(label, analyse(graph, order))
