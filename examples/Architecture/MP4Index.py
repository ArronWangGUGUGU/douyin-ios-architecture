"""Read the repo's single-video, nonfragmented MP4. Compare every sample to ffprobe."""
import json
from pathlib import Path
import struct
import subprocess
import tempfile

CLIP = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"


def boxes(data, start, end):
    while start < end:
        if end - start < 8:
            raise ValueError("short header")
        size, kind = struct.unpack_from(">I4s", data, start)
        header = 8
        if size == 1:
            if end - start < 16:
                raise ValueError("short large header")
            size, header = struct.unpack_from(">Q", data, start + 8)[0], 16
        elif size == 0:
            size = end - start
        if size < header or start + size > end:
            raise ValueError("invalid box boundary")
        yield kind.decode("ascii"), start, start + header, start + size
        start += size


def inspect(path):
    data = path.read_bytes()
    root = list(boxes(data, 0, len(data)))
    print(path.name, [(name, start, end - start) for name, start, _, end in root])
    children = root
    for name in ("moov", "trak", "mdia", "minf", "stbl"):
        (box,) = [row for row in children if row[0] == name]
        children = list(boxes(data, box[2], box[3]))
    table = {name: data[start:end] for name, _, start, end in children}

    def records(key, fmt):
        buf = table[key]
        rows = list(struct.iter_unpack(">" + fmt, buf[8:]))
        assert len(rows) == struct.unpack_from(">I", buf, 4)[0]
        return rows

    default, count = struct.unpack_from(">II", table["stsz"], 4)
    sizes = ([default] * count if default else
             list(struct.unpack(">" + str(count) + "I", table["stsz"][12:])))
    offsets = records("stco", "I") if "stco" in table else records("co64", "Q")
    runs = records("stsc", "III")
    assert runs[0][0] == 1
    positions, run = [], 0
    for chunk, (pos,) in enumerate(offsets, 1):
        if run + 1 < len(runs) and runs[run + 1][0] == chunk:
            run += 1
        for _ in range(runs[run][1]):
            positions.append(pos)
            pos += sizes[len(positions)-1]
    sync = {s for s, in records("stss", "I")} if "stss" in table else set(range(1, count+1))
    dts, tick = [], 0
    for repeat, delta in records("stts", "II"):
        for _ in range(repeat):
            dts.append(tick)
            tick += delta
    ctts = [0] * count
    if "ctts" in table:
        fmt = "Ii" if table["ctts"][0] == 1 else "II"
        ctts = [offset for repeat, offset in records("ctts", fmt) for _ in range(repeat)]
    probe = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "packet=pos,size,pts,dts,flags", "-of", "json", path]))["packets"]
    assert len(probe) == len(positions) == len(dts) == len(ctts) == count
    # The sample has a constant timeline translation. Not a general edit-list parser.
    shift = probe[0]["dts"] - dts[0]
    samples = []
    for i, packet in enumerate(probe):
        pos, size = positions[i], sizes[i]
        assert (pos, size) == (int(packet["pos"]), int(packet["size"]))
        assert any(lo <= pos < pos + size <= hi for name, _, lo, hi in root if name == "mdat")
        assert (i+1 in sync) == ("K" in packet["flags"])
        assert dts[i] + shift == packet["dts"]
        assert dts[i] + shift + ctts[i] == packet["pts"]
        samples.append(data[pos:pos+size])
    print("chunks", len(offsets), "runs", runs[:3], "sync", sorted(sync)[:10],
          "shift", shift, "first", positions[0], sizes[0], "ctts", ctts[:4])
    return samples


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        baseline = inspect(CLIP)
        for label, flags in [("tail", []), ("front", ["-movflags", "+faststart"])]:
            target = Path(tmp) / (label + ".mp4")
            subprocess.run(["ffmpeg", "-v", "error", "-i", CLIP, "-map", "0:v:0",
                            "-c", "copy", *flags, target], check=True)
            assert inspect(target) == baseline
    for invalid in (b"123", struct.pack(">I4s", 99, b"moov")):
        try:
            list(boxes(invalid, 0, len(invalid)))
        except ValueError:
            continue
        raise AssertionError("bad boundary accepted")
    print("PASS: three layouts with", len(baseline), "identical video samples")
