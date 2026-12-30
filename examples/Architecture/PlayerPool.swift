// macOS, one serial owner. Real players with no audio playback.
import AVFoundation
import Foundation

let weakIndex = NSMapTable<NSString, AVPlayer>.weakToWeakObjects()
let key = NSString(string: "asset-A")
autoreleasepool {
    let temporary = AVPlayer()
    weakIndex.setObject(temporary, forKey: key)
    precondition(weakIndex.object(forKey: key) === temporary)
}
let deadline = Date().addingTimeInterval(3)
while weakIndex.object(forKey: key) != nil && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
precondition(weakIndex.object(forKey: key) == nil)

struct Lease: Equatable {
    let slot: Int
    let serial: Int
}

final class Pool {
    enum Role { case idle, preview, visible }
    final class Slot {
        let player = AVPlayer()
        var role: Role = .idle
        var source: URL?
        var serial = 0
        weak var layer: AVPlayerLayer?
        func clear() {
            player.pause()
            layer?.player = nil
            layer = nil
            player.replaceCurrentItem(with: nil)
            source = nil
            role = .idle
        }
    }
    let slots = [Slot(), Slot()]
    var bindings = 0
    func acquire(_ source: URL, as role: Role, layer: AVPlayerLayer) -> Lease? {
        precondition(Thread.isMainThread && role != .idle)
        if role == .visible && slots.contains(where: { $0.role == .visible }) { return nil }
        let match = slots.firstIndex { $0.role == .preview && $0.source == source }
        guard let i = match ?? slots.firstIndex(where: { $0.role == .idle })
                ?? slots.firstIndex(where: { $0.role == .preview }) else { return nil }
        guard !slots.enumerated().contains(where: { $0.offset != i && $0.element.layer === layer }) else { return nil }
        let slot = slots[i]
        slot.serial += 1
        if match == nil {
            slot.clear()
            slot.source = source
            slot.player.replaceCurrentItem(with: AVPlayerItem(url: source))
            bindings += 1
        }
        slot.layer?.player = nil
        slot.layer = layer
        layer.player = slot.player
        slot.role = role
        return Lease(slot: i, serial: slot.serial)
    }
    @discardableResult func release(_ lease: Lease) -> Bool {
        precondition(Thread.isMainThread)
        let slot = slots[lease.slot]
        guard slot.serial == lease.serial && slot.role != .idle else { return false }
        slot.clear()
        return true
    }
}

let pool = Pool()
let root = URL(fileURLWithPath: "examples/FeedPager/App/Media")
let a = root.appendingPathComponent("9701049.mp4")
let b = root.appendingPathComponent("12104621.mp4")
let c = root.appendingPathComponent("12130312.mp4")
let front = AVPlayerLayer(), spare = AVPlayerLayer()
let active = pool.acquire(a, as: .visible, layer: front)!
let stale = pool.acquire(b, as: .preview, layer: spare)!
let engine = spare.player!
let oldItem = engine.currentItem!
precondition(pool.acquire(c, as: .preview, layer: front) == nil)
let next = pool.acquire(c, as: .preview, layer: spare)!
precondition(next.slot == stale.slot && engine.currentItem !== oldItem)
precondition(!pool.release(stale) && front.player != nil)
precondition(pool.acquire(c, as: .visible, layer: front) == nil)
let prepared = engine.currentItem!
precondition(pool.release(active))
let promoted = pool.acquire(c, as: .visible, layer: front)!
precondition(front.player === engine && engine.currentItem === prepared && spare.player == nil)
precondition(!pool.release(next) && front.player === engine)
precondition(pool.release(promoted) && !pool.release(promoted))
precondition(pool.slots.allSatisfy { $0.player.currentItem == nil && $0.role == .idle })
precondition(pool.bindings == 3)
print("PASS: weak index emptied, 2 players, 3 item bindings, 1 exact handoff, stale releases ignored")
