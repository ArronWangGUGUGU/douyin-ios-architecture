// 从仓库根目录运行 swift examples/Architecture/SearchHandoff.swift
import AVFoundation
import Foundation

func waitUntil(_ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(8)
    while !condition() {
        precondition(Date() < deadline, "播放器超时")
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
}

func player(_ url: URL) -> AVPlayer {
    let p = AVPlayer(url: url)
    p.isMuted = true
    waitUntil { p.currentItem?.status == .readyToPlay }
    return p
}

let url = URL(fileURLWithPath: "examples/FeedPager/App/Media/9701049.mp4")
let results = ["海浪", "幼猫", "雨夜"]
let selectedID = results[0]
let preview = player(url)
preview.play()
waitUntil { preview.currentTime().seconds >= 0.8 }
preview.pause()
let checkpoint = preview.currentTime()
let originalItem = preview.currentItem!

// 在同一检查点，分别把原对象传给详情、用相同资源重新定位。
for transfer in [true, false] {
    let detail = transfer ? preview : player(url)
    if !transfer {
        var finished = false
        detail.seek(to: checkpoint, toleranceBefore: .zero, toleranceAfter: .zero) { ok in
            DispatchQueue.main.async { finished = ok }
        }
        waitUntil { finished }
    }
    let delta = abs(detail.currentTime().seconds - checkpoint.seconds)
    precondition((preview === detail) == transfer)
    precondition((originalItem === detail.currentItem) == transfer)
    precondition(delta < 0.04)
    print("同一播放器", preview === detail, "同一播放项", originalItem === detail.currentItem,
          "进度相差毫秒", Int(delta * 1000))
    detail.play()
    waitUntil { detail.currentTime().seconds > checkpoint.seconds + 0.15 }
    detail.pause()
}

let refreshed = ["咖啡"] + results
precondition(refreshed[0] != selectedID && refreshed.firstIndex(of: selectedID) == 1)
precondition(refreshed.filter { $0 != selectedID }.firstIndex(of: selectedID) == nil)
print("回退时按 ID 找回第 2 行，删除后不再命中")
