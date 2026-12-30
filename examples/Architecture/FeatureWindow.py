"""Point-in-time search features. Synthetic events, milliseconds, no network."""
from dataclasses import dataclass
from typing import Optional


@dataclass(frozen=True)
class Event:
    key: str
    query: str
    doc: str
    kind: str
    occurred: int
    arrived: int


@dataclass(frozen=True)
class Snapshot:
    slides: int
    watched: Optional[int]


def snapshot(log, query, doc, cut, known_at):
    # No overlap within one document. Time is monotonic in this fixture.
    if known_at < cut:
        raise ValueError("decision time precedes cutoff")
    unique = {}
    for e in log:
        if (e.query, e.doc) != (query, doc) or e.arrived > known_at or e.occurred >= cut:
            continue
        value = (e.occurred, e.kind)
        if unique.setdefault(e.key, value) != value:
            raise ValueError("conflicting replay")
    start = cut - 1000
    opened, watched, slides = None, None, 0
    for when, kind in sorted(unique.values()):
        if kind == "slide":
            slides += int(when >= start)
        elif kind == "start" and opened is None:
            opened = when
        elif kind == "end" and opened is not None:
            if when >= start:
                watched = (watched or 0) + when - max(start, opened)
            opened = None
        else:
            raise ValueError("invalid interval")
    # Only closed intervals supply labels. No completion means unknown.
    return Snapshot(slides, watched)


if __name__ == "__main__":
    log = [Event("a", "Q", "B", "start", 800, 800),
           Event("b", "Q", "B", "end", 1300, 1320),
           Event("c", "Q", "B", "slide", 1000, 1001),
           Event("c", "Q", "B", "slide", 1000, 1500),
           Event("d", "Q", "B", "slide", 2000, 2000),
           Event("e", "Q", "B", "start", 1600, 1610),
           Event("f", "Q", "B", "end", 1900, 2200),
           Event("g", "Q2", "B", "slide", 1800, 1801),
           Event("h", "Q", "C", "slide", 1800, 1810)]
    online = snapshot(log, "Q", "B", 2000, 2000)
    replay = snapshot(log, "Q", "B", 2000, 2200)
    assert online == Snapshot(1, 300) and replay == Snapshot(1, 600)
    assert snapshot(reversed(log), "Q", "B", 2000, 2000) == online
    assert snapshot(log, "Q", "C", 2000, 2000) == Snapshot(1, None)
    assert snapshot(log, "Q", "B", 2001, 2001) == Snapshot(1, 299)
    try:
        snapshot(log + [Event("c", "Q", "B", "slide", 1100, 1100)], "Q", "B", 2000, 2000)
    except ValueError as e:
        assert str(e) == "conflicting replay"
    else:
        raise AssertionError("same event key with different payload")
    print("at decision", online, "after backfill", replay)
