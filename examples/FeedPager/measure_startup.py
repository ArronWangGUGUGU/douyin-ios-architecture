"""在指定的已启动模拟器上交替重启 FeedPager，输出启动阶段耗时（毫秒）。"""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import time

BUNDLE = "study.lingcod.FeedPager"


def simctl(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True).strip()


def measure(udid, path, mode):
    flags = ["-startup-trace"]
    if mode == "late":
        flags.append("-startup-late")
    launch = simctl("launch", "--terminate-running-process", udid, BUNDLE, *flags)
    pid = int(launch.rsplit(":", 1)[1])
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        if path.exists():
            sample = json.loads(path.read_text())
            if sample["pid"] == pid:
                if sample["mode"] != mode:
                    raise ValueError(f"启动模式不符 {sample}")
                ms = sample["ms"]
                if not (0 <= ms["scene"] <= ms["bound"] <= ms["appeared"] <= ms["play"] <= ms["motion"]
                        and ms["bound"] <= ms["prepare"] <= ms["ready"]
                        and ms["prepare"] <= ms["play"]):
                    raise ValueError(f"事件顺序异常 {sample}")
                if ((mode == "late" and ms["prepare"] < ms["appeared"])
                        or (mode == "layout" and ms["prepare"] > ms["appeared"])):
                    raise ValueError(f"准备时机不符 {sample}")
                return ms
        time.sleep(0.1)
    raise TimeoutError(f"{mode} 进程 {pid} 没有完成首条视频计时，请检查安装的构建和模拟器")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("udid", help="已安装 FeedPager 的模拟器 UDID")
    args = parser.parse_args()
    data = Path(simctl("get_app_container", args.udid, BUNDLE, "data"))
    rows = []
    for mode in ("layout", "late", "late", "layout") * 4:
        ms = measure(args.udid, data / "tmp" / "startup.json", mode)
        rows.append({"mode": mode, "ms": ms})
    medians = {}
    for mode in ("layout", "late"):
        samples = [r["ms"] for r in rows if r["mode"] == mode]
        medians[mode] = {k: statistics.median(s[k] for s in samples) for k in samples[0]}
        medians[mode]["motionMinusAppeared"] = statistics.median(
            s["motion"] - s["appeared"] for s in samples)
    print(json.dumps({"unit": "ms", "origin": "App.init", "medians": medians,
                      "samples": rows}, indent=2))
