"""Exact rational display simulation driven by the decoded frame PTS in the sample."""
from collections import Counter
from fractions import Fraction as F
import json
from pathlib import Path
import subprocess

clip = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"
probe = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-select_streams", "v:0",
    "-show_entries", "stream=time_base:frame=pts", "-of", "json", clip]))
scale = F(probe["streams"][0]["time_base"])
pts = [f["pts"] * scale for f in probe["frames"]]
assert pts == [F(i, 25) for i in range(225)]


def render(hz, speed=F(1), recover=False, catch_up=True, freeze=False):
    # Synthetic display deadlines span the half-open one-second interval [0,1).
    selected, skipped = [], []
    next_frame, showing = 0, None
    for tick in range(hz):
        wall = F(tick, hz)
        # A separate experiment suspends the media clock at 400 ms for 200 ms.
        elapsed = wall - min(F(1, 5), max(F(0), wall - F(2, 5))) if freeze else wall
        media = elapsed * speed
        candidates = []
        while next_frame < len(pts) and pts[next_frame] <= media:
            ready = pts[next_frame] / speed
            if recover and 10 <= next_frame <= 14:
                ready = F(3, 5)  # burst delivered after an interruption
            if ready > wall:
                break
            candidates.append(next_frame)
            next_frame += 1
            if not catch_up:
                break
        if candidates:
            showing = candidates[-1]
            skipped.extend(candidates[:-1])
        assert showing is not None and pts[showing] <= media
        selected.append(showing)
    assert selected == sorted(selected)
    return selected, skipped


for hz in (60, 120):
    for speed in (F(1), F(3, 2), F(2)):
        timeline, dropped = render(hz, speed)
        counts = Counter(timeline)
        assert not dropped and sum(counts.values()) == hz
        print(hz, str(speed), "source frames", len(counts), "refresh histogram",
              dict(sorted(Counter(counts.values()).items())))
        if speed == 1:
            assert len(counts) == 25
            assert Counter(counts.values()) == ({2: 15, 3: 10} if hz == 60 else {4: 5, 5: 20})

fast, dropped = render(60, recover=True)
fifo, none = render(60, recover=True, catch_up=False)
assert dropped == [10, 11, 12, 13, 14] and not none
assert fast[24:36] == [9] * 12
for i in (24, 35, 36, 37, 40, 43, 44, 45):
    print("tick", i, "latest", fast[i], "FIFO", fifo[i],
          "FIFO age ms", round(float(F(i, 60)-pts[fifo[i]])*1000, 2))
assert fast[36] == 15 and fifo[36] == 10
assert fast[-1] == fifo[-1] == 24
print("first equal after recovery", next(i for i in range(36, 60) if fast[i] == fifo[i]))

assert next(i for i in range(36, 60) if fast[i] == fifo[i]) == 43
frozen, skipped = render(60, recover=True, freeze=True)
assert frozen[36] == 10 and frozen[-1] == 19 and not skipped
print("paused clock at recovery", frozen[36], "last", frozen[-1])
