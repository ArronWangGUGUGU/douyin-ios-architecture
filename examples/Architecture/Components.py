"""Compare LC_LOAD* declarations in the checked-in sample with dyld imports."""
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile


def scan(ipa):
    base = "Payload/Aweme.app/"
    manifest = Path(__file__).resolve().parents[2] / "evidence/aweme-41.7.0.json"
    images = json.loads(manifest.read_text())["imagesExcludingSwiftDylibs"]
    providers = {Path(path).name for path in images}
    if len(providers) != len(images):
        raise ValueError("ambiguous image names")
    imports, exports, hashes, loads = {}, {}, {}, {}
    with zipfile.ZipFile(ipa) as archive, tempfile.TemporaryDirectory() as folder:
        info = plistlib.loads(archive.read(base + "Info.plist"))
        if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != ("41.7.0", "417015"):
            raise ValueError("manifest only covers build 417015")
        for path, image in images.items():
            name = Path(path).name
            file = Path(folder) / name
            with archive.open(base + path) as source, file.open("wb") as target:
                shutil.copyfileobj(source, target, 1 << 20)
            if file.stat().st_size != image["bytes"]:
                raise ValueError(path)
            with file.open("rb") as source:
                digest = hashlib.sha256()
                for block in iter(lambda: source.read(1 << 20), b""):
                    digest.update(block)
                hashes[name] = digest.hexdigest()
            deps = image["slices"]["arm64"]["directNonSystemExcludingSwift"]
            loads[name] = {Path(dep["name"]).name for dep in deps} & providers
            imports[name] = {}
            for mode in ("-imports", "-exports"):
                raw = subprocess.check_output(["xcrun", "dyld_info", mode, file], text=True)
                if mode + ":" not in raw:
                    raise ValueError("unexpected dyld_info format")
                if mode == "-imports":
                    for symbol, provider in re.findall(
                            r"^\s*(?:0x\w+\s+)?(\S+).*?\(from ([^)]+)\)", raw, re.M):
                        if provider in providers:
                            imports[name].setdefault(provider, set()).add(symbol)
                else:
                    exports[name] = set(re.findall(r"^\s+0x\w+\s+(\S+)", raw, re.M))
            file.unlink()
    rows = []
    for consumer in sorted(imports):
        for provider in sorted(loads[consumer] | imports[consumer].keys()):
            names = imports[consumer].get(provider, set())
            rows.append(dict(consumer=consumer, provider=provider,
                             declared=provider in loads[consumer], imports=len(names),
                             matched=len(names & exports[provider])))
    shared = {}
    for provider in sorted(providers):
        uses = [table[provider] for table in imports.values() if provider in table]
        if len(uses) > 1:
            seen, reused = set(), set()
            for names in uses:
                reused.update(seen & names)
                seen.update(names)
            shared[provider] = dict(consumers=len(uses), distinct=len(seen), reused=len(reused))
    return dict(version="41.7.0", build="417015", sha256=hashes, edges=rows, shared=shared)


if __name__ == "__main__":
    print(json.dumps(scan(sys.argv[1]), indent=2))
