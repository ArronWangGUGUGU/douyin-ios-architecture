"""Combine anonymised mock sizes with synthetic scroll geometry, in points."""
import json
from pathlib import Path

sizes = json.loads((Path(__file__).resolve().parents[2] /
                    "evidence/profile-41.7.0.json").read_text())["mock"]["dimensions"]


def heights(items):
    # 360 pt wide, three columns, no spacing. Two possible layouts.
    grid = (len(items) + 2) // 3 * 160
    columns = [0.0] * 3
    for w, h in items:
        index = columns.index(min(columns))
        columns[index] += 120 * h / w
    return grid, max(columns)


class Profile:
    def __init__(self):
        self.limit = 180
        self.collapse = 0
        self.offsets = [0, 0]
        self.tab = 0
        self.maxima = [max(0, h - 320) for h in heights(sizes)]

    def select(self, tab):
        self.tab = tab
        if self.collapse < self.limit:
            self.offsets[tab] = 0

    def move(self, delta):
        # Positive means moving the content up. Return unconsumed overscroll.
        i = self.tab
        old = self.collapse + self.offsets[i]
        total = min(max(0, old + delta), self.limit + self.maxima[i])
        self.collapse = min(total, self.limit)
        self.offsets[i] = total - self.collapse
        remainder = delta - (total - old)
        assert abs(delta - (self.collapse + self.offsets[i] - old) - remainder) < 1e-8
        assert self.collapse == self.limit or self.offsets[i] == 0
        return remainder


if __name__ == "__main__":
    print("content heights", heights(sizes))
    page = Profile()
    assert page.move(230) == 0 and (page.collapse, page.offsets[0]) == (180, 50)
    page.select(1)
    assert page.offsets[1] == 0
    overflow = page.move(300)
    assert page.offsets[1] > 0
    assert abs(overflow - (300 - page.maxima[1])) < 1e-8
    print("second tab max", page.maxima[1], "unconsumed", overflow)
    page.select(0)
    assert page.offsets[0] == 50
    assert page.move(-90) == 0 and (page.collapse, page.offsets[0]) == (140, 0)
    page.select(1)
    assert page.offsets[1] == 0
    assert page.move(-200) == -60
    assert page.move(180) == 0 and page.offsets[1] == 0
    page.maxima[1] = 0
    assert page.move(50) == 50
    # Splitting one monotone drag into touch events must conserve the same distance.
    for tab in (0, 1):
        for start in (0, 120, 180, 210, 550):
            for delta in range(-600, 601, 15):
                whole, split = Profile(), Profile()
                for trial in (whole, split):
                    trial.select(tab)
                    trial.move(start)
                leftover = whole.move(delta)
                parts = sum(split.move(delta / 3) for _ in range(3))
                assert abs(leftover - parts) < 1e-8
                assert abs(whole.collapse - split.collapse) < 1e-8
                assert abs(whole.offsets[tab] - split.offsets[tab]) < 1e-8
    print("PASS: handoff, tab restoration, expansion, overscroll and short list")
