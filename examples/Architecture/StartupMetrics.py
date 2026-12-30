"""Reanalyse the original simulator measurements, keeping ABBA blocks intact."""
from collections import Counter
import json
from pathlib import Path
from statistics import mean, median

ORDER = ["layout", "late", "late", "layout"]


def measure(sample):
    fields = ("scene", "bound", "prepare", "play", "ready", "motion", "appeared")
    ms = sample["ms"]
    if any(type(ms.get(k)) not in (int, float) or not 0 <= ms[k] < float("inf")
           for k in fields):
        raise ValueError("invalid or missing event")
    if not (ms["scene"] <= ms["bound"] <= ms["prepare"] <= ms["play"] <= ms["motion"]
            and ms["bound"] <= ms["appeared"] <= ms["play"]
            and ms["prepare"] <= ms["ready"] <= ms["motion"]):
        raise ValueError("outside this experiment's event order")
    return dict(prepare=ms["prepare"], appeared=ms["appeared"],
                wait=ms["motion"] - ms["appeared"], motion=ms["motion"])


def analyse(samples):
    if not samples or len(samples) % 4:
        raise ValueError("incomplete block")
    groups = {name: [] for name in set(ORDER)}
    for start in range(0, len(samples), 4):
        block = samples[start:start + 4]
        if [s["mode"] for s in block] != ORDER:
            raise ValueError("unexpected mode order")
        rows = [measure(s) for s in block]
        for mode, row in zip(ORDER, rows):
            groups[mode].append(row)
        delta = {k: (rows[0][k] + rows[3][k] - rows[1][k] - rows[2][k]) / 2
                 for k in rows[0]}
        assert delta["appeared"] + delta["wait"] == delta["motion"]
        print("block", start // 4 + 1, delta)
    for name in ("layout", "late"):
        values = [r["motion"] for r in groups[name]]
        print(name, "n", len(values), "median", median(values),
              "mean", mean(values), "max", max(values))


if __name__ == "__main__":
    data = json.loads((Path(__file__).resolve().parents[1] /
                       "FeedPager/Results/startup.json").read_text())
    assert (data["origin"], data["unit"]) == ("App.init", "ms")
    samples = data["samples"]
    assert Counter(s["mode"] for s in samples) == {"layout": 8, "late": 8}
    analyse(samples)
    for invalid in [samples[:-1], samples[1:5],
                    [dict(samples[0], ms={}), *samples[1:4]],
                    [dict(samples[0], ms=dict(samples[0]["ms"], motion=0)), *samples[1:4]]]:
        try:
            analyse(invalid)
        except ValueError:
            continue
        raise AssertionError("invalid sample accepted")
    print("PASS: truncated, misordered, missing and reversed cases rejected")
