"""本机实时 UDP 回环。按接收到的关键帧时间戳推演中途加入，不发往公网。"""
import json
from pathlib import Path
import socket
import subprocess
import tempfile
import time


def receive(path, interval):
    source = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as rx:
        rx.bind(("127.0.0.1", 0))
        rx.settimeout(0.3)
        port = rx.getsockname()[1]
        sender = subprocess.Popen([
            "ffmpeg", "-v", "error", "-re", "-i", str(source),
            "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono", "-t", "4",
            "-map", "0:v:0", "-map", "1:a:0", "-c:a", "aac",
            "-vf", "fps=25,scale=360:640", "-c:v", "libx264", "-crf", "23",
            "-preset", "veryfast", "-tune", "zerolatency", "-bf", "0",
            "-sc_threshold", "0", "-g", str(interval), "-flags", "+cgop",
            "-f", "mpegts", f"udp://127.0.0.1:{port}?pkt_size=1316"])
        try:
            deadline = time.monotonic() + 20
            with path.open("wb") as out:
                while time.monotonic() < deadline:
                    try:
                        packet, address = rx.recvfrom(65535)
                    except socket.timeout:
                        if sender.poll() is not None:
                            break
                        continue
                    if address[0] == "127.0.0.1":
                        out.write(packet)
                else:
                    raise TimeoutError("发送端未按期结束")
            if sender.wait() != 0:
                raise RuntimeError("FFmpeg 发送失败")
        finally:
            if sender.poll() is None:
                sender.kill()
                sender.wait()


def inspect(path, interval):
    frames = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_frames", "-show_entries",
        "frame=media_type,key_frame,pts_time", "-of", "json", path]))["frames"]
    video = [f for f in frames if f["media_type"] == "video"]
    audio = [float(f["pts_time"]) for f in frames if f["media_type"] == "audio"]
    pts = [float(f["pts_time"]) for f in video]
    assert len(pts) == 100 and audio
    for track in (pts, audio):
        assert all(b > a for a, b in zip(track, track[1:]))
    keys = [round((pts[i] - pts[0]) * 1000) for i, f in enumerate(video) if f["key_frame"]]
    assert keys == list(range(0, 4000, interval * 40))
    joins = [100, 900, 1100, 1900]
    waits = [min(k for k in keys if k >= j) - j for j in joins]
    return dict(gopFrames=interval, bytes=path.stat().st_size, videoFrames=len(pts),
                audioFrames=len(audio), firstVideoMinusAudioMs=round((pts[0]-audio[0])*1000, 2),
                keyframesMs=keys, joinMs=joins, waitForKeyframeMs=waits)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "loopback.ts"
        results = []
        for interval in (25, 50):
            receive(path, interval)
            results.append(inspect(path, interval))
        print(json.dumps(results, indent=2))
