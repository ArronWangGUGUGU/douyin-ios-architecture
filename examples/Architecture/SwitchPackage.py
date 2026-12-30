"""Single-writer fixture. Test process exit at real filesystem boundaries."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile

OLD = {"entry": b"page-v1", "icon": b"same", "legacy": b"old"}
NEW = {"entry": b"page-v2", "badge": b"same", "price": b"price-v2"}
VERSIONS = {"v1": OLD, "v2": NEW}


def digest(data):
    return hashlib.sha256(data).digest()


def valid(path, manifest):
    return path.is_dir() and {f.name: digest(f.read_bytes()) for f in path.iterdir()} == {
        name: digest(value) for name, value in manifest.items()}


def activate(root, version):
    if not valid(root / version, VERSIONS[version]):
        raise ValueError("incomplete version")
    pending = root / "next"
    pending.write_text(version)
    os.replace(pending, root / "current")


def pin(root):
    name = (root / "current").read_text()
    if name not in VERSIONS or not valid(root / name, VERSIONS[name]):
        raise ValueError("unavailable")
    return root / name


def stage(root, stop):
    assert pin(root).name == "v1"
    if valid(root / "v2", NEW):
        activate(root, "v2")
        return
    previous = {digest(f.read_bytes()): f for f in (root / "v1").iterdir()}
    staging = Path(tempfile.mkdtemp(dir=root))
    fetched = 0
    for name, expected in NEW.items():
        candidate = previous.get(digest(expected))
        if candidate:
            data = candidate.read_bytes()
        else:
            data = expected
            fetched += len(data)
        if stop == "corrupt" and name == "price":
            data = b"wrong"
        (staging / name).write_bytes(data)
        if stop == "partial":
            os._exit(73)
    assert fetched == 15
    if not valid(staging, NEW):
        raise ValueError("integrity")
    staging.rename(root / "v2")
    if stop == "installed":
        os._exit(73)
    activate(root, "v2")
    if stop == "published":
        os._exit(73)


def run():
    for stop in ("partial", "corrupt", "installed", "published", "normal"):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "v1").mkdir()
            for name, payload in OLD.items():
                (root / "v1" / name).write_bytes(payload)
            activate(root, "v1")
            old_page = pin(root)
            child = subprocess.run([sys.executable, __file__, "--worker", folder, stop])
            assert child.returncode == {"normal": 0, "corrupt": 74}.get(stop, 73)
            after = pin(root).name
            assert after == ("v2" if stop in ("published", "normal") else "v1")
            if after == "v1":
                stage(root, "normal")
            assert valid(old_page, OLD) and valid(pin(root), NEW)
            assert (old_page / "legacy").exists() and not (pin(root) / "legacy").exists()
            # Simulate a renderer failure after successful byte verification.
            activate(root, "v1")
            assert pin(root) == old_page
            print(stop, "visible", after, "retry/readers/rollback OK")


if __name__ == "__main__":
    if len(sys.argv) == 1:
        run()
    elif len(sys.argv) == 4 and sys.argv[1] == "--worker":
        try:
            stage(Path(sys.argv[2]), sys.argv[3])
        except ValueError as error:
            if str(error) != "integrity":
                raise
            sys.exit(74)
