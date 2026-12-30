// A single-session teaching model. One occurrence per work.
struct Row: Equatable {
    let id: String
    let revision: Int
    init(_ id: String, _ revision: Int = 1) {
        self.id = id
        self.revision = revision
    }
}

struct Timeline {
    var rows: [Row]
    var focus: String?
    var generation = 1
    var hidden = Set<String>()

    mutating func merge(_ batch: [Row], request: Int, prepend: Bool = false,
                        deleting: Set<String> = []) -> [String] {
        guard request == generation else { return [] }
        let old = rows.map(\.id)
        let previous = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        hidden.formUnion(deleting)
        var values = previous
        var fresh: [String] = []
        for row in batch where !hidden.contains(row.id) {
            if let cached = values[row.id] {
                if row.revision <= cached.revision { continue }
            } else {
                fresh.append(row.id)
            }
            values[row.id] = row
        }
        let order = (prepend ? fresh + old : old + fresh).filter { !hidden.contains($0) }
        let changes = order.difference(from: old)
        precondition(old.applying(changes) == order)
        if let current = focus, !order.contains(current), let i = old.firstIndex(of: current) {
            focus = old.dropFirst(i + 1).first(where: order.contains)
                ?? old.prefix(i).last(where: order.contains)
        }
        if focus == nil { focus = order.first }
        rows = order.map { values[$0]! }
        return order.filter { previous[$0] != nil && previous[$0] != values[$0] }
    }
}

var feed = Timeline(rows: [Row("A"), Row("B"), Row("C")], focus: "B")
let updated = feed.merge([Row("X"), Row("B", 2), Row("B")], request: 1, prepend: true)
precondition(updated == ["B"] && feed.rows[2] == Row("B", 2) && feed.focus == "B")
_ = feed.merge([], request: 1, deleting: ["B"])
precondition(feed.focus == "C")
_ = feed.merge([Row("B", 3), Row("D"), Row("D")], request: 1)
precondition(feed.rows.map(\.id) == ["X", "A", "C", "D"] && feed.focus == "C")
feed.generation += 1
let snapshot = feed.rows
_ = feed.merge([Row("E")], request: 1, deleting: ["C"])
precondition(feed.rows == snapshot && feed.focus == "C" && !feed.hidden.contains("C"))
_ = feed.merge([], request: 2, deleting: ["C", "D"])
precondition(feed.focus == "A")
_ = feed.merge([], request: 2, deleting: ["A", "X"])
precondition(feed.rows.isEmpty && feed.focus == nil)
print("PASS: prepend, revision, deletion, stale page, previous fallback, empty feed")
