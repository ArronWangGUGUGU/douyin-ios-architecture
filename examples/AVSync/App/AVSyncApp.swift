import SwiftUI
import AVFoundation

@main struct AVSyncApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  48 + 49     ·     AVSync").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("停顿后该追哪一帧？").font(.largeTitle.bold())
                    Text("同一段海岸视频。400 ms 开始断供，拖动时间轴比较两种取帧策略。").foregroundStyle(.secondary)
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
    @State private var pictures: [UIImage] = []
    @State private var status = "读取前 40 帧…"
    @State private var tick = 36
    @State private var gap = 12
    @State private var frozen = false
    @State private var playing = false

    var body: some View {
        let trace = Trace(tick: tick, gap: gap, frozen: frozen)
        Picker("断供", selection: $gap) {
            Text("无中断").tag(0)
            Text("200 ms").tag(12)
            Text("500 ms").tag(30)
        }.pickerStyle(.segmented).onChange(of: gap) { playing = false; tick = 24 + gap }
        HStack(spacing: 12) {
            frame("逐帧补画", trace.fifo, trace.audio)
            frame("追到最新", trace.latest, trace.audio)
        }.task {
            do {
                pictures = try await thumbnails()
                status = "40 帧已解码 · 按 60 Hz 模拟，以 1/6 速度回放"
            } catch { status = "取帧失败 \(error)" }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("设备 \(tick * 1000 / 60) ms    主时钟 \(trace.audio / 48) ms").bold().monospacedDigit()
            Text("48 kHz  ·  媒体采样 \(trace.audio)  ·  跳过 \(trace.skips) 帧")
                .font(.subheadline).foregroundStyle(.mint)
            Slider(value: Binding(get: { Double(tick) }, set: { tick = Int($0); playing = false }),
                   in: 0...89, step: 1).accessibilityLabel("刷新序号")
            Text(status).font(.caption).foregroundStyle(.secondary)
        }.panel()
        Toggle("断供时冻结音频主时钟", isOn: $frozen)
        HStack {
            Button(playing ? "暂停" : "回放") {
                if !playing && tick == 89 { tick = 0 }
                playing.toggle()
            }.buttonStyle(.borderedProminent)
            Button("前一帧") { playing = false; tick = max(0, tick-1) }
            Button("后一帧") { playing = false; tick = min(89, tick+1) }
            Button("恢复点") { playing = false; tick = 24+gap }
        }.buttonStyle(.bordered).task(id: playing) {
            while playing && tick < 89 {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                tick += 1
            }
            if !Task.isCancelled { playing = false }
        }
        Text("前后按钮每次跨一次刷新。主时钟根据采样数推算，实验无声。").font(.footnote).foregroundStyle(.secondary)
    }

    func frame(_ title: String, _ index: Int, _ audio: Int) -> some View {
        VStack(alignment: .leading) {
            Group {
                if pictures.indices.contains(index) {
                    Image(uiImage: pictures[index]).resizable().scaledToFill()
                } else { Color.gray }
            }.frame(maxWidth: .infinity).frame(height: 202).allowsHitTesting(false).clipShape(RoundedRectangle(cornerRadius: 14))
            Text("\(title)  #\(index)").bold()
            Text("PTS \(index * 40) ms").font(.subheadline.monospaced())
            Text("落后 \(audio/48 - index * 40) ms").foregroundStyle(audio - index*1920 >= 1920 ? Color.orange : .mint)
        }.frame(maxWidth: .infinity)
    }
}
