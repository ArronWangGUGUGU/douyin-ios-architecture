import SwiftUI
import AVFoundation

@main struct VideoDecoderApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  46 + 47     ·     VideoDecoder").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("从压缩包到画面").font(.largeTitle.bold())
                    Text("每次补满四个输入槽。单步解码看时间戳，读到文件末尾再排空显示队列。").foregroundStyle(.secondary)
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
    @State private var lab = Pipeline()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                Group {
                    if let picture = lab.picture {
                        Image(uiImage: picture).resizable().scaledToFill()
                    } else { Color.black.overlay { Text("等待输出").font(.caption) } }
                }.frame(width: 112, height: 198).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 12) {
                    Text("VideoToolbox").bold()
                    Text("系统报告  ·  \(lab.backend)")
                    Text("提交 \(lab.sent) / \(lab.data.count)")
                    Text("回调 \(lab.sent)")
                    Text("已取出 \(lab.shown) 帧").foregroundStyle(.mint)
                    Text("显示队列 \(lab.held.count)").foregroundStyle(.orange)
                }.monospacedDigit()
            }.panel()
            VStack(alignment: .leading, spacing: 10) {
                Text("输入队列   ·   PTS / ms").font(.headline)
                HStack {
                    ForEach(0..<4, id: \.self) { i in
                        Text(i < lab.queue.count ? String(lab.queue[i].ms) : "—")
                            .font(.body.monospaced()).frame(maxWidth: .infinity, minHeight: 44)
                            .background(.mint.opacity(i < lab.queue.count ? 0.18 : 0.03), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Text("最近取出  \(lab.last)").font(.subheadline.monospaced())
                Text(lab.status).font(.subheadline).foregroundStyle(.secondary)
            }.panel()
            HStack {
                Button("解一包") { Task { await lab.advance(all: false) } }
                Button("读到末尾") { Task { await lab.advance(all: true) } }
            }.disabled(lab.queue.isEmpty).buttonStyle(.borderedProminent).controlSize(.large)
            HStack {
                Button("排空尾帧") { lab.drain() }.disabled(lab.sent != 225 || lab.held.isEmpty)
                Button("重新读片") { lab = Pipeline() }
            }.buttonStyle(.bordered)
            Text("时间取自样本输出 PTS。两帧重排缓冲由本实验维护。").font(.footnote).foregroundStyle(.secondary)
        }
        .disabled(lab.busy)
        .task(id: ObjectIdentifier(lab)) { await lab.start() }
    }
}
