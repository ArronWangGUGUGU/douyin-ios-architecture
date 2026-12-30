"""Count Compose resources and run a deliberately narrow theme-selection policy."""
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
import plistlib
import sys
from zipfile import ZipFile

BASE = "Payload/Aweme.app/"
ROOT = BASE + "compose-resources/composeResources/"


def inspect(ipa):
    folders, groups = Counter(), Counter()
    by_name, variants = defaultdict(set), defaultdict(dict)
    total = 0
    with ZipFile(ipa) as z:
        info = plistlib.loads(z.read(BASE + "Info.plist"))
        for file in z.infolist():
            if file.is_dir() or not file.filename.startswith(ROOT):
                continue
            path = PurePosixPath(file.filename[len(ROOT):])
            namespace, folder = path.parts[:2]
            folders[folder] += 1
            groups[namespace] += 1
            total += file.file_size
            if not folder.startswith("drawable"):
                continue
            assert len(path.parts) == 3
            key = (namespace, path.stem)
            by_name[path.stem].add(namespace)
            assert folder not in variants[key]
            variants[key][folder] = sha256(z.read(file)).digest()
    combos = Counter(" + ".join(sorted(v)) for v in variants.values())
    both, identical = 0, 0
    for v in variants.values():
        dark, light = v.get("drawable-dark-xxhdpi"), v.get("drawable-light-xxhdpi")
        if dark and light:
            both += 1
            identical += dark == light
    collisions = Counter()
    for stem, namespaces in by_name.items():
        if len(namespaces) < 2:
            continue
        rows = [variants[space, stem] for space in namespaces]
        common = set.intersection(*(set(row) for row in rows))
        if not common:
            collisions["disjoint"] += 1
        elif any(len({row[q] for row in rows}) > 1 for q in common):
            collisions["differentAtCommonQualifier"] += 1
        else:
            collisions["sameAtCommonQualifiers"] += 1
    return dict(version=info["CFBundleShortVersionString"], build=info["CFBundleVersion"],
                files=sum(folders.values()), expandedBytes=total, namespaces=len(groups),
                largestByCount=dict(groups.most_common(6)), folders=dict(sorted(folders.items())),
                drawableGroups=len(variants), qualifierGroups=dict(sorted(combos.items())),
                distinctStems=len(by_name), crossNamespaceStems=sum(len(s)>1 for s in by_name.values()),
                pairedXX=both, identicalXX=identical, collisions=dict(sorted(collisions.items())))


def choose(table, namespace, stem, dark):
    # Fixture supports only xxhdpi and unqualified density, no locale.
    group = table.get((namespace, stem), {})
    theme = "dark" if dark else "light"
    for q in (f"drawable-{theme}-xxhdpi", f"drawable-{theme}", "drawable-xxhdpi", "drawable"):
        if q in group:
            return group[q]
    return None


if __name__ == "__main__":
    table = {("search", "tag"): {"drawable-dark": "night", "drawable-xxhdpi": "base"},
             ("shop", "tag"): {"drawable-light-xxhdpi": "shop-day"}}
    assert choose(table, "search", "tag", True) == "night"
    assert choose(table, "search", "tag", False) == "base"
    assert choose(table, "shop", "tag", True) is None
    assert choose(table, "shop", "tag", False) == "shop-day"
    assert choose(table, "live", "tag", False) is None
    path = Path(__file__).resolve().parents[2] / "evidence/compose-41.7.0.json"
    if len(sys.argv) == 1:
        stats = json.loads(path.read_text())
    else:
        stats = inspect(sys.argv[1])
        if "--check" in sys.argv:
            assert stats == json.loads(path.read_text())
    assert sum(stats["folders"].values()) == stats["files"]
    assert sum(stats["qualifierGroups"].values()) == stats["drawableGroups"]
    assert sum((1 + k.count(" + ")) * n for k, n in stats["qualifierGroups"].items()) == sum(
        n for k, n in stats["folders"].items() if k.startswith("drawable"))
    print(json.dumps(stats, indent=2))
