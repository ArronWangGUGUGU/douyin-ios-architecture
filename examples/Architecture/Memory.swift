// From the repo root: swift examples/Architecture/Memory.swift
import AVFoundation
import Foundation

// Replay the mount-before-detach order in FeedPager for interior positions.
func windowPeak(_ centers: [Int]) -> [Int] {
    var mounted = Set<Int>()
    return centers.map { center in
        let wanted = Set([center - 1, center, center + 1])
        mounted.formUnion(wanted)
        let peak = mounted.count
        mounted = wanted
        return peak
    }
}

func waitUntil(_ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(8)
    while !condition() {
        precondition(Date() < deadline, "AVFoundation timeout")
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
}

final class Slot {
    let player = AVQueuePlayer()
    let layer = AVPlayerLayer()
    weak var tracked: AVPlayerItem?
    var pending: (() -> Bool)?

    func attach(_ url: URL, retainItem: Bool) {
        let item = AVPlayerItem(url: url)
        player.insert(item, after: nil)
        layer.player = player
        tracked = item
        if retainItem {
            pending = { item.status == .readyToPlay }
        } else {
            pending = { [weak item] in item?.status == .readyToPlay }
        }
    }

    func detach() {
        player.pause()
        layer.player = nil
        player.removeAllItems()
    }
}

let peaks = windowPeak([1, 2, 4, 1])
precondition(peaks == [3, 4, 5, 6])
print("window model peaks", peaks)
let slot = Slot()
let identity = ObjectIdentifier(slot.player)
let clip = URL(fileURLWithPath: "examples/FeedPager/App/Media/9701049.mp4")
precondition(FileManager.default.fileExists(atPath: clip.path))
for strong in [true, false] {
    autoreleasepool {
        slot.attach(clip, retainItem: strong)
        waitUntil { slot.tracked?.status == .readyToPlay }
        precondition(slot.pending?() == true)
        slot.detach()
    }
    precondition(slot.player.items().isEmpty && slot.layer.player == nil)
    if strong {
        precondition(slot.tracked != nil)
        slot.pending = nil
    }
    waitUntil { slot.tracked == nil }
    if !strong { precondition(slot.pending?() == false) }
    precondition(ObjectIdentifier(slot.player) == identity)
    print(strong ? "strong: released after clearing callback" :
                   "weak: released with callback still stored")
}
