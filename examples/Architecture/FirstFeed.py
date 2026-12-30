"""两级命中对照。只在回环端口提供固定的演示记录与媒体前缀。"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
import time
from urllib.request import build_opener, ProxyHandler

sample = Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4"
prefix = sample.read_bytes()[:384 * 1024]
record = dict(owner="demo", video="9701049", version=1, expires=200)
manifest = json.dumps(record).encode()
http = build_opener(ProxyHandler({}))


class Origin(BaseHTTPRequestHandler):
    def do_GET(self):
        resources = {"/first": manifest, "/9701049.1": prefix}
        if self.path not in resources:
            self.send_error(404)
            return
        time.sleep(0.16)
        body = resources[self.path]
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def first_frame(data):
    # 真实解码，比较原文件与前缀输出的第一帧。
    return subprocess.run(["ffmpeg", "-v", "error", "-i", "pipe:0", "-frames:v", "1",
                           "-an", "-pix_fmt", "gray", "-f", "rawvideo", "-"],
                          input=data, stdout=subprocess.PIPE, check=True).stdout


def launch(base, cached, media_key):
    with TemporaryDirectory() as tmp:
        directory = Path(tmp)
        meta = directory / "first"
        if cached:
            meta.write_text(json.dumps(cached))
        if media_key:
            (directory / media_key).write_bytes(prefix)
        requests = []

        def fetch(key):
            requests.append(key)
            with http.open(base + "/" + key, timeout=4) as response:
                return response.read()

        start = time.monotonic()
        local = json.loads(meta.read_text()) if meta.exists() else None
        if not local or local["owner"] != "demo" or local["expires"] <= 100:
            local = json.loads(fetch("first"))
        key = f"{local['video']}.{local['version']}"
        assert key == "9701049.1"
        media = directory / key
        data = media.read_bytes() if media.exists() else fetch(key)
        received = round((time.monotonic() - start) * 1000, 1)
        assert first_frame(data) == reference
        return requests, received


if __name__ == "__main__":
    reference = first_frame(sample.read_bytes())
    assert len(reference) == 720 * 1280
    key = "9701049.1"
    cases = [("miss", None, None, ["first", key]), ("list", record, None, [key]),
             ("media", None, key, ["first"]), ("both", record, key, []),
             ("expired", dict(record, expires=100), key, ["first"]),
             ("account", dict(record, owner="other"), None, ["first", key]),
             ("revision", record, "9701049.0", [key])]
    with ThreadingHTTPServer(("127.0.0.1", 0), Origin) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            for name, cached, media, expected in cases:
                requests, ms = launch(f"http://127.0.0.1:{server.server_port}", cached, media)
                assert requests == expected
                print(name, requests, ms, "ms")
        finally:
            server.shutdown()
