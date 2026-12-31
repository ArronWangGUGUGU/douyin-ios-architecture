import AVFoundation
import VideoToolbox

enum LabError: Error {
    case missingVideo, invalidData, status(OSStatus)
}

func check(_ code: OSStatus) throws {
    if code != noErr { throw LabError.status(code) }
}

// 对固定的九秒样片，一次取回全部压缩样本，略过零样本控制标记。
func packets() async throws -> [CMSampleBuffer] {
    let asset = AVURLAsset(url: Bundle.main.url(forResource: "9701049", withExtension: "mp4")!)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw LabError.missingVideo }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    guard reader.startReading() else { throw LabError.invalidData }
    var data: [CMSampleBuffer] = []
    while let sample = output.copyNextSampleBuffer() {
        if sample.numSamples > 0 { data.append(sample) }
    }
    guard reader.status == .completed, data.count == 225 else { throw LabError.invalidData }
    return data
}

func sessionFor(_ sample: CMSampleBuffer) throws -> VTDecompressionSession {
    guard let format = sample.formatDescription else { throw LabError.invalidData }
    var session: VTDecompressionSession?
    let attrs = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
    try check(VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
        decoderSpecification: nil, imageBufferAttributes: attrs as CFDictionary,
        outputCallback: nil, decompressionSessionOut: &session))
    guard let session else { throw LabError.invalidData }
    return session
}

func mode(_ session: VTDecompressionSession) -> String {
    var value: CFTypeRef?
    let code = withUnsafeMutablePointer(to: &value) { ptr in
        VTSessionCopyProperty(session, key: kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder,
                              allocator: nil, valueOut: ptr)
    }
    guard code == noErr, let hardware = value as? Bool else { return "未报告" }
    return hardware ? "硬件" : "软件"
}

import UIKit
import Observation

extension CMSampleBuffer {
    var ms: Int { Int((outputPresentationTimeStamp.seconds * 1000).rounded()) }
}

// 关闭异步解码标志，每次提交返回后检查本次回调，便于单步观察。
private final class Output: @unchecked Sendable {
    var pixel: CVPixelBuffer?
}

private final class Owner {
    let decoder: VTDecompressionSession
    init(_ decoder: VTDecompressionSession) { self.decoder = decoder }
    deinit { VTDecompressionSessionInvalidate(decoder) }
}

@MainActor @Observable final class Pipeline {
    var data: [CMSampleBuffer] = []
    var sent = 0
    var frames: [Int] = []
    var held: [(Int, CVPixelBuffer)] = []
    var picture: UIImage?
    var backend = "—"
    var status = "正在读取样片"
    var last = "—"
    var shown: Int { frames.count }
    var queue: [CMSampleBuffer] = []
    private var owner: Owner?
    private let context = CIContext()

    func start() async {
        do {
            data = try await packets()
            let decoder = try sessionFor(data[0])
            owner = Owner(decoder)
            backend = mode(decoder)
            queue = Array(data.prefix(4))
            status = "输入就绪，先观察 160 和 80 的先后。"
        } catch { status = String(describing: error) }
    }


    var busy = false
    func advance(all: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        guard let session = owner?.decoder else { return }
        var latest: CVPixelBuffer?
        do {
            repeat {
                let sample = queue.removeFirst()
                let output = Output()
                try check(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
                    result, flags, pixel, _, _ in
                    if result == noErr && !flags.contains(.frameDropped) { output.pixel = pixel }
                })
                guard let pixel = output.pixel else { throw LabError.invalidData }
                held.append((sample.ms, pixel))
                sent += 1
                if sent + 3 < data.count { queue.append(data[sent+3]) }
                // 只对本片验证过两帧前瞻，不能推广到其它 GOP。
                if held.count > 2 { latest = take() }
                if sent % 8 == 0 { await Task.yield() }
            } while all && !queue.isEmpty
            backend = mode(session)
            if let latest { display(latest) }
            status = queue.isEmpty ? "输入已耗尽，最后两帧还在队列里。" : "按最小 PTS 取出，保留两帧前瞻。"
        } catch {
            queue = []
            status = "解码失败 \(error)"
        }
    }

    func take() -> CVPixelBuffer {
        held.sort { $0.0 < $1.0 }
        let (time, pixel) = held.removeFirst()
        frames.append(time)
        last = frames.suffix(4).map(String.init).joined(separator: " ")
        return pixel
    }
    func display(_ pixel: CVPixelBuffer) {
        let image = CIImage(cvPixelBuffer: pixel)
        if let cg = context.createCGImage(image, from: image.extent) { picture = UIImage(cgImage: cg) }
    }
    func drain() {
        while !held.isEmpty { display(take()) }
        status = frames == (0..<225).map { $0 * 40 } ? "时间戳连续，末帧 8960 ms。" : "时间戳不连续"
    }
}
