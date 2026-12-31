import Foundation

struct Box {
    let name: String
    let start, size, depth: Int
    var visible: Int { max(0, min(size, 65536 - start)) }
}

// 仅解析随包的单轨、32 位大小、stco 索引文件。
struct Index {
    struct Sample {
        let chunk, base, offset, size: Int
    }
    var boxes: [Box] = []
    var samples: [Sample] = []
    var moov: Box { boxes.first { $0.name == "moov" }! }

    init() {
        let url = Bundle.main.url(forResource: "9701049", withExtension: "mp4")!
        let data = try! Data(contentsOf: url, options: .mappedIfSafe)
        func word(_ i: Int) -> Int {
            data[i..<i+4].reduce(0) { $0 * 256 + Int($1) }
        }
        func walk(_ range: Range<Int>, _ depth: Int) -> [Box] {
            var nodes: [Box] = []
            var i = range.lowerBound
            while i + 8 <= range.upperBound {
                let length = word(i)
                precondition(length >= 8 && i + length <= range.upperBound)
                let tag = String(decoding: data[i+4..<i+8], as: UTF8.self)
                nodes.append(Box(name: tag, start: i, size: length, depth: depth))
                if ["moov","trak","mdia","minf","stbl","edts"].contains(tag) {
                    nodes += walk(i+8..<i+length, depth+1)
                }
                i += length
            }
            return nodes
        }
        let nodes = walk(data.indices, 0)
        boxes = nodes
        func table(_ tag: String) -> Int { nodes.first { $0.name == tag }!.start + 12 }
        let stco = table("stco"), stsc = table("stsc"), stsz = table("stsz")
        precondition(word(stsz) == 0)
        var run = 0
        // stsc 存的是规则的起始块号，样本长度在 stsz 中连续排列。
        for chunk in 1...word(stco) {
            if run + 1 < word(stsc), word(stsc+4+(run+1)*12) == chunk { run += 1 }
            let base = word(stco+chunk*4)
            var offset = base
            for _ in 0..<word(stsc+8+run*12) {
                let size = word(stsz+8+samples.count*4)
                precondition(offset + size <= data.count)
                samples.append(Sample(chunk: chunk, base: base, offset: offset, size: size))
                offset += size
            }
        }
        precondition(samples.count == word(stsz+4))
    }

    func layout(_ tail: Bool) -> [Box] {
        let top = boxes.filter { $0.depth == 0 }
        guard tail else { return top }
        var start = 0
        return (top.filter { $0.name != "moov" } + [moov]).map { box in
            defer { start += box.size }
            return Box(name: box.name, start: start, size: box.size, depth: 0)
        }
    }
    func moovFits(_ tail: Bool) -> Bool {
        layout(tail).contains { $0.name == "moov" && $0.visible == $0.size }
    }
}
