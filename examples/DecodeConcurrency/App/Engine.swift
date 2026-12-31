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

enum Policy: String, CaseIterable {
    case equal = "等量交错", slow = "四比一", later = "前台优先"
    var stride: Int {
        switch self {
        case .equal: return 1
        case .slow: return 4
        case .later: return Int.max
        }
    }
}
struct Reading {
    let policy: Policy
    let front, total: Double
    let backend: String
}

private final class Lane: @unchecked Sendable {
    let session: VTDecompressionSession
    private let slots = DispatchSemaphore(value: 8)
    private let lock = NSLock()
    private var times: [Int] = []
    init(_ first: CMSampleBuffer) throws { session = try sessionFor(first) }
    deinit { VTDecompressionSessionInvalidate(session) }

    func send(_ sample: CMSampleBuffer) throws {
        guard slots.wait(timeout: .now()+5) == .success else { throw LabError.invalidData }
        try check(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample,
            flags: [._EnableAsynchronousDecompression], infoFlagsOut: nil) {
            [self] code, flags, image, pts, _ in
            defer { slots.signal() }
            guard code == noErr, !flags.contains(.frameDropped), image != nil, pts.isNumeric else { return }
            lock.lock()
            times.append(Int((pts.seconds*1000).rounded()))
            lock.unlock()
        })
    }

    func finish() throws {
        try check(VTDecompressionSessionFinishDelayedFrames(session))
        try check(VTDecompressionSessionWaitForAsynchronousFrames(session))
        lock.lock()
        defer { lock.unlock() }
        let sorted = times.sorted()
        guard sorted.count == 225, sorted.enumerated().allSatisfy({ $0.element == sorted[0] + 40 * $0.offset })
        else { throw LabError.invalidData }
    }
}

// 在非 UI 执行器中提交。每组独立建会话，候选连续读取，不跳过预测依赖。
func measure(_ data: [CMSampleBuffer], count: Int, policy: Policy) async throws -> Reading {
    let lanes = try (0..<count).map { _ in try Lane(data[0]) }
    let start = ProcessInfo.processInfo.systemUptime
    func elapsed() -> Double { (ProcessInfo.processInfo.systemUptime - start) * 1000 }
    var next = 0
    for (i, sample) in data.enumerated() {
        try lanes[0].send(sample)
        if (i+1) % policy.stride == 0 {
            for lane in lanes.dropFirst() { try lane.send(data[next]) }
            next += 1
        }
    }
    try lanes[0].finish()
    let front = elapsed()
    for sample in data.dropFirst(next) {
        for lane in lanes.dropFirst() { try lane.send(sample) }
    }
    for lane in lanes.dropFirst() { try lane.finish() }
    let total = elapsed()
    return Reading(policy: policy, front: front, total: total, backend: mode(lanes[0].session))
}
