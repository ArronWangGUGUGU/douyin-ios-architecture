"""Encode real aligned segments, then simulate serial requests at synthetic rates."""
import json
from pathlib import Path
import subprocess
import tempfile

WIDTHS = (180, 360, 540)
TRACE = [4000, 4000, 4000, 450, 450, 1200, 4000, 4000, 4000]  # kbit/s per request


def decode(files):
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "frame=key_frame,pts,width", "-of", "json", "concat:" + "|".join(map(str, files))
    ]))["frames"]


def encode(folder, width):
    clip = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-i", clip, "-an", "-t", "9",
                    "-vf", f"fps=25,scale={width}:-2", "-c:v", "libx264",
                    "-threads", "1", "-preset", "veryfast", "-crf", "24",
                    "-g", "25", "-keyint_min", "25", "-sc_threshold", "0",
                    "-bf", "0", "-f", "segment", "-segment_time", "1",
                    folder / f"{width}-%02d.ts"], check=True)
    files = sorted(folder.glob(f"{width}-*.ts"))
    assert len(files) == len(TRACE)
    frames = decode(files)
    assert len(frames) == 225
    starts = [f["pts"] for f in frames if f["key_frame"]]
    assert [i for i, f in enumerate(frames) if f["key_frame"]] == list(range(0, 225, 25))
    assert all(f["pts"] - starts[0] == i * 3600 for i, f in enumerate(frames))
    return starts, [f.stat().st_size for f in files]


def simulate(sizes, trace, policy):
    # The nominal estimate is the offline average of each representation.
    nominal = {w: sum(sizes[w]) * 8 / (len(trace) * 1000) for w in WIDTHS}
    buffer = startup = stalled = 0
    choices = []
    for i in range(len(trace)):
        if policy == "high":
            width = WIDTHS[-1]
        elif not i:
            width = WIDTHS[0]
        else:
            estimate = trace[i-1]
            if policy == "guard":
                estimate = 0.8 * min(trace[max(0, i-2):i])
            width = max((w for w in WIDTHS if nominal[w] <= estimate), default=WIDTHS[0])
            if policy == "guard" and buffer < 1.5:
                width = WIDTHS[0]
        choices.append(width)
        elapsed = 0.05 + sizes[width][i] * 8 / (1000 * trace[i])
        if not i:
            startup = elapsed
        else:
            stalled += max(0, elapsed - buffer)
        buffer = max(0, buffer - elapsed) + 1
    return dict(widths=choices, startupMs=round(startup * 1000), stallMs=round(stalled * 1000),
                switches=sum(a != b for a, b in zip(choices, choices[1:])))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        variants = [encode(Path(tmp), width) for width in WIDTHS]
        measured = {w: row[1] for w, row in zip(WIDTHS, variants)}
        selected = simulate(measured, TRACE, "guard")["widths"]
        mixed = decode([Path(tmp) / f"{w}-{i:02d}.ts" for i, w in enumerate(selected)])
        assert len(mixed) == 225
        assert [f["width"] for f in mixed] == [w for w in selected for _ in range(25)]
        assert all(f["pts"] - mixed[0]["pts"] == i * 3600 for i, f in enumerate(mixed))
        print("mixed decode:", len(mixed), "frames with continuous PTS")
    assert all(times == variants[0][0] for times, _ in variants)
    sizes = measured
    print("segment bytes", sizes)
    for trace in (TRACE, [4000] * 9, [200] * 9):
        for policy in ("high", "last", "guard"):
            result = simulate(sizes, trace, policy)
            print(trace[3], policy, result)
            if policy != "high":
                # Changing the future cannot change an already made choice.
                for i in range(len(trace)):
                    other = trace[:i] + [123] * (len(trace) - i)
                    assert simulate(sizes, other, policy)["widths"][:i+1] == result["widths"][:i+1]
