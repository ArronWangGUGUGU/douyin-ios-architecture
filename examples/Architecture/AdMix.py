"""Replay placement and visibility events. No network or real ad reporting."""
from dataclasses import dataclass


@dataclass(frozen=True)
class Placement:
    request: int
    slot: str
    after: str
    asset: str


def mix(organic, request, candidates):
    if len(set(organic)) != len(organic):
        raise ValueError("duplicate organic entry")
    accepted, slots = {}, set()
    for ad in candidates:
        if ad.request != request or ad.after not in organic:
            continue
        if ad.slot in slots or ad.after in accepted:
            continue
        accepted[ad.after] = ad
        slots.add(ad.slot)
    result = []
    for item in organic:
        result.append((("post", item), item, ""))
        if item in accepted:
            ad = accepted[item]
            result.append((("ad", request, ad.slot), ad.asset, "广告"))
    return result


class Visibility:
    def __init__(self):
        self.token = None
        self.start = None
        self.seen = set()
        self.generation = 0

    def bind(self, key):
        self.generation += 1
        self.token = (key, self.generation)
        self.start = None
        return self.token

    def tick(self, token, ms, visible, active=True):
        key = token[0]
        if token != self.token or key[0] != "ad" or key in self.seen:
            return False
        if not active or visible < 0.5:
            self.start = None
        elif self.start is None:
            self.start = ms
        elif ms - self.start >= 1000:
            self.seen.add(key)
            return True
        return False


if __name__ == "__main__":
    slot = Placement(7, "S", "B", "A")
    pending = [Placement(6, "S", "B", "old"), slot, slot, Placement(7, "T", "B", "Z")]
    rows = mix("ABC", 7, pending)
    assert [r[1] for r in rows] == ["A", "B", "A", "C"]
    assert rows[2] == (("ad", 7, "S"), "A", "广告")
    assert rows[0][2] == "" and rows[0][0] != rows[2][0]
    assert mix("XABC", 7, pending)[3] == rows[2]
    assert len(mix("AC", 7, pending)) == 2
    assert len(mix("ABC", 8, pending)) == 3
    track = Visibility()
    first = track.bind(rows[2][0])
    assert not track.tick(first, 0, 1)
    assert not track.tick(first, 600, 0.4)
    assert not track.tick(first, 650, 0.9)
    assert not track.tick(first, 1250, 0.9)
    assert not track.tick(first, 1300, 1, active=False)
    assert not track.tick(first, 1500, 1)
    second = track.bind(rows[2][0])
    assert not track.tick(first, 2600, 1)
    assert not track.tick(second, 2700, 0.5)
    assert track.tick(second, 3700, 0.5)
    assert not track.tick(second, 4700, 1)
    post = track.bind(rows[0][0])
    assert not track.tick(post, 5000, 1) and not track.tick(post, 6100, 1)
    assert track.seen == {("ad", 7, "S")}
    print("PASS: two rows use A, only one labelled placement, one simulated impression")
