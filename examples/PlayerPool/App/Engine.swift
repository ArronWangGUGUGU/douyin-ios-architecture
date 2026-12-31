import AVFoundation
import Observation

@MainActor @Observable final class Pool {
    @MainActor @Observable final class Slot {
        let player = AVPlayer()
        var serial = 0
        var title = "空闲"
        var item: AVPlayerItem? { player.currentItem }
        func bind(_ file: String, _ name: String) {
            serial += 1
            title = name
            player.isMuted = true
            player.replaceCurrentItem(with: AVPlayerItem(url: Bundle.main.url(forResource: file, withExtension: "mp4")!))
            player.actionAtItemEnd = .pause
            player.play()
        }
        func clear() {
            player.pause()
            player.replaceCurrentItem(with: nil)
            title = "空闲"
        }
    }

    let slots = [Slot(), Slot()]
    var step = 0
    var oldSerial = 0
    var message = ""
    var broken = false
    var bindings = 0
    var action: String { ["用 C 替换 B", "让 C 接管前台", "触发 B 的迟到释放", "再做一次"][step] }
    var hint: String {
        ["候选也静音播放，便于观察复用。", "P2 没有重建，只替换了 AVPlayerItem。",
         "同一播放项换了持有者，租约仍要更新。", "切换释放依据，会从 A 和 B 重新开始。"][step]
    }
    init() { reset() }
    func reset() {
        step = 0
        broken = false
        slots[0].bind("9701049", "A 前台")
        slots[1].bind("12104621", "B 候选")
        oldSerial = slots[1].serial
        bindings = 2
        message = "A 在前台，B 已占用 P2"
    }
    func next(_ guarded: Bool) {
        let s = slots[1]
        switch step {
        case 0:
            s.bind("12130312", "C 候选")
            bindings += 1
            message = "B 的租约 #\(oldSerial) 已过期"
        case 1:
            // 前台接管只换归属，不更换播放器或播放项。
            let prepared = s.item
            slots[0].clear()
            s.serial += 1
            s.title = "C 前台"
            message = prepared != nil && prepared === s.item ? "原播放项已接管" : "播放项丢失"
        case 2:
            // 手动投递之前保存的释放请求，复现异步回调乱序。
            if guarded && oldSerial != s.serial {
                message = s.item != nil ? "拒绝旧租约 #\(oldSerial)，C 保留" : "C 已丢失"
            } else {
                s.clear()
                broken = true
                message = "误释放了 C，P2 已清空"
            }
        default: reset(); return
        }
        step += 1
    }
}
