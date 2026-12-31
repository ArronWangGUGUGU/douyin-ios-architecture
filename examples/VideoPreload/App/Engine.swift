import UIKit
import AVFoundation
import Observation

final class Screen: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var video: AVPlayerLayer { layer as! AVPlayerLayer }
}

@MainActor @Observable final class Handoff {
    let screen = Screen()
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("candidate.mp4")
    private let player = AVPlayer()
    private var candidate: AVPlayerItem?
    var prepared = false
    var ready = false
    var itemReady = false
    var local = false
    var active = false
    var busy = false
    var identity = "尚无播放项"
    var message = "点准备候选，检查转场前的状态。"

    init() {
        player.isMuted = true
        screen.video.videoGravity = .resizeAspectFill
        screen.clipsToBounds = true
    }

    func clear() {
        player.pause()
        player.cancelPendingPrerolls()
        screen.video.player = nil
        player.replaceCurrentItem(with: nil)
        candidate = nil
        local = false
        prepared = false
        active = false
        ready = false
        itemReady = false
        identity = "尚无播放项"
        message = "候选已重置"
        if FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) }
            catch { message = error.localizedDescription }
        }
    }

    // 模拟下载完成，实际播放的是这份副本，三种策略只改变复制和建项的时刻。
    private func copyFile() async throws {
        let destination = url
        try await Task.detached {
            let origin = Bundle.main.url(forResource: "9701049", withExtension: "mp4")!
            try Data(contentsOf: origin).write(to: destination, options: .atomic)
        }.value
        local = true
    }

    private func attach() {
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        screen.video.player = player
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<800 {
            if condition() { return }
            if let error = player.currentItem?.error { throw error }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.timedOut)
    }

    func prepare(_ mode: Int) async {
        guard !busy && !prepared else { return }
        busy = true
        defer { busy = false }
        clear()
        do {
            if mode > 0 { try await copyFile() }
            if mode == 2 {
                attach()
                try await waitFor { self.player.status == .readyToPlay && self.player.currentItem?.status == .readyToPlay }
                itemReady = true
                let ok = await player.preroll(atRate: 1)
                guard ok else { throw URLError(.cancelled) }
                try await waitFor { self.screen.video.isReadyForDisplay }
                candidate = player.currentItem
                identity = "已保留"
                ready = true
                message = "预热成功，播放仍暂停。"
            } else {
                message = mode == 1 ? "只复制了文件，接管时再建项。" : "接管时才开始复制。"
            }
            prepared = true
        } catch { clear(); message = error.localizedDescription }
    }

    func play() async {
        guard prepared && !busy && !active else { return }
        busy = true
        defer { busy = false }
        let start = ProcessInfo.processInfo.systemUptime
        do {
            if !local { try await copyFile() }
            if player.currentItem == nil { attach() }
            identity = candidate != nil && player.currentItem === candidate ? "沿用原项" : "接管时新建"
            active = true
            player.play()
            try await waitFor { self.player.currentItem?.status == .readyToPlay }
            itemReady = true
            try await waitFor { self.screen.video.isReadyForDisplay }
            ready = true
            let ms = 1000 * (ProcessInfo.processInfo.systemUptime - start)
            try await waitFor { self.player.currentTime().seconds > 0.08 }
            message = String(format: "播放已推进 · 等待图层 %.1f ms", ms)
        } catch { clear(); message = error.localizedDescription }
    }
}
