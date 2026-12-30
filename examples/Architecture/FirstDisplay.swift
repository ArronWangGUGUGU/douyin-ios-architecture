import AVFoundation
import Foundation
import QuartzCore

let url = URL(fileURLWithPath: "examples/FeedPager/App/Media/9701049.mp4")

func waitUntil(_ step: String, _ condition: () -> Bool) {
    let deadline = ProcessInfo.processInfo.systemUptime + 8
    while !condition() {
        precondition(ProcessInfo.processInfo.systemUptime < deadline, "timeout: " + step)
        RunLoop.current.run(until: Date().addingTimeInterval(0.005))
    }
}

func run(_ replace: Bool) {
    let player = AVPlayer()
    player.isMuted = true
    let layer = AVPlayerLayer(player: player)
    layer.frame = CGRect(x: 0, y: 0, width: 360, height: 640)
    let preview = CALayer(), detail = CALayer()
    preview.addSublayer(layer)

    func prepare(_ name: String) -> (AVPlayerItem, CVPixelBuffer) {
        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(output)
        player.replaceCurrentItem(with: item)
        waitUntil("ready") { item.status == .readyToPlay && player.status == .readyToPlay }
        print(name, "item ready, layer", layer.isReadyForDisplay,
              "new pixel", output.hasNewPixelBuffer(forItemTime: .zero))
        var done: Bool?
        player.preroll(atRate: 1) { ok in DispatchQueue.main.async { done = ok } }
        waitUntil("preroll") { done != nil }
        precondition(done == true && player.rate == 0)
        print(name, "preroll, layer", layer.isReadyForDisplay,
              "new pixel", output.hasNewPixelBuffer(forItemTime: .zero))
        waitUntil("pixel") { output.hasNewPixelBuffer(forItemTime: .zero) }
        var display = CMTime.invalid
        guard let image = output.copyPixelBuffer(forItemTime: .zero, itemTimeForDisplay: &display)
        else { fatalError("no pixel") }
        precondition(display == .zero && CVPixelBufferGetWidth(image) == 720
                     && CVPixelBufferGetHeight(image) == 1280)
        print(name, "PTS", display.seconds, "new after copy",
              output.hasNewPixelBuffer(forItemTime: .zero), "layer", layer.isReadyForDisplay)
        return (item, image)
    }

    let warm = prepare("preview")
    layer.removeFromSuperlayer()
    detail.addSublayer(layer)
    if replace { _ = prepare("replacement") }
    precondition(layer.superlayer === detail && layer.player === player)
    let eligible = player.currentItem === warm.0
    precondition(eligible == !replace)
    print("same layer, accept preview pixel", eligible, "layer ready", layer.isReadyForDisplay)
    player.play()
    waitUntil("advance") { player.currentTime().seconds >= 0.08 }
    player.pause()
    print("advanced", player.currentTime().seconds, "layer ready", layer.isReadyForDisplay)
    withExtendedLifetime(warm.1) {}
    player.replaceCurrentItem(with: nil)
}

run(false)
run(true)
