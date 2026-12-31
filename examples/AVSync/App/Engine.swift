import AVFoundation
import UIKit

// 时间以 48 kHz 采样帧为单位。每个屏幕周期 800，每个视频帧 1920。
struct Trace {
    var latest = 0, fifo = 0, skips = 0, audio = 0

    init(tick: Int, gap: Int, frozen: Bool) {
        for t in 0...tick {
            let held = frozen ? min(gap, max(0, t - 24)) : 0
            audio = (t - held) * 800
            if (24..<(24+gap)).contains(t) { continue }
            let due = audio / 1920
            // 两个消费者共享相同的到达序列，只有每次取出的张数不同。
            fifo = min(fifo + 1, due)
            skips += max(0, due - latest - 1)
            latest = due
        }
    }
}

func thumbnails() async throws -> [UIImage] {
    let asset = AVURLAsset(url: Bundle.main.url(forResource: "9701049", withExtension: "mp4")!)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    guard reader.startReading() else { throw CocoaError(.fileReadUnknown) }
    defer { reader.cancelReading() }
    var pictures: [UIImage] = []
    let context = CIContext()
    while pictures.count < 40, let sample = output.copyNextSampleBuffer() {
        guard let pixel = sample.imageBuffer else { continue }
        let pts = sample.outputPresentationTimeStamp
        guard pts == CMTime(value: Int64(pictures.count), timescale: 25) else { throw CocoaError(.fileReadCorruptFile) }
        let frame = CIImage(cvPixelBuffer: pixel).transformed(by: CGAffineTransform(scaleX: 0.4, y: 0.4))
        guard let cg = context.createCGImage(frame, from: frame.extent) else { throw CocoaError(.fileReadUnknown) }
        pictures.append(UIImage(cgImage: cg))
    }
    guard pictures.count == 40 else { throw CocoaError(.fileReadCorruptFile) }
    return pictures
}
