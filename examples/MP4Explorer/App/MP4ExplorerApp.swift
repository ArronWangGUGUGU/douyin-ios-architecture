import SwiftUI
import AVFoundation

@main struct MP4ExplorerApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  44     ·     MP4Explorer").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("第一帧藏在哪里？").font(.largeTitle.bold())
                    Text("读取真实 MP4 的索引，选择一个样本，在文件中定位它的字节范围。").foregroundStyle(.secondary)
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
    let index = Index()
    @State private var sample = 0
    @State private var tail = false
    @State private var tree = false
    var body: some View {
        Picker("布局", selection: $tail) {
            Text("原文件").tag(false)
            Text("模拟尾置索引").tag(true)
        }.pickerStyle(.segmented)
        VStack(alignment: .leading, spacing: 10) {
            Text("文件前 64 KiB").font(.headline)
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(index.layout(tail), id: \.start) { box in
                        (box.name == "moov" ? Color.orange : box.name == "mdat" ? Color.mint : Color.gray)
                            .frame(width: geo.size.width * CGFloat(box.visible) / 65536)
                    }
                }
            }.frame(height: 28).clipShape(RoundedRectangle(cornerRadius: 6))
            ForEach(index.layout(tail), id: \.start) { box in
                HStack {
                    Text(box.name).foregroundStyle(box.name == "moov" ? Color.orange : .mint)
                    Spacer()
                    Text("\(box.start)  +  \(box.size) B")
                }.font(.subheadline.monospaced())
            }
            Text(index.moovFits(tail) ? "前缀含完整索引" : "缺少索引，需要尾部数据").bold()
        }.panel()
        HStack {
            ForEach([0,113,114,206,224], id: \.self) { i in
                Button(String(i+1)) { sample = i }
                    .buttonStyle(.bordered).tint(i == sample ? .mint : .gray)
            }
        }
        let item = index.samples[sample]
        let offset = item.offset - (tail ? index.moov.size : 0)
        VStack(alignment: .leading, spacing: 10) {
            Text("样本 \(sample+1)  /  \(index.samples.count)     ·     块 \(item.chunk)").bold()
            Text("[\(offset), \(offset + item.size))").font(.title3.monospaced()).foregroundStyle(.mint)
            Text("块起点 \(item.base - (tail ? index.moov.size : 0)) + 块内偏移 \(item.offset - item.base)")
            Text("长度 \(item.size) B  ·  \(offset + item.size <= 65536 ? "数据已在前缀" : "需要更多数据")")
        }.panel()
        DisclosureGroup("查看原文件 Box 树", isExpanded: $tree) {
            ForEach(index.boxes, id: \.start) { box in
                HStack {
                    Text(box.name).padding(.leading, CGFloat(box.depth * 12))
                    Spacer()
                    Text("\(box.start) + \(box.size)")
                }.font(.caption.monospaced()).padding(.vertical, 3)
            }
        }.panel()
        Text("样本按解码顺序编号。尾置只重算布局，未改写原视频。").font(.footnote).foregroundStyle(.secondary)
    }
}
