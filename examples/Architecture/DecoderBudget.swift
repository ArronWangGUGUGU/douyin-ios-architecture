import Foundation
import CoreMedia

// Compile with VTDecode.swift and -D GROUP_RUN. All sessions are created up front.
@main enum Group {
    static func main() async {
        do { try await run() } catch { print("unavailable or failed:", error); exit(1) }
    }

    static func run() async throws {
        let samples = try await readCompressed()
        let cases = [(1, 0), (2, 1), (3, 1), (3, 4), (3, 0)]
        var stats = Array(repeating: [(Double, Double)](), count: cases.count)
        for round in 0..<3 {
            for offset in cases.indices {
                let i = (offset + 2 * round) % cases.count
                let (n, stride) = cases[i]
                let sessions = try (0..<n).map { _ in try Decoder(first: samples[0], limit: 8) }
                var next = 0
                let start = DispatchTime.now().uptimeNanoseconds
                func elapsed() -> Double {
                    Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                }
                for (index, sample) in samples.enumerated() {
                    try sessions[0].send(sample)
                    if stride > 0 && (index + 1) % stride == 0 {
                        for session in sessions.dropFirst() { try session.send(samples[next]) }
                        next += 1
                    }
                }
                let visible = try sessions[0].finish()
                let front = elapsed()
                var results = [visible]
                for sample in samples.dropFirst(next) {
                    for session in sessions.dropFirst() { try session.send(sample) }
                }
                for session in sessions.dropFirst() { results.append(try session.finish()) }
                let total = elapsed()
                precondition(results.allSatisfy { $0.count == 225 && $0.peak <= 8 })
                stats[i].append((front, total))
                print("round", round, "sessions", n, "stride", stride, "each spare sent", next,
                      "peaks", results.map { $0.peak }, "ms", front, total)
            }
        }
        for (i, config) in cases.enumerated() {
            print(config, "median ms foreground/all",
                  stats[i].map { $0.0 }.sorted()[1], stats[i].map { $0.1 }.sorted()[1])
        }
    }
}
