import SwiftUI
import AVFoundation

@main struct PlayerPoolApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  43     ·     PlayerPool").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("两个播放器，三条视频").font(.largeTitle.bold())
                    Text("把候选 B 换成 C，再让 B 的旧页面请求释放。观察 C 能否继续播放。").foregroundStyle(.secondary)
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

final class Surface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}

struct Film: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        let layer = view.layer as! AVPlayerLayer
        layer.videoGravity = .resizeAspectFill
        layer.player = player
    }
}

struct Experiment: View {
    @State private var pool = Pool()
    @State private var guarded = true

    var body: some View {
        Picker("释放依据", selection: $guarded) {
            Text("只看槽位").tag(false)
            Text("核对租约").tag(true)
        }.pickerStyle(.segmented).onChange(of: guarded) { pool.reset() }
        HStack(spacing: 12) {
            ForEach(pool.slots.indices, id: \.self) { i in
                let slot = pool.slots[i]
                VStack(alignment: .leading) {
                    Film(player: slot.player).frame(height: 210)
                        .background(.black).clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay { if slot.item == nil { Text("空闲").foregroundStyle(.secondary) } }
                    Text("P\(i+1)  ·  \(slot.title)").bold()
                    Text("租约 #\(slot.serial)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text(pool.message).bold().foregroundStyle(pool.broken ? Color.orange : Color.mint)
            Text("AVPlayer × 2     播放项绑定 × \(pool.bindings)").font(.subheadline.monospaced())
            Text(pool.hint).font(.subheadline).foregroundStyle(.secondary)
        }.panel()
        Button(pool.action) { pool.next(guarded) }
            .buttonStyle(.borderedProminent).controlSize(.large).frame(maxWidth: .infinity)
        Button("重新绑定 A 和 B") { pool.reset() }.frame(maxWidth: .infinity)
    }
}
