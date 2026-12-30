"""Replay mock search, live and POI cards. Optional argument: local IPA."""
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import sys
import zipfile


def fields(ipa=None):
    path = Path(__file__).resolve().parents[2] / "evidence/commerce-41.7.0.json"
    rows = json.loads(path.read_text())["models"]
    if ipa:
        with zipfile.ZipFile(ipa) as archive:
            for row in rows:
                data = archive.read("Payload/Aweme.app/" + row["path"])
                assert hashlib.sha256(data).hexdigest() == row["sha256"]
                assert json.loads(data)[row["property"]]["keyPath"] == row["keyPath"]
        print("matched IPA model fields:", len(rows))
    return {Path(row["path"]).stem: row["keyPath"] for row in rows}


@dataclass(frozen=True)
class Offer:
    scene: str
    product: str
    context: str


def decode(keys, model, payload):
    value = payload.get(keys[model])
    if not isinstance(value, str) or not value.strip():
        raise ValueError(model)
    return value


class Card:
    def __init__(self):
        self.generation = 0
        self.current = None
        self.cache = {}

    def bind(self, offer):
        self.generation += 1
        self.current = offer
        return self.generation, offer

    def commit(self, token, revision, label):
        if token != (self.generation, self.current):
            return False
        previous = self.cache.get(self.current)
        if previous and revision <= previous[0]:
            return False
        self.cache[self.current] = (revision, label)
        return True


if __name__ == "__main__":
    keys = fields(*sys.argv[1:])
    payload = {"product_id": "007"}
    live = Offer("live", decode(keys, "AWELiveAnnouncementProductInfo", payload), "room1")
    search = Offer("search", decode(keys, "AWESearchLiveGoodModel", payload), "query1")
    item = decode(keys, "AWEPOIServiceButtonModel", payload)
    store = "AWEPOIDouDiscountItemCard"
    a = Offer("store", item, decode(keys, store, {"poi_id": "north"}))
    b = Offer("store", item, decode(keys, store, {"poi_id": "south"}))
    assert len({offer.product for offer in (live, search, a, b)}) == 1
    assert len({live, search, a, b}) == 4
    card = Card()
    assert card.commit(card.bind(search), 1, "search")
    assert card.commit(card.bind(live), 1, "live")
    old = card.bind(a)
    assert card.commit(card.bind(b), 1, "closed")
    new = card.bind(a)
    assert not card.commit(old, 9, "stale")
    assert card.commit(new, 2, "open")
    assert not card.commit(new, 1, "older")
    assert card.cache[a] == (2, "open") and card.cache[b] == (1, "closed")
    for invalid in ({}, {"poi_id": ""}, {"poi_id": 0}):
        try:
            decode(keys, store, invalid)
        except ValueError:
            continue
        raise AssertionError("invalid store key accepted")
    print("PASS: one product string, four contexts, stale binding and old revision rejected")
