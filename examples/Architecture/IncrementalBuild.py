"""Real Clang/Make rebuilds of a small local library and two clients."""
import os
from pathlib import Path
import subprocess
import tempfile
import time

MAKEFILE = """app: main.o search.o feed.o libplay.a
	@xcrun clang $^ -o $@
	@echo link
libplay.a: play.o
	@xcrun ar rcs $@ $^
	@echo archive
%.o: %.c
	@xcrun clang -MMD -c $< -o $@
	@echo $@
-include main.d search.d feed.d play.d
"""


def build(folder, label, steps, value):
    actions = subprocess.check_output(["xcrun", "make", "-s", "-j2", "app"],
                                      cwd=folder, text=True).split()
    assert sorted(actions) == sorted(steps.split()), actions
    result = subprocess.check_output([folder / "app"], text=True).strip()
    assert int(result) == value, result
    print(label, sorted(actions), "output", result)


def baseline(folder):
    # Preserve the dependency order across make versions with whole-second mtimes.
    start = int(time.time()) - 10
    for file in folder.iterdir():
        rank = {".o": 1, ".a": 2, "": 3}.get(file.suffix, 0)
        os.utime(file, (start + rank, start + rank))


with tempfile.TemporaryDirectory() as work:
    p = Path(work)
    (p / "Makefile").write_text(MAKEFILE)
    (p / "main.c").write_text('#include <stdio.h>\nint search(void), feed(void);\n'
                             'int main(void) { printf("%d\\n", search()+feed()); }\n')
    (p / "play.h").write_text("int play(void);\n#define EXTRA 1\n")
    (p / "private.h").write_text("#define COST 3\n")
    (p / "play.c").write_text('#include "private.h"\n#include "play.h"\n'
                             'int play(void) { return COST; }\n')
    for name in ("search", "feed"):
        (p / f"{name}.c").write_text('#include "play.h"\n'
                                   f'int {name}(void) {{ return play()+EXTRA; }}\n')
    build(p, "clean", "main.o search.o feed.o play.o archive link", 8)
    build(p, "unchanged", "", 8)
    baseline(p)
    (p / "private.h").write_text("#define COST 5\n")
    build(p, "private", "play.o archive link", 12)
    baseline(p)
    (p / "play.h").write_text("int play(void);\n#define EXTRA 2\n")
    build(p, "public", "play.o search.o feed.o archive link", 14)

    # The supplier builds a compatible binary outside the client build.
    supplier = p / "supplier"
    supplier.mkdir()
    (supplier / "play.c").write_text("int play(void) { return 6; }\n")
    subprocess.run(["xcrun", "clang", "-c", "play.c"], cwd=supplier, check=True)
    subprocess.run(["xcrun", "ar", "rcs", "libplay.a", "play.o"], cwd=supplier, check=True)
    baseline(p)
    (p / "libplay.a").write_bytes((supplier / "libplay.a").read_bytes())
    build(p, "compatible archive", "link", 16)
    build(p, "unchanged again", "", 16)
