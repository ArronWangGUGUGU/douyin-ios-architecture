"""在 macOS 上只读检查抖音 IPA。只将待分析的单个二进制写入临时文件。"""
import argparse
from collections import Counter
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile


def inspect_image(archive, name, temp):
    with archive.open(name) as source, temp.open("wb") as dest:
        shutil.copyfileobj(source, dest)
    arches = subprocess.check_output(["/usr/bin/lipo", "-archs", temp], text=True).split()
    slices = {}
    for arch in arches:
        output = subprocess.check_output(
            ["/usr/bin/otool", "-arch", arch, "-l", temp], text=True, errors="replace"
        )
        if "Load command 0" not in output:
            raise ValueError(f"无法读取 Mach-O 加载命令 {name} ({arch})")
        deps = []
        for cmd in re.split(r"^Load command \d+$", output, flags=re.M):
            kind = re.search(r"^\s*cmd (LC_\w+)", cmd, re.M)
            library = re.search(r"^\s*name (.+) \(offset \d+\)", cmd, re.M)
            if kind and library and kind[1] in {
                "LC_LOAD_DYLIB", "LC_LOAD_WEAK_DYLIB", "LC_REEXPORT_DYLIB",
                "LC_LAZY_LOAD_DYLIB", "LC_LOAD_UPWARD_DYLIB",
            }:
                deps.append({"kind": kind[1], "name": library[1]})
        crypt = re.search(r"^\s*cryptid (\d+)", output, re.M)
        slices[arch] = {"cryptid": int(crypt[1]) if crypt else None, "dependencies": deps}
    return {"bytes": temp.stat().st_size, "slices": slices}


def inspect(path):
    with zipfile.ZipFile(path) as archive, tempfile.TemporaryDirectory() as folder:
        files = {entry.filename: entry for entry in archive.infolist() if not entry.is_dir()}
        roots = [n.rsplit("/", 1)[0] for n in files if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
        if len(roots) != 1:
            raise ValueError("需要一个 Payload/*.app/Info.plist")
        root = roots[0]
        members = sorted(n for n in files if n.startswith(root + "/"))
        manifests = [root + "/Info.plist"] + [
            n for n in members if n.endswith((".appex/Info.plist", ".framework/Info.plist", ".app/Info.plist"))
        ]
        bundles, images, resources = {}, set(), Counter()
        for manifest in manifests:
            bundle = manifest.rsplit("/", 1)[0]
            info = plistlib.loads(archive.read(manifest))
            if bundle == root and info.get("CFBundleIdentifier") != "com.ss.iphone.ugc.Aweme":
                raise ValueError("主包标识与中国区抖音不符")
            exe = info.get("CFBundleExecutable")
            if not exe or "/" in exe or bundle + "/" + exe not in files:
                raise ValueError(f"缺少可执行文件，可能是占位包或残缺包 {bundle}")
            images.add(bundle + "/" + exe)
            bundles[bundle] = {key: info[key] for key in (
                "CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion",
                "CFBundleExecutable", "MinimumOSVersion") if key in info}
            if "NSExtension" in info:
                bundles[bundle]["extensionPoint"] = info["NSExtension"].get("NSExtensionPointIdentifier")
        for name in members:
            if name.endswith(".dylib"):
                images.add(name)
            match = re.match(r".*?\.bundle/", name)
            if match:
                resources[match[0]] += files[name].file_size
        return {
            "archiveBytes": path.stat().st_size,
            "mainAppUncompressedBytesIncludingChildren": sum(files[n].file_size for n in members),
            "bundles": bundles,
            "outerResourceBundleBytes": dict(resources.most_common()),
            "largestFilesBytes": dict(Counter({n: files[n].file_size for n in members}).most_common(20)),
            "images": {n: inspect_image(archive, n, Path(folder) / "image") for n in sorted(images)},
        }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(inspect(args.ipa), indent=2, ensure_ascii=False))
    except (OSError, ValueError, zipfile.BadZipFile, plistlib.InvalidFileException,
            subprocess.CalledProcessError, RuntimeError) as error:
        parser.exit(1, f"解析失败 {error}\n")
