"""Loopback only. One active transfer, one waiting prefetch, a fixed retry budget."""
from http.client import HTTPConnection, IncompleteRead
from http.server import BaseHTTPRequestHandler, HTTPServer
from threading import Thread

OLD, NEW = b"A" * 65536, b"B" * 65536
CUT = 16384


class Origin(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        trace = self.server.trace
        trace.append((self.path, self.headers.get("Range"), self.headers.get("If-Range")))
        mode = self.server.mode
        status, tag, body, partial = 200, '"v1"', OLD, False
        if self.path == "/next":
            body = b"preview"
        elif len(trace) == 1:
            partial = True
        elif mode == "changed":
            tag, body = '"v2"', NEW
        else:
            status, body = 206, OLD[CUT:]
            if mode == "wrongTag":
                tag = '"v2"'
            partial = mode == "cutTwice"
        self.send_response(status)
        self.send_header("ETag", tag)
        self.send_header("Content-Length", str(len(body)))
        if status == 206:
            start = CUT + int(mode == "wrongOffset")
            self.send_header("Content-Range", f"bytes {start}-{len(OLD)-1}/{len(OLD)}")
        self.end_headers()
        self.wfile.write(body[:CUT] if partial else body)


def transfer(port, path):
    prefix, tag, total = b"", None, None
    received = 0
    for attempt in range(2):
        conn = HTTPConnection("127.0.0.1", port, timeout=3)
        try:
            headers = {"Range": f"bytes={len(prefix)}-", "If-Range": tag} if attempt else {}
            conn.request("GET", path, headers=headers)
            reply = conn.getresponse()
            size = int(reply.getheader("Content-Length"))
            current = reply.getheader("ETag")
            if reply.status == 200:
                prefix, total, tag = b"", size, current
            elif reply.status == 206 and attempt:
                expected = f"bytes {len(prefix)}-{total-1}/{total}"
                if (reply.getheader("Content-Range") != expected or current != tag
                        or size != total - len(prefix)):
                    raise ValueError("incompatible range")
            else:
                raise ValueError("unexpected response")
            try:
                body = reply.read()
                received += len(body)
                result = prefix + body
            except IncompleteRead as error:
                if attempt or not error.partial or not tag or tag.startswith("W/"):
                    raise
                received += len(error.partial)
                prefix = error.partial
                continue
            if len(result) != total:
                raise ValueError("length mismatch")
            return result, received
        finally:
            conn.close()
    raise AssertionError("retry budget exceeded")


def replay(mode):
    with HTTPServer(("127.0.0.1", 0), Origin) as server:
        server.trace = []
        server.mode = mode
        worker = Thread(target=server.serve_forever, args=(0.01,))
        worker.start()
        try:
            # Reserve this one slot for the current clip through its one retry.
            try:
                result, received = transfer(server.server_port, "/current")
            except (IncompleteRead, ValueError) as error:
                expected_errors = {"wrongOffset": ValueError, "wrongTag": ValueError,
                                   "cutTwice": IncompleteRead}
                assert type(error) is expected_errors[mode]
                print(mode, "rejected:", type(error).__name__)
            else:
                assert (result, received) == {"same": (OLD, 65536), "changed": (NEW, 81920)}[mode]
                print(mode, "received body bytes", received)
                assert transfer(server.server_port, "/next")[0] == b"preview"
        finally:
            server.shutdown()
            worker.join()
        expected = [("/current", None, None), ("/current", f"bytes={CUT}-", '"v1"')]
        if mode in ("same", "changed"):
            expected.append(("/next", None, None))
        assert server.trace == expected


if __name__ == "__main__":
    for scenario in ("same", "changed", "wrongOffset", "wrongTag", "cutTwice"):
        replay(scenario)
