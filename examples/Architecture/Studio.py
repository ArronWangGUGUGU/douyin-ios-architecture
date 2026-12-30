"""固定素材 → 时间线 → 无声成片 → 本地分片与幂等发布演练。无外部上传。"""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory


def export(timeline, output):
    media = Path(__file__).resolve().parents[1] / "FeedPager/App/Media"
    inputs, filters = [], []
    for i, clip in enumerate(timeline):
        inputs.extend(["-i", str(media / (clip["id"] + ".mp4"))])
        filters.append(f"[{i}:v]trim=start={clip['in']}:duration=2,setpts=PTS-STARTPTS,"
                       f"fps=25,scale=360:640,setsar=1,eq=saturation={clip['saturation']}[v{i}]")
    filters.append("[v0][v1]concat=n=2:v=1:a=0[out]")
    subprocess.run(["ffmpeg", "-v", "error", "-n", *inputs, "-filter_complex", ";".join(filters),
                    "-map", "[out]", "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                    "-movflags", "+faststart", output], check=True)
    frames = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_frames", "-show_entries", "frame=pts_time",
        "-of", "json", output]))["frames"]
    assert len(frames) == 100
    assert all(abs(float(f["pts_time"]) - i / 25) < 1e-5 for i, f in enumerate(frames))


def recover(data, path):
    # 独立文件模拟接收端，每个草稿版本只允许一份确定的成片。
    version = "draft-7:r2"
    key = hashlib.sha256(data).hexdigest()
    parts = [data[i:i+32768] for i in range(0, len(data), 32768)]
    assert len(parts) > 1
    db = sqlite3.connect(path)
    db.executescript("""
        CREATE TABLE chunks(asset, n INTEGER, bytes BLOB, PRIMARY KEY(asset,n));
        CREATE TABLE posts(id INTEGER PRIMARY KEY, version TEXT UNIQUE, asset);
    """)
    with db:
        db.execute("INSERT INTO chunks VALUES(?,?,?)", (key, 0, parts[0]))
    db.close()  # 第一片已落盘，发送端未收到确认
    db = sqlite3.connect(path)
    received = {r[0] for r in db.execute("SELECT n FROM chunks WHERE asset=?", (key,))}
    assert received == {0}
    with db:
        db.executemany("INSERT INTO chunks VALUES(?,?,?)",
                       [(key, i, part) for i, part in enumerate(parts) if i not in received])
    joined = b"".join(r[0] for r in db.execute(
        "SELECT bytes FROM chunks WHERE asset=? ORDER BY n", (key,)))
    assert joined == data

    def commit(asset):
        with db:
            db.execute("INSERT INTO posts(version,asset) VALUES(?,?) ON CONFLICT(version) DO NOTHING",
                       (version, asset))
            post, saved = db.execute("SELECT id,asset FROM posts WHERE version=?", (version,)).fetchone()
            if saved != asset:
                raise ValueError("草稿版本与已确认成片不匹配")
            return post

    first = commit(key)
    assert commit(key) == first
    try:
        commit("different-asset")
    except ValueError:
        pass
    else:
        raise AssertionError("同版本替换成片未被拒绝")
    assert db.execute("SELECT count(*) FROM posts").fetchone() == (1,)
    db.close()
    print("100 frames,", len(data), "bytes,", len(parts), "chunks,", len(parts)-1, "resumed, 1 post")


if __name__ == "__main__":
    with TemporaryDirectory() as folder:
        draft = Path(folder) / "draft.json"
        draft.write_text(json.dumps([{"id": "9701049", "in": 0.4, "saturation": 0},
                                     {"id": "20270648", "in": 0.1, "saturation": 1.2}]))
        output = Path(sys.argv[1]) if len(sys.argv) == 2 else Path(folder) / "render.mp4"
        export(json.loads(draft.read_text()), output)
        recover(output.read_bytes(), Path(folder) / "receiver.sqlite")
