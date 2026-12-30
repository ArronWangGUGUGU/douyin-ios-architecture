"""Replay decisions offline. Optional inputs are dyld_info text files."""
from dataclasses import dataclass
import json
from pathlib import Path
import re
import sys


def check_symbols(search_imports, core_exports):
    raw = Path(search_imports).read_text()
    names = set(re.findall(r"_OBJC_CLASS_\$_(\w*ABTestService\w*)Objc\s+"
                           r"\(from AwemeCore\)", raw))
    exports = {s: a for a, s in re.findall(r"^\s+(0x\w+)\s+(\S+)",
                                           Path(core_exports).read_text(), re.M)}
    result = {}
    for name in names:
        key = "_AWESwiftStartup." + name + "CaCABTestRegister"
        result[name] = {"class": exports["_OBJC_CLASS_$_" + name + "Objc"],
                        "registration": exports[key], "body": exports[key + "$body"]}
    path = Path(__file__).resolve().parents[2] / "evidence/experiments-41.7.0.json"
    assert result == json.loads(path.read_text())["search"]
    print("matched class, registration and body:", len(result))


@dataclass(frozen=True)
class Decision:
    account: int
    revision: int
    enabled: bool
    assigned: bool


class Session:
    def __init__(self, account):
        self.account = account
        self.exposures = set()
        self.current = Decision(account, 0, False, False)

    def receive(self, account, revision, flag):
        if account != self.account or revision <= self.current.revision:
            return
        valid = type(flag) is bool
        self.current = Decision(account, revision, flag if valid else False, valid)

    def render(self, snapshot):
        if snapshot.account != self.account:
            raise ValueError("wrong account")
        if snapshot.assigned:
            self.exposures.add(snapshot)
        return snapshot.enabled


if __name__ == "__main__":
    if len(sys.argv) > 1:
        check_symbols(*sys.argv[1:])
    session = Session(7)
    assert not session.render(session.current)
    session.receive(7, 1, True)
    card = session.current
    session.receive(7, 2, False)
    session.receive(7, 1, True)
    session.receive(8, 3, True)
    assert not session.exposures
    assert session.render(card) and session.render(card)
    assert session.exposures == {card}
    assert not session.render(session.current)
    assert session.current == Decision(7, 2, False, True)
    session.receive(7, 3, "false")
    assert not session.render(session.current)
    assert not session.current.assigned
    assert session.exposures == {card, Decision(7, 2, False, True)}
    try:
        Session(8).render(card)
    except ValueError:
        pass
    else:
        raise AssertionError("account mismatch")
    print("PASS: two exposures, fallback excluded, old card unchanged")
