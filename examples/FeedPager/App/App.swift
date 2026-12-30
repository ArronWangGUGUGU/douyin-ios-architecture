import AVFoundation
import UIKit

@main
final class App: UIResponder, UIApplicationDelegate {
    override init() {
        let start = CACurrentMediaTime()
        super.init()
        if ProcessInfo.processInfo.arguments.contains("-startup-trace") {
            StartupTrace.current = StartupTrace(start: start)
        }
    }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = Scene.self
        return configuration
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        StartupTrace.current?.mark("scene")
        let window = UIWindow(windowScene: scene)
        window.rootViewController = PagerViewController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

// 只在指定启动参数时观察首次挂载的第一个页面。所有计时均相对 App.init。
final class StartupTrace {
    static var current: StartupTrace?
    let delayed = ProcessInfo.processInfo.arguments.contains("-startup-late")
    private let start: Double
    private var times = [String: Int]()
    private var observation: NSKeyValueObservation?
    private var boundary: Any?
    private weak var player: AVPlayer?
    private weak var page: VideoPage?

    init(start: Double) { self.start = start }

    func watch(_ player: AVPlayer, layer: AVPlayerLayer, on page: VideoPage) {
        guard self.player == nil else { return }
        self.player = player
        self.page = page
        mark("bound")
        observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, change in
            guard change.newValue == true else { return }
            DispatchQueue.main.async { self?.mark("ready") }
        }
        boundary = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(value: 1, timescale: 30))], queue: .main
        ) { [weak self] in self?.mark("motion") }
    }

    func mark(_ event: String) {
        guard Self.current === self, times[event] == nil else { return }
        times[event] = Int((CACurrentMediaTime() - start) * 1000)
        guard times["ready"] != nil, times["motion"] != nil else { return }
        cancel()
        let info: [String: Any] = ["pid": ProcessInfo.processInfo.processIdentifier,
                                   "mode": delayed ? "late" : "layout", "ms": times]
        do {
            let data = try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("startup.json")
            try data.write(to: file, options: .atomic)
            print("STARTUP", String(decoding: data, as: UTF8.self))
        } catch { print("STARTUP", error) }
        guard let page else { return }
        let host = page.view!
        let label = UILabel()
        label.accessibilityIdentifier = "startupResult"
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.74)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.numberOfLines = 0
        label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        let entries = [("scene","场景连接"), ("bound","首条绑定"), ("prepare","准备视频"),
                       ("appeared","首页出现"), ("play","请求播放"), ("ready","首帧就绪"),
                       ("motion","越过 1/30 秒")]
        let ordered = entries.sorted { (times[$0.0] ?? 0) < (times[$1.0] ?? 0) }
        let rows = ordered.compactMap { key, name in times[key].map { "    \(name)    \($0) ms" } }
        label.text = (["    " + (delayed ? "出现后准备" : "布局时准备") + " · 从 App.init 起"] + rows).joined(separator: "\n")
        label.frame = CGRect(x: 14, y: host.safeAreaInsets.top + 60, width: 235, height: 178)
        page.startupLabel = label
        host.addSubview(label)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak label] in label?.removeFromSuperview() }
    }

    func cancel() {
        observation = nil
        if let boundary { player?.removeTimeObserver(boundary) }
        boundary = nil
        Self.current = nil
    }
}
