"""Reorder only movable slots. Simulate late media callbacks without networking."""
from dataclasses import dataclass, replace
from itertools import permutations


@dataclass(frozen=True)
class Snapshot:
    epoch: int
    revision: int
    order: tuple
    frozen: int
    reserved: frozenset

    def movable(self):
        return [i for i, key in enumerate(self.order)
                if i >= self.frozen and key not in self.reserved]


def apply(current, captured, indices):
    if current != captured:
        return current
    slots = current.movable()
    if (len(indices) != len(slots) or any(type(i) is not int for i in indices)
            or sorted(indices) != list(range(len(slots)))):
        return current
    output = list(current.order)
    for dest, src in zip(slots, indices):
        output[dest] = captured.order[slots[src]]
    if tuple(output) == current.order:
        return current
    return replace(current, order=tuple(output), revision=current.revision + 1)


class Prefetch:
    def __init__(self):
        self.sequence = 0
        self.active = {}

    def plan(self, keys):
        requested = list(dict.fromkeys(keys))
        keep = set(self.active).intersection(requested)
        for key in set(self.active) - keep:
            del self.active[key]
        for key in requested:
            if key not in keep:
                self.sequence += 1
                self.active[key] = self.sequence
        return keep

    def accept(self, key, ticket):
        if self.active.get(key) != ticket:
            return False
        del self.active[key]
        return True


if __name__ == "__main__":
    base = Snapshot(4, 10, tuple("ABCSDE"), 2, frozenset("S"))
    assert base.movable() == [2, 4, 5]
    ranked = apply(base, base, [2, 0, 1])
    assert "".join(ranked.order) == "ABESCD"
    assert apply(ranked, base, [0, 2, 1]) is ranked
    for other in [replace(base, epoch=5), replace(base, frozen=3),
                  replace(base, order=tuple("ABSDE"))]:
        assert apply(other, base, [2, 0, 1]) is other
    for bad in ([0, 0, 1], [0, 1], [1, 2, 3], [-1, 0, 1], [False, 2, 1]):
        assert apply(base, base, bad) is base
    cases = 0
    for frozen in range(7):
        start = replace(base, frozen=frozen)
        for perm in permutations(range(len(start.movable()))):
            end = apply(start, start, perm)
            assert end.order[:frozen] == start.order[:frozen]
            assert end.order[3] == "S" and sorted(end.order) == sorted(start.order)
            assert [end.order[i] for i in start.movable()] == [
                start.order[start.movable()[j]] for j in perm]
            cases += 1

    def targets(state):
        return [(state.order[i], "low", 1) for i in state.movable()[:2]]

    cache = Prefetch()
    cache.plan(targets(base))
    c, d = targets(base)
    old_c, old_d = cache.active[c], cache.active[d]
    assert cache.plan(targets(ranked)) == {c}
    assert cache.accept(c, old_c) and not cache.accept(c, old_c)
    cache.plan([d])
    assert not cache.accept(d, old_d)
    new_d = cache.active[d]
    cache.plan([("D", "high", 1)])
    assert not cache.accept(d, new_d)
    print(cases, "permutations; C reused, D stale and variant mismatch rejected")
