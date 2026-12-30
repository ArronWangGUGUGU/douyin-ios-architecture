import AVFoundation
import Foundation
import VideoToolbox

enum LabError: Error {
    case missingTrack, badSample, readerFailed, status(String, OSStatus), noHardware
}

func requireOK(_ status: OSStatus, _ step: String) throws {
    if status != noErr { throw LabError.status(step, status) }
}

func readCompressed() async throws -> [CMSampleBuffer] {
    let url = URL(fileURLWithPath: "examples/FeedPager/App/Media/9701049.mp4")
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw LabError.missingTrack
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw LabError.readerFailed }
    reader.add(output)
    guard reader.startReading() else { throw LabError.readerFailed }
    var samples: [CMSampleBuffer] = []
    while let sample = output.copyNextSampleBuffer() {
        if sample.numSamples == 0 {
            let tags = CMCopyDictionaryOfAttachments(allocator: nil, target: sample,
                attachmentMode: kCMAttachmentMode_ShouldPropagate) as? [String: Any]
            print("control after", samples.count, tags?.keys.sorted() ?? [])
            continue  // Single continuous fixture. Drain explicitly in finish().
        }
        guard sample.imageBuffer == nil, sample.dataBuffer != nil,
              sample.numSamples == 1 else { throw LabError.badSample }
        samples.append(sample)
    }
    guard reader.status == .completed, samples.count == 225 else { throw LabError.readerFailed }
    return samples
}

final class Decoder: @unchecked Sendable {
    private let session: VTDecompressionSession
    private let lock = NSLock()
    private let capacity: DispatchSemaphore
    private var frames: [Int] = []
    private var failures = 0
    private var inFlight = 0
    private var peak = 0
    private var sizes = Set<String>()
    private var closed = false

    init(first: CMSampleBuffer, limit: Int) throws {
        guard let format = first.formatDescription, limit > 0 else { throw LabError.badSample }
        guard VTIsHardwareDecodeSupported(CMFormatDescriptionGetMediaSubType(format))
        else { throw LabError.noHardware }
        let spec = [kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder: true]
        let attrs = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        var result: VTDecompressionSession?
        try requireOK(VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
            decoderSpecification: spec as CFDictionary, imageBufferAttributes: attrs as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &result), "create")
        session = result!
        capacity = DispatchSemaphore(value: limit)
        var value: CFTypeRef?
        let propertyStatus = withUnsafeMutablePointer(to: &value) { ptr in
            VTSessionCopyProperty(session,
            key: kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder,
            allocator: nil, valueOut: ptr)
        }
        try requireOK(propertyStatus, "check hardware")
        guard (value as? Bool) == true else { throw LabError.noHardware }
    }

    // One submitting owner. The output handler may run concurrently.
    func send(_ sample: CMSampleBuffer) throws {
        guard !closed else { throw LabError.badSample }
        guard capacity.wait(timeout: .now() + 5) == .success else { throw LabError.readerFailed }
        lock.lock()
        inFlight += 1
        peak = max(peak, inFlight)
        lock.unlock()
        let result = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample,
            flags: [._EnableAsynchronousDecompression], infoFlagsOut: nil) {
            [self] status, flags, image, pts, _ in
            lock.lock()
            if status == noErr, !flags.contains(.frameDropped), let image, pts.isNumeric {
                frames.append(Int(CMTimeConvertScale(pts, timescale: 12800, method: .default).value))
                sizes.insert("\(CVPixelBufferGetWidth(image))x\(CVPixelBufferGetHeight(image))/\(CVPixelBufferGetPlaneCount(image))")
            } else { failures += 1 }
            inFlight -= 1
            lock.unlock()
            capacity.signal()
        }
        try requireOK(result, "decode")
    }

    func finish() throws -> (count: Int, peak: Int, shape: String) {
        precondition(!closed)
        closed = true
        defer { VTDecompressionSessionInvalidate(session) }
        try requireOK(VTDecompressionSessionFinishDelayedFrames(session), "finish")
        try requireOK(VTDecompressionSessionWaitForAsynchronousFrames(session), "wait")
        lock.lock()
        defer { lock.unlock() }

        guard failures == 0, inFlight == 0, sizes == ["720x1280/2"],
              frames.sorted() == (0..<225).map({ $0 * 512 }) else { throw LabError.badSample }
        return (frames.count, peak, sizes.first!)
    }

    deinit {
        if !closed { VTDecompressionSessionInvalidate(session) }
    }
}

#if !GROUP_RUN
@main enum Single {
    static func main() async {
        do { try await run() } catch { print("unavailable or failed:", error); exit(1) }
    }
    static func run() async throws {
        let samples = try await readCompressed()
        print("first four raw PTS", samples.prefix(4).map { $0.presentationTimeStamp.seconds })
        print("first four output PTS", samples.prefix(4).map { $0.outputPresentationTimeStamp.seconds })
        let decoder = try Decoder(first: samples[0], limit: 8)
        for sample in samples { try decoder.send(sample) }
        let result = try decoder.finish()
        do {
            try decoder.send(samples[0])
            preconditionFailure("accepted after close")
        } catch LabError.badSample {}
        print("hardware=true", result, "closed submission rejected")
    }
}
#endif
