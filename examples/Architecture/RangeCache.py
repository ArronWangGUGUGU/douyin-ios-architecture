"""Single-process block cache with real disk reads, offline range origin and pinned eviction."""
from collections import OrderedDict
from pathlib import Path
from tempfile import TemporaryDirectory
from hashlib import sha256

BLOCK = 32768
SOURCE = (Path(__file__).resolve().parents[1] / "FeedPager/App/Media/9701049.mp4").read_bytes()


class Cache:
    def __init__(self, root, limit=3):
        self.root, self.limit = root, limit
        self.entries = OrderedDict()
        self.pinned = set()
        self.transferred = 0
        self.evicted = []

    def load(self, version, number):
        key = (version, number)
        path = self.root / (sha256(version.encode()).hexdigest() + "." + str(number))
        if key in self.entries:
            block = path.read_bytes() if path.exists() else b""
            if sha256(block).digest() == self.entries[key]:
                self.entries.move_to_end(key)
                return block
            del self.entries[key]
        if len(self.entries) >= self.limit:
            victim = next((x for x in self.entries if x not in self.pinned), None)
            if victim is None:
                raise BufferError("all blocks in use")
        else:
            victim = None
        left = number * BLOCK
        data = SOURCE[left:left + BLOCK]  # deterministic stand-in for a validated 206
        self.transferred += len(data)
        part = path.with_suffix(path.suffix + ".part")
        part.write_bytes(data)
        if part.read_bytes() != data:
            raise IOError("short write")
        part.replace(path)
        self.entries[key] = sha256(data).digest()
        if victim:
            old, index = victim
            (self.root / (sha256(old.encode()).hexdigest() + "." + str(index))).unlink()
            del self.entries[victim]
            self.evicted.append(victim)
        return data

    def read(self, start, end, version="v1-low"):
        if not 0 <= start < end <= len(SOURCE):
            raise ValueError("invalid range")
        result = bytearray()
        for n in range(start // BLOCK, (end - 1) // BLOCK + 1):
            block = self.load(version, n)
            left = n * BLOCK
            result.extend(block[max(0, start-left):end-left])
        assert result == SOURCE[start:end]
        return bytes(result)


with TemporaryDirectory() as folder:
    pool = Cache(Path(folder))
    pool.read(3638, 49185)
    assert pool.transferred == 2 * BLOCK
    pool.read(32768, 65536)
    assert pool.transferred == 2 * BLOCK
    pool.pinned.add(("v1-low", 0))
    pool.read(2*BLOCK, 4*BLOCK)
    assert pool.evicted == [("v1-low", 1)]
    pool.read(0, 1, "v2-low")
    assert pool.transferred == 5 * BLOCK
    pool.pinned = set(pool.entries)
    try:
        pool.read(0, 100, "v2-high")
    except BufferError:
        assert pool.transferred == 5 * BLOCK
    else:
        raise AssertionError("pinned block evicted")
    print("transferred", pool.transferred, "evicted", pool.evicted)
    pool.pinned.clear()
    path = next(pool.root.glob("*.3"))
    path.write_bytes(b"!" * BLOCK)
    pool.read(3*BLOCK, 3*BLOCK + 100)
    assert pool.transferred == 6 * BLOCK
    pool.read(len(SOURCE)-10, len(SOURCE))
    assert pool.transferred == 6 * BLOCK + len(SOURCE) % BLOCK
    print("repaired same-size corruption, short final block", len(SOURCE) % BLOCK)

for width in (1, 2, 3):
    with TemporaryDirectory() as folder:
        pool = Cache(Path(folder), width)
        for _ in range(3):
            pool.read(3638, 49185)
            pool.read(2*BLOCK, 2*BLOCK + 1)
        print("capacity", width, "bytes", pool.transferred)
        assert pool.transferred == (3 if width == 3 else 9) * BLOCK
