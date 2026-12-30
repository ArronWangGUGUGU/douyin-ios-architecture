"""Measure identical ZIP members. No extraction, asset export or app changes."""
from collections import defaultdict
import hashlib
import json
from pathlib import Path, PurePosixPath
import plistlib
import sys
import zipfile

BASE = "Payload/Aweme.app/"


def partition(member, level):
    parts = PurePosixPath(member.filename[len(BASE):]).parts
    if level == "all":
        return ()
    if level == "container":
        for index, name in enumerate(parts[:-1]):
            if name.endswith((".appex", ".framework")):
                return parts[:index + 1]
        return ()
    if level == "directory":
        return parts[:-1]
    raise ValueError(level)


def summary(groups, level):
    count = copies = raw = zipped = 0
    for group in groups:
        buckets = defaultdict(list)
        for member in group:
            buckets[partition(member, level)].append(member)
        for items in buckets.values():
            if len(items) < 2:
                continue
            count += 1
            copies += len(items) - 1
            raw += items[0].file_size * (len(items) - 1)
            sizes = [i.compress_size for i in items]
            zipped += sum(sizes) - min(sizes)
    return dict(groups=count, extraCopies=copies, bytes=raw, compressedBytes=zipped)


def inspect(ipa):
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read(BASE + "Info.plist"))
        files = [f for f in archive.infolist()
                 if f.filename.startswith(BASE) and f.file_size and not f.is_dir()]
        if len({f.filename for f in files}) != len(files):
            raise ValueError("ambiguous member paths")
        candidates = defaultdict(list)
        for f in files:
            if set(PurePosixPath(f.filename).parts) & {"_CodeSignature", "SC_Info"}:
                continue
            if f.filename.endswith((".dylib", ".mobileprovision", "/Info.plist")):
                continue
            candidates[f.file_size, f.CRC].append(f)
        verified = defaultdict(list)
        for items in candidates.values():
            if len(items) < 2:
                continue
            for f in items:
                h = hashlib.sha256()
                with archive.open(f) as stream:
                    for chunk in iter(lambda: stream.read(1 << 20), b""):
                        h.update(chunk)
                verified[h.digest()].append(f)
        groups = [g for g in verified.values() if len(g) > 1]
        groups.sort(key=lambda g: -g[0].file_size * (len(g) - 1))
        largest = [dict(extension=PurePosixPath(g[0].filename).suffix,
                        copies=len(g), eachBytes=g[0].file_size,
                        directories=len({partition(f, "directory") for f in g}),
                        containers=len({partition(f, "container") for f in g}))
                   for g in groups[:10]]
        return dict(version=info["CFBundleShortVersionString"], build=info["CFBundleVersion"],
                    archiveBytes=Path(ipa).stat().st_size, nonemptyFiles=len(files),
                    appBytes=sum(f.file_size for f in files),
                    appCompressedBytes=sum(f.compress_size for f in files),
                    limits={k: summary(groups, k) for k in ("all", "container", "directory")},
                    largestByExtraBytes=largest)


if __name__ == "__main__":
    print(json.dumps(inspect(sys.argv[1]), indent=2))
