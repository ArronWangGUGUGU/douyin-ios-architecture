import SwiftUI
import AVFoundation

@main struct VideoPreloadApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  51     ·     VideoPreload").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("什么时候可以撤封面？").font(.largeTitle.bold())
                    Text("先准备候选，再接管画面。比较转场前已完成的工作和点击后还要等多久。").foregroundStyle(.secondary)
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


struct PlayerSurface: UIViewRepresentable {
    let view: Screen
    func makeUIView(context: Context) -> Screen { view }
    func updateUIView(_ view: Screen, context: Context) {}
}

struct Experiment: View {
    @State private var lab = Handoff()
    @State private var mode = 2
    var body: some View {
        Picker("准备方式", selection: $mode) {
            Text("按需").tag(0)
            Text("仅预载文件").tag(1)
            Text("预渲染").tag(2)
        }.pickerStyle(.segmented).onChange(of: mode) { lab.clear() }.disabled(lab.busy)
        ZStack {
            Color.black
            PlayerSurface(view: lab.screen)
                .frame(width: lab.active ? 290 : 135, height: 240)
                .animation(.easeInOut(duration: 0.25), value: lab.active)
            if !lab.ready { Label("封面占位", systemImage: "photo").foregroundStyle(.secondary) }
        }.frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 16)).allowsHitTesting(false)
        VStack(spacing: 12) {
            row("沙盒副本", lab.local ? "文件就绪" : "尚未复制")
            row("播放项", lab.itemReady ? "可播放" : "未就绪")
            row("图层", lab.ready ? "可显示" : "等待首帧")
            row("接管前的播放项", lab.identity)
            Divider()
            Text(lab.message).frame(maxWidth: .infinity, alignment: .leading).font(.subheadline)
        }.panel()
        HStack {
            Button("准备候选") { Task { await lab.prepare(mode) } }.disabled(lab.prepared)
            Button("接管播放") { Task { await lab.play() } }.disabled(!lab.prepared || lab.active)
            Button("重置") { lab.clear() }.buttonStyle(.bordered)
        }.buttonStyle(.borderedProminent).disabled(lab.busy)
        Text("使用本地静音片源。等待值截止到观察到图层就绪，不能代表屏幕合成时间。")
            .font(.footnote).foregroundStyle(.secondary)
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).foregroundStyle(.mint)
        }
    }
}
