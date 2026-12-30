"""Resolve a frame from a local sample without crashing or reading device logs."""
from pathlib import Path
import re
import subprocess
import tempfile

SOURCE = """#include <dlfcn.h>
#include <stdio.h>
__attribute__((noinline)) int render_card(int n) {
    return n + VALUE;
}
int main(void) {
    Dl_info info;
    if (!dladdr((void *)&render_card, &info)) return 1;
    printf("%p %p %d\\n", info.dli_fbase, (void *)&render_card, render_card(7));
    return 0;
}
"""


def tool(*args):
    return subprocess.check_output(["xcrun", *args], text=True).strip()


def identity(path):
    output = tool("dwarfdump", "--uuid", path)
    return re.fullmatch(r"UUID: ([\w-]+) \((\w+)\) .*", output).groups()


def build(folder, number):
    folder.mkdir()
    source, binary = folder / "card.c", folder / "Card"
    source.write_text(SOURCE)
    tool("clang", "-g", "-O0", f"-DVALUE={number}", "-c", source, "-o", folder / "card.o")
    tool("clang", folder / "card.o", "-o", binary)
    tool("dsymutil", binary)
    symbols = folder / "Card.dSYM/Contents/Resources/DWARF/Card"
    assert identity(binary) == identity(symbols)
    return binary, symbols


def resolve(binary, symbols, base, address):
    if not symbols.is_file():
        return "missing"
    uuid, arch = identity(binary)
    if identity(symbols) != (uuid, arch):
        return "mismatch"
    return tool("atos", "-arch", arch, "-o", symbols, "-l", base, address)


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    app, symbols = build(root / "A", 1)
    other, wrong = build(root / "B", 2)
    assert identity(app) != identity(other)
    base, address, value = subprocess.check_output([app], text=True).split()
    assert value == "8"
    assert resolve(app, root / "missing", base, address) == "missing"
    assert resolve(app, wrong, base, address) == "mismatch"
    frame = resolve(app, symbols, base, address)
    assert "render_card" in frame and re.search(r"card\.c:\d+", frame), frame
    print("PASS: missing and mismatched files rejected")
    print(frame)
