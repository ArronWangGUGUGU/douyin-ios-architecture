import SwiftUI
import AVFoundation

@main struct AdaptivePlaybackApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  52     ·     AdaptivePlayback").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("断流后，从哪里接上？").font(.largeTitle.bold())
                    Text("前三秒已经交付。第四秒的高画质只收到一半，换一份完整数据试试。").foregroundStyle(.secondary)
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
    @State private var samples: [Piece] = []
    @State private var index = 1
    @State private var buffer = 1200.0
    @State private var speed = 450.0
    @State private var status = "正在读取两个码率的样片"
    var body: some View {
        Picker("恢复来源", selection: $index) {
            Text("原档重取").tag(0)
            Text("降档重取").tag(1)
            Text("错取下段").tag(2)
        }.pickerStyle(.segmented).task { await load() }
        if samples.count == 3 {
            let piece = samples[index]
            let budget = Budget(high: samples[0].bytes, retry: piece.bytes, kbps: speed, buffer: buffer)
            HStack(spacing: 16) {
                Image(uiImage: piece.first).resizable().scaledToFit().frame(width: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 10)).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 8) {
                    Text("候选首帧  ·  \(piece.width) px").bold()
                    Text("期望 3,000 ms")
                    Text("实际 \(piece.pts) ms")
                    Text("重取 \(piece.bytes) B")
                    Text(piece.valid ? "25 帧连续" : "拒绝接入，缺少 1 秒")
                        .bold().foregroundStyle(piece.valid ? Color.mint : .orange)
                }.monospacedDigit()
            }.panel()
            VStack(alignment: .leading, spacing: 8) {
                Text("恢复速率   \(Int(speed)) kbit/s").bold()
                Slider(value: $speed, in: 150...1500, step: 50).accessibilityLabel("恢复速率")
                Text("初始可播余量   \(Int(buffer)) ms").bold()
                Slider(value: $buffer, in: 0...3500, step: 100).accessibilityLabel("可播余量")
                HStack {
                    Button("余量 500") { buffer = 500 }
                    Button("余量 1200") { buffer = 1200 }
                    Button("还原") { speed = 450; buffer = 1200; index = 1 }
                }.buttonStyle(.bordered)
            }.panel()
            if piece.valid {
                VStack(alignment: .leading, spacing: 10) {
                    Text(budget.stall > 0 ? "预计卡顿 \(Int(budget.stall.rounded(.up))) ms" : "余量充足，预计无等待")
                        .font(.headline).foregroundStyle(budget.stall > 0 ? Color.orange : .mint)
                    GeometryReader { g in
                        HStack(spacing: 0) {
                            Color.mint.frame(width: g.size.width * min(1, buffer/budget.cost))
                            Color.orange
                        }
                    }.frame(height: 12).clipShape(Capsule())
                    Text("模拟恢复 \(Int(budget.cost.rounded())) ms  ·  橙色为超出余量的部分")
                        .font(.caption)
                }.panel()
            } else {
                Text("时间线断裂，停止切换。增加缓冲也补不回丢失的内容。").panel()
            }
            Text("两种编码均来自本地视频。读取真实样本，网络时间按给定速率估算。")
                .font(.footnote).foregroundStyle(.secondary)
        } else { Text(status) }
    }
    private func load() async {
        do { samples = try await candidates() }
        catch { status = "读取失败 \(error)" }
    }
}
