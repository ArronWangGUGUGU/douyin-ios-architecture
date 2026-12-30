"""Interrupt a real localhost transfer. Wall-clock recovery costs below are synthetic."""
from http.client import HTTPConnection, IncompleteRead
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread

from Adaptive import decode, encode


def run(folder):
    starts, high = encode(folder, 540)
    low_starts, low = encode(folder, 180)
    assert starts == low_starts
    parts = {p.name: p for p in folder.glob("*.ts")}

    class Origin(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            name = self.path[1:]
            if name not in parts:
                self.send_error(404)
                return
            data = parts[name].read_bytes()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data[:len(data)//2] if name == "540-03.ts" else data)
            self.close_connection = True

    with HTTPServer(("127.0.0.1", 0), Origin) as server:
        worker = Thread(target=server.serve_forever)
        worker.start()

        def fetch(name):
            conn = HTTPConnection(*server.server_address, timeout=5)
            try:
                conn.request("GET", "/" + name)
                response = conn.getresponse()
                assert response.status == 200
                data = response.read()
                result = folder / ("received-" + name)
                result.write_bytes(data)
                return result
            finally:
                conn.close()

        try:
            try:
                fetch("540-03.ts")
                raise AssertionError("accepted truncated response")
            except IncompleteRead as error:
                assert len(error.partial) == high[3] // 2
                assert not (folder / "received-540-03.ts").exists()
                print("discarded bytes", len(error.partial), "expected", high[3])
            wrong = fetch("180-04.ts")
            replacement = fetch("180-03.ts")
        finally:
            server.shutdown()
            worker.join()

    files = [parts[f"540-{i:02d}.ts"] for i in range(9)]
    last = decode(files[:3])[-1]["pts"]
    expected = last + 3600
    assert expected == starts[3]

    def eligible(path):
        frames = decode([path])
        delta = frames[0]["pts"] - expected
        print(path.name, "first PTS", frames[0]["pts"], "gap ticks", delta)
        return (len(frames) == 25 and frames[0]["key_frame"] == 1
                and all(f["pts"] == expected + 3600*i for i, f in enumerate(frames)))

    assert not eligible(wrong) and eligible(replacement)
    files[3] = replacement
    frames = decode(files)
    assert len(frames) == 225
    for i, frame in enumerate(frames):
        assert frame["width"] == (180 if 75 <= i < 100 else 540)
        assert frame["pts"] == starts[0] + i * 3600
    print("PTS before/switch/return", last, expected, frames[100]["pts"])
    print("225 frames continuous, alternate bytes", low[3])

    # Budget starts at the original request. The first transfer is cut halfway.
    # After detection, both alternatives assume a healthy new connection.
    for width, size in ((540, high[3]), (180, low[3])):
        elapsed = 50 + (high[3]//2)*8/1000 + 80 + 50 + size*8/450 + 20
        for buffer in (500, 1200, 1500):
            print(width, "buffer ms", buffer, "recovery ms", round(elapsed, 2),
                  "stall ms", round(max(0, elapsed - buffer), 2))


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        run(Path(directory))
