"""Measure actual timestamps, then replay a hypothetical audio-master scheduler."""
from fractions import Fraction
import json
from pathlib import Path
import subprocess
import tempfile


def probe(path, entries, key):
    raw = subprocess.check_output(["ffprobe", "-v", "error", "-show_entries",
                                   entries, "-of", "json", path])
    return json.loads(raw)[key]


def measure(folder):
    clip = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"
    path = Path(folder) / "clock.mov"
    subprocess.run(["ffmpeg", "-v", "error", "-i", clip, "-f", "lavfi", "-i",
                    "anullsrc=r=48000:cl=mono", "-map", "0:v:0", "-map", "1:a:0",
                    "-t", "4", "-vf", "fps=25,scale=360:640", "-c:v", "libx264",
                    "-g", "25", "-bf", "2", "-x264-params", "b-adapt=0:scenecut=0",
                    "-c:a", "pcm_s16le", path], check=True)
    streams = probe(path, "stream=index,time_base,sample_rate,codec_type", "streams")
    video, audio = streams
    assert (video["codec_type"], audio["codec_type"]) == ("video", "audio")
    packets = probe(path, "packet=stream_index,pts,dts", "packets")
    packets = [p for p in packets if p["stream_index"] == video["index"]]
    assert all(a["dts"] < b["dts"] for a, b in zip(packets, packets[1:]))
    descents = sum(a["pts"] > b["pts"] for a, b in zip(packets, packets[1:]))
    assert descents > 0
    frames = probe(path, "frame=stream_index,pts,nb_samples", "frames")
    pts = [f["pts"] * Fraction(video["time_base"]) for f in frames
           if f["stream_index"] == video["index"]]
    rate = int(audio["sample_rate"])
    count = 0
    for f in frames:
        if f["stream_index"] == audio["index"]:
            assert f["pts"] * Fraction(audio["time_base"]) == Fraction(count, rate)
            count += f["nb_samples"]
    assert len(pts) == 100 and count == rate * 4
    assert pts == [Fraction(i, 25) for i in range(100)]
    print("measured", video["time_base"], audio["time_base"], "samples", count,
          "packet PTS descents", descents, "first PTS", [p["pts"] for p in packets[:5]])
    return pts, rate


def replay(pts, rate, stall_ms):
    # Model only. Decode normally finishes 20 ms early, recovery costs 10 ms/frame.
    ready = Fraction(0)
    dropped, held, worst = [], 0, 0
    for i, target in enumerate(pts):
        ready = max(ready + Fraction(1, 100), target - Fraction(1, 50)) if i else ready
        if i == 25:
            ready += Fraction(stall_ms, 1000)
        audio_clock = Fraction(int(ready * rate), rate)
        late = audio_clock - target
        if late >= Fraction(1, 25):
            dropped.append(i)
        elif late < 0:
            held += 1
        else:
            worst = max(worst, late)
    print("model", stall_ms, "ms, held", held, "dropped", dropped,
          "max retained lateness (ms)", float(worst * 1000))
    return dropped


with tempfile.TemporaryDirectory() as work:
    timeline, sample_rate = measure(work)
    assert replay(timeline, sample_rate, 0) == []
    assert replay(timeline, sample_rate, 60) == [25]
    assert replay(timeline, sample_rate, 200) == [25, 26, 27, 28, 29]
