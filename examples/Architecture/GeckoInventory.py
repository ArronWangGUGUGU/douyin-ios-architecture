"""只读比较 IPA 内的 Gecko 清单与文件头。不展开或执行模板，不输出渠道凭据。"""
from collections import Counter, defaultdict
import json
import plistlib
import sys
import zipfile


def inventory(ipa):
    root = "Payload/Aweme.app/"
    info = plistlib.loads(ipa.read(root + "Info.plist"))
    if info.get("CFBundleIdentifier") != "com.ss.iphone.ugc.Aweme":
        raise ValueError("样本不是抖音")
    names = set(ipa.namelist())
    groups = defaultdict(list)
    unmatched = []
    formats = Counter()
    bundles = {}
    for path in sorted(names):
        if not (path.startswith(root) and path.endswith("/gecko_internal_packages.json")):
            continue
        folder = path.rsplit("/", 1)[0]
        bundle = folder[len(root):]
        rows = json.loads(ipa.read(path))
        present = 0
        for filename, row in rows.items():
            key = folder + "/" + filename
            kind = "missing"
            if key in names:
                present += 1
                with ipa.open(key) as f:
                    kind = {b"PK\x03\x04": "zip", bytes.fromhex("28b52ffd"): "zstd"}.get(f.read(4), "other")
            else:
                unmatched.append(dict(bundle=bundle, channel=row["channel"],
                                      elsewhere=any(n.rsplit("/", 1)[-1] == filename for n in names)))
            formats[kind] += 1
            groups[row["channel"]].append((bundle, kind, row["access_key"], row["package_id"]))
        bundles[bundle] = dict(declared=len(rows), present=present)
    repeated = {}
    for channel, rows in groups.items():
        if len(rows) > 1:
            repeated[channel] = dict(entries=len(rows), bundles=sorted({r[0] for r in rows}),
                                     formats=sorted({r[1] for r in rows}),
                                     distinctScopes=len({r[2] for r in rows}),
                                     distinctPackageIDs=len({r[3] for r in rows}))
    return dict(version=info["CFBundleShortVersionString"], build=info["CFBundleVersion"],
                manifests=len(bundles), entries=sum(formats.values()), uniqueChannels=len(groups),
                headers=dict(formats), bundles=bundles, repeated=repeated, unmatched=unmatched)


if __name__ == "__main__":
    with zipfile.ZipFile(sys.argv[1]) as archive:
        print(json.dumps(inventory(archive), indent=2, ensure_ascii=False))
