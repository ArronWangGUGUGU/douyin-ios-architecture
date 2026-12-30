// Offline only. Silent buffers with one diagnostic sample at each boundary.
import AVFoundation

let rate = 48_000
let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!

func markedBuffer() -> AVAudioPCMBuffer {
    let count: AVAudioFrameCount = 24_000
    let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
    pcm.frameLength = count
    let samples = pcm.floatChannelData![0]
    samples.update(repeating: 0, count: Int(count))
    samples[0] = 0.5
    return pcm
}

func trace(block: Int, gap: Int) throws {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: AVAudioFrameCount(block))
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block))!
    try engine.start()
    defer { node.stop(); engine.stop(); engine.disableManualRenderingMode() }
    node.scheduleBuffer(markedBuffer(), at: nil)
    let second = 24_000 + gap
    node.scheduleBuffer(markedBuffer(), at: AVAudioTime(sampleTime: AVAudioFramePosition(second),
                                                      atRate: Double(rate)))
    node.play()
    var markers: [Int] = []
    var seenAtEnd: [Int] = []
    var attempts = 0
    let total = 48_000 + gap
    while engine.manualRenderingSampleTime < total {
        let start = Int(engine.manualRenderingSampleTime)
        let count = min(block, total - start)
        attempts += 1
        precondition(attempts < 2 * total / block + 10)
        let status = try engine.renderOffline(AVAudioFrameCount(count), to: output)
        if status == .cannotDoInCurrentContext { continue }
        precondition(status == .success && output.frameLength == count)
        let end = Int(engine.manualRenderingSampleTime)
        precondition(end == start + count)
        for i in 0..<count where abs(output.floatChannelData![0][i]) > 0.25 {
            markers.append(start + i)
            seenAtEnd.append(end)
        }
    }
    print("block", block, "gap", gap, "markers", markers, "block ends", seenAtEnd)
    precondition(markers == [0, second])
    precondition((0..<block).contains(seenAtEnd[1] - 1 - second))
}

for block in [127, 512, 1024] {
    try trace(block: block, gap: 0)
    try trace(block: block, gap: 4800)
}

// What if silence represented missing data instead of an intentional timeline gap?
func mediaSamples(rendered: Int, pauseForGap: Bool) -> Int {
    let missing = min(4800, max(0, rendered - 24000))
    return rendered - (pauseForGap ? missing : 0)
}
precondition(mediaSamples(rendered: 26400, pauseForGap: true) == 24000)
precondition(mediaSamples(rendered: 28800, pauseForGap: false) == 28800)
precondition(mediaSamples(rendered: 52800, pauseForGap: true) == 48000)
