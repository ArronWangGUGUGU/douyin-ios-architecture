import Foundation
import CryptoKit
import Observation

@Observable final class BlockCache {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MediaCacheLab")
    let size = 32768
    var order: [Int] = []
    var hashes: [Int: SHA256.Digest] = [:]
    var history: [Bool] = []
    var pin = false
    var limit = 2
    var bytes = 0
    var message = ""
    var failed = false
    var canRead: Bool { !failed && history.count < 9 }
    init() { reset() }

    func reset() {
        do {
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            order = []
            hashes = [:]
            history = []
            bytes = 0
            failed = false
            message = "磁盘已清空，从块 0 开始。"
        } catch { fail(error) }
    }
    func fail(_ error: Error) {
        failed = true
        message = error.localizedDescription
    }

    func step() {
        guard canRead else { return }
        let key = history.count % 3
        let path = folder.appendingPathComponent(String(key))
        do {
            // 只有读到完整内容且摘要相符，才把块移到最近使用的一端。
            if let digest = hashes[key], let data = try? Data(contentsOf: path),
               SHA256.hash(data: data) == digest {
                order.removeAll { $0 == key }
                order.append(key)
                history.append(true)
                message = "块 \(key) 校验通过，移至队尾。"
                return
            }
            let file = try FileHandle(forReadingFrom: Bundle.main.url(forResource: "9701049", withExtension: "mp4")!)
            defer { try? file.close() }
            try file.seek(toOffset: UInt64(key * size))
            guard let data = try file.read(upToCount: size), data.count == size else {
                throw CocoaError(.fileReadCorruptFile)
            }
            bytes += data.count
            try data.write(to: path, options: .atomic)
            order.removeAll { $0 == key }
            message = "回源写入块 \(key)"
            // 保护标记只约束淘汰，不能让损坏的文件通过摘要校验。
            if order.count == limit, let victim = order.first(where: { !pin || $0 != 0 }) {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(String(victim)))
                order.removeAll { $0 == victim }
                hashes[victim] = nil
                message += "，淘汰块 \(victim)"
            }
            hashes[key] = SHA256.hash(data: data)
            order.append(key)
            history.append(false)
        } catch { fail(error) }
    }
}
