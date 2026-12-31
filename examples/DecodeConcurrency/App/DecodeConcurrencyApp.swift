import SwiftUI
import AVFoundation

@main struct DecodeConcurrencyApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("LAB  /  50     ·     DecodeConcurrency").font(.caption.monospaced().bold()).foregroundStyle(.mint)
                    Text("谁先解完 225 帧？").font(.largeTitle.bold())
                    Text("每路解码同一段视频。改变候选的提交比例，对比前台与全组完成时间。").foregroundStyle(.secondary)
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
    @State private var count = 3
    @State private var rows: [Reading] = []
    @State private var busy = false
    @State private var note = "每路最多 8 个在途请求。计时不含读片与创建会话。"
    var body: some View {
        Picker("并发数", selection: $count) {
            Text("两路").tag(2)
            Text("三路").tag(3)
        }.pickerStyle(.segmented).disabled(busy).onChange(of: count) {
            rows = []
            note = "点击运行，对比同一组会话数的三种提交顺序。"
        }
        let scale = max(1, rows.map(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("前台排空", systemImage: "circle.fill").foregroundStyle(.mint)
                Label("全组排空", systemImage: "circle.fill").foregroundStyle(.orange)
            }.font(.caption)
            ForEach(Policy.allCases, id: \.self) { policy in
                let row = rows.first { $0.policy == policy }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(policy.rawValue).bold()
                        Spacer()
                        Text("候选各送 \(225 / policy.stride) 帧").font(.caption).foregroundStyle(.secondary)
                    }
                    bar(row?.front, scale, .mint)
                    bar(row?.total, scale, .orange)
                }
            }
        }.panel()
        Text(note).font(.subheadline)
        Button(busy ? "测量中…" : "运行三组对照") {
            busy = true
            rows = []
            Task {
                defer { busy = false }
                do {
                    let data = try await packets()
                    for policy in Policy.allCases {
                        note = "正在测量 \(policy.rawValue)"
                        let result = try await measure(data, count: count, policy: policy)
                        rows.append(result)
                    }
                    note = "三组完成，每组校验 \(count*225) 帧。系统报告 \(rows.last!.backend)"
                } catch { note = "本次测量失败 \(error)" }
            }
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(busy)
        Text("候选数量统计到前台排空为止，剩余样本随后补齐。每次运行提供一轮实测，热状态会影响结果。")
            .font(.footnote).foregroundStyle(.secondary)
    }
    func bar(_ value: Double?, _ scale: Double, _ color: Color) -> some View {
        HStack {
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.08)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: g.size.width * (value ?? 0) / scale)
                }
            }.frame(height: 9)
            Text(value.map { String(format: "%.1f ms", $0) } ?? "—")
                .font(.caption.monospaced()).frame(minWidth: 86, alignment: .trailing)
        }
    }
}
