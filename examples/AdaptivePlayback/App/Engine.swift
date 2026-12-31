import AVFoundation
import UIKit

struct Budget {
    let cost, stall: Double

    // 字节乘 8 再除以十进制 kbit/s，结果为毫秒。固定开销依次为首包、检测、重连、解码。
    init(high: Int, retry: Int, kbps: Double, buffer: Double) {
        let before = 50 + Double(high/2) * 8 / 1000 + 80
        cost = before + 50 + Double(retry) * 8 / kbps + 20
        stall = max(0, cost-buffer)
    }
}

struct Piece {
    let first: UIImage
    let width, pts, bytes: Int
    let valid: Bool
}

func candidates() async throws -> [Piece] {
    var result: [Piece] = []
    for width in [540, 180] {
        let url = Bundle.main.url(forResource: "coast\(width)", withExtension: "mp4")!
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        guard reader.startReading() else { throw CocoaError(.fileReadUnknown) }
        var packets: [CMSampleBuffer] = []
        while let sample = output.copyNextSampleBuffer() {
            if sample.numSamples > 0 { packets.append(sample) }
        }
        guard packets.count == 125, reader.status == .completed else { throw CocoaError(.fileReadCorruptFile) }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for start in (width == 540 ? [75] : [75, 100]) {
            let group = packets[start..<start+25]
            let first = packets[start]
            let time = first.outputPresentationTimeStamp
            let tags = CMSampleBufferGetSampleAttachmentsArray(first, createIfNecessary: false) as? [[String: Any]]
            let key = tags?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool != true
            // 两档在导出时都关闭了 B 帧，连续性直接按 25 fps 显示时间逐项检查。
            let valid = key && group.enumerated().allSatisfy { i, sample in
                sample.outputPresentationTimeStamp == CMTime(value: Int64(75+i), timescale: 25)
            }
            let (image, actual) = try await generator.image(at: time)
            guard actual == time, image.width == width else { throw CocoaError(.fileReadCorruptFile) }
            let bytes = group.reduce(0) { $0 + $1.totalSampleSize }
            result.append(Piece(first: UIImage(cgImage: image), width: width,
                                pts: Int((time.seconds*1000).rounded()), bytes: bytes, valid: valid))
        }
    }
    return result
}
