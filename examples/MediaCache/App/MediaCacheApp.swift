import SwiftUI
import AVFoundation

@main struct MediaCacheApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  45     ·     MediaCache").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("缓存为什么总是未命中？").font(.largeTitle.bold())
                    Text("按 0 → 1 → 2 的顺序读三轮。试试不同容量，看看哪些块能留到下一轮。").foregroundStyle(.secondary)
                    Experiment()
                }.padding(20).frame(maxWidth: 640)
            }
            .tint(.mint).preferredColorScheme(.dark)
            .background(Color(red: 0.055, green: 0.071, blue: 0.09))
        }
    }
}

extension View {
    func panel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
    }
}


struct Experiment: View {
    @State private var cache = BlockCache()
    var body: some View {
        Picker("容量", selection: $cache.limit) {
            Text("容纳两块").tag(2)
            Text("容纳三块").tag(3)
        }.pickerStyle(.segmented).onChange(of: cache.limit) { cache.reset() }
        VStack(alignment: .leading, spacing: 14) {
            Text("访问序列  ·  每块 32 KiB").bold()
            HStack(spacing: 5) {
                ForEach(0..<9, id: \.self) { i in
                    let hit: Bool? = i < cache.history.count ? cache.history[i] : nil
                    Text("\(i%3)").font(.headline.monospaced()).frame(maxWidth: .infinity, minHeight: 44)
                        .background((hit == nil ? Color.gray : hit! ? .mint : .orange).opacity(0.26),
                                    in: RoundedRectangle(cornerRadius: 7))
                }
            }
            HStack {
                Label("回源", systemImage: "square.fill").foregroundStyle(.orange)
                Label("命中", systemImage: "square.fill").foregroundStyle(.mint)
                Spacer()
                Text("\(cache.history.count) / 9")
            }.font(.caption)
            Divider()
            Text("磁盘顺序    最久未用 → 最近使用").font(.subheadline).foregroundStyle(.secondary)
            HStack {
                ForEach(0..<cache.limit, id: \.self) { i in
                    Text(i < cache.order.count ? "块 \(cache.order[i])" : "空")
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }.panel()
        Toggle("保护块 0，禁止淘汰", isOn: $cache.pin).onChange(of: cache.pin) { cache.reset() }
        VStack(alignment: .leading, spacing: 10) {
            Text("回源 \(cache.bytes/1024) KiB  ·  命中 \(cache.history.filter { $0 }.count) 次")
                .font(.title3.bold()).foregroundStyle(.mint)
            Text(cache.message).font(.subheadline)
        }.panel()
        HStack {
            Button("读下一块") { cache.step() }
            Button("读完本轮") { while cache.canRead { cache.step() } }
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!cache.canRead)
        Button("清空磁盘缓存") { cache.reset() }.buttonStyle(.bordered)
        Text("回源读取本地样片，磁盘读写和校验均实际执行。改变容量或保护策略会清空记录。")
            .font(.footnote).foregroundStyle(.secondary)
    }
}
