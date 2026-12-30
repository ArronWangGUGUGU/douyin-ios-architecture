"""Read packaged Gecko archives in memory. Print counts only, not templates or credentials."""
from collections import Counter
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import zipfile

from GeckoInventory import inventory


def summary(items):
    # Keep one copy per key. All copies in a group have the same expanded size.
    groups = Counter(items)
    return dict(entries=len(items), unique=len(groups), groupsWithCopies=sum(
        n > 1 for n in groups.values()), expandedBytes=sum(size for _, size in items),
        duplicateBytes=sum(size * (n - 1) for (_, size), n in groups.items()))


def inspect(ipa):
    digest = lambda b: hashlib.sha256(b).digest()
    outer, payloads, members, scoped, by_path = [], [], [], [], []
    paths, formats = {}, Counter()
    seen, within, packages = set(), [], set()
    with zipfile.ZipFile(ipa) as app:
        index = inventory(app)
        assert (index["version"], index["build"]) == ("41.7.0", "417015")
        names = set(app.namelist())
        for entry in sorted(names):
            if not entry.startswith("Payload/Aweme.app/") or not entry.endswith("/gecko_internal_packages.json"):
                continue
            for name, metadata in json.loads(app.read(entry)).items():
                path = entry.rsplit("/", 1)[0] + "/" + name
                if path not in names:
                    formats["missing"] += 1
                    continue
                packages.add(path)
                data = app.read(path)
                outer.append((digest(data), len(data)))
                if data.startswith(bytes.fromhex("28b52ffd")):
                    data = subprocess.run(["zstd", "-dc"], input=data, capture_output=True,
                                          check=True).stdout
                if not zipfile.is_zipfile(io.BytesIO(data)):
                    formats["otherPayload"] += 1
                    continue
                formats["zipPayload"] += 1
                payloads.append((digest(data), len(data)))
                with zipfile.ZipFile(io.BytesIO(data)) as inner:
                    for info in inner.infolist():
                        if info.is_dir():
                            continue
                        assert (path, info.filename) not in seen
                        seen.add((path, info.filename))
                        b = inner.read(info)
                        key = digest(b)
                        within.append(((path, key), len(b)))
                        members.append((key, len(b)))
                        scoped.append(((metadata["access_key"], key), len(b)))
                        by_path.append(((info.filename, key), len(b)))
                        paths.setdefault(info.filename, set()).add(key)
    assert sum(formats.values()) == index["entries"]
    assert len(packages) == len(outer)
    return dict(version=index["version"], build=index["build"], formats=dict(formats),
                outer=summary(outer), archives=summary(payloads), members=summary(members),
                perPackage=summary(within), perScope=summary(scoped), sameRelativePath=summary(by_path),
                pathsWithDifferentBytes=sum(len(values) > 1 for values in paths.values()))


if __name__ == "__main__":
    result = inspect(sys.argv[1])
    report = Path(__file__).resolve().parents[2] / "evidence/package-reuse-41.7.0.json"
    if "--check" in sys.argv:
        assert result == json.loads(report.read_text())
    print(json.dumps(result, indent=2))
