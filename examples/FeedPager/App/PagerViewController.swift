import AVFoundation
import UniformTypeIdentifiers
import UIKit

final class PagerViewController: UIViewController, UIScrollViewDelegate {
    private var library = FeedVideo.samples()
    private lazy var feed = library
    private lazy var ids = debugReadout ? Array("ABCDEFGH").map(String.init) : library.map(\.id)
    private let debugReadout = ProcessInfo.processInfo.arguments.contains("-pager-debug")
    private let chrome = HomeChrome()
    private var openedLab = false
    private let scroll = UIScrollView()
    private var mounted: [Int: VideoPage] = [:]
    private var pool: [VideoPage] = []
    private var created = 0

    private var anchor = 0        // 挂载窗口中心，跨整页后可以在手势中更新
    private var selected = 0      // 最后一次停稳的页
    private var neighbor: Int?    // 当前露出的相邻页
    private var predicted: Int?   // 松手时系统给出的目标
    private var adjusting = false
    private var onScreen = false

    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.isPagingEnabled = true
        scroll.isDirectionalLockEnabled = true
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.delegate = self
        view.addSubview(scroll)
        view.backgroundColor = .black
        chrome.install(in: view) { [weak self] title in self?.navigate(title) }
        if debugReadout { installReadout() }
        NotificationCenter.default.addObserver(self, selector: #selector(suspend), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = chrome.layout(in: view)
        if debugReadout { layoutReadout() }
        guard size.height > 0, size.width > 0, scroll.bounds.size != size else { return }
        // 改 frame / contentOffset 都可能同步触发 didScroll。
        adjusting = true
        scroll.frame = CGRect(origin: .zero, size: size)
        scroll.contentSize = CGSize(width: size.width, height: size.height * CGFloat(ids.count))
        moveWindow(to: selected)
        for (index, page) in mounted { page.view.frame = frame(for: index) }
        scroll.contentOffset = frame(for: selected).origin
        adjusting = false
        finish()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        StartupTrace.current?.mark("appeared")
        onScreen = true
        resume()
        updateVisibility()
        let render = ProcessInfo.processInfo.arguments.contains("-lab-render")
        if !openedLab && (render || ProcessInfo.processInfo.arguments.contains("-lab-preload")) {
            openedLab = true
            navigate(render ? "03  视频预渲染" : "02  视频预加载")
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        onScreen = false
        suspend()
        updateVisibility()
    }

    @objc private func suspend() { mounted[selected]?.setPlaying(false) }

    @objc private func resume() {
        mounted[selected]?.setPlaying(onScreen && UIApplication.shared.applicationState == .active)
    }

    private func frame(for index: Int) -> CGRect {
        let size = scroll.bounds.size
        return CGRect(x: 0, y: CGFloat(index) * size.height, width: size.width, height: size.height)
    }

    // 先补后收。打印的峰值取自真实的 children 数组。
    private func moveWindow(to center: Int) {
        guard mounted.isEmpty || anchor != center else { return }
        anchor = center
        let wanted = [center, center - 1, center + 1].filter { ids.indices.contains($0) }
        for index in wanted where mounted[index] == nil {
            let page: VideoPage
            if pool.isEmpty {
                created += 1
                page = VideoPage(number: created)
            } else {
                page = pool.removeFirst()
            }
            addChild(page)
            page.bind(feed[index], id: ids[index])
            page.view.frame = frame(for: index)
            scroll.addSubview(page.view)
            page.didMove(toParent: self)
            mounted[index] = page
            if debugReadout { print("mount \(ids[index]) #\(page.number)") }
        }
        let peak = children.count
        for index in mounted.keys.sorted() where !wanted.contains(index) {
            detach(index)
        }
        if debugReadout {
            let pages = mounted.keys.sorted().compactMap { i in
                mounted[i].map { "\(ids[i])#\($0.number)" }
            }
            windowLabel.text = pages.joined(separator: "  ") + "   峰值 \(peak)"
            print("window \(pages) peak=\(peak) pool=\(pool.map(\.number))")
        }
        assert(children.count == wanted.count && mounted.count + pool.count == created)
    }

    private func detach(_ index: Int) {
        guard let page = mounted.removeValue(forKey: index) else { return }
        page.recycle()
        page.setVisible(false)
        page.willMove(toParent: nil)
        page.view.removeFromSuperview()
        page.removeFromParent()
        pool.append(page)
        if debugReadout { print("recycle \(ids[index]) #\(page.number)") }
    }

    private func updateVisibility() {
        // 子视图和 scroll.bounds 都在内容坐标系中。
        for page in mounted.values {
            page.setVisible(onScreen && scroll.bounds.intersects(page.view.frame))
        }
    }

    private func page(at y: CGFloat) -> Int {
        let index = Int((y / scroll.bounds.height).rounded())
        return min(max(index, 0), ids.count - 1)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        predicted = nil  // 新手势接管之前的减速
        record("开始拖动")
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let height = scroll.bounds.height
        guard !adjusting, height > 0, !mounted.isEmpty else { return }
        let y = scroll.contentOffset.y
        if abs(y - CGFloat(anchor) * height) > height {
            moveWindow(to: page(at: y))
        }
        updateVisibility()
        let delta = y - CGFloat(anchor) * height
        let other = anchor + (delta > 0 ? 1 : -1)
        let next = delta != 0 && ids.indices.contains(other) ? other : nil
        guard next != neighbor else { return }
        neighbor = next
        record(next == nil ? "整页对齐" : "露出 " + name(next))
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        // 与参考实现一样，预测按整页截断，停稳则取最近页。负向回弹需限界。
        let index = Int(target.pointee.y / scroll.bounds.height)
        let destination = min(max(index, 0), ids.count - 1)
        predicted = destination
        let canPrepare = destination == neighbor && mounted[destination] != nil
        record("松手预计 " + ids[destination] + (canPrepare ? " · 可预备" : ""))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finish() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { finish() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { finish() }

    private func finish() {
        guard !adjusting, scroll.bounds.height > 0 else { return }
        let actual = page(at: scroll.contentOffset.y)
        moveWindow(to: actual)
        updateVisibility()
        let old = selected
        if old != actual { mounted[old]?.leavePage() }
        selected = actual
        resume()
        predicted = nil
        neighbor = nil
        record(old == actual ? "保持 " + ids[actual] : ids[old] + " → " + ids[actual])
    }

    // 教学仪表。只在状态变化时刷新，避免每帧打印。
    private let stateLabel = UILabel()
    private let windowLabel = UILabel()
    private let history = UILabel()
    private var events: [String] = []

    private func name(_ index: Int?) -> String { index.map { ids[$0] } ?? "–" }

    private func record(_ event: String) {
        guard debugReadout else { return }
        stateLabel.text = "确认 \(ids[selected])    露出 \(name(neighbor))    预计 \(name(predicted))"
        let line = "\(Int(scroll.contentOffset.y.rounded())) pt   \(event)"
        events = Array((events + [line]).suffix(4))
        history.text = events.joined(separator: "\n")
        print(line, stateLabel.text ?? "")
    }

    private func installReadout() {
        chrome.header.isHidden = true
        for (id, label) in [("state", stateLabel), ("window", windowLabel), ("history", history)] {
            label.accessibilityIdentifier = id
            label.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
            label.textColor = .white
            label.backgroundColor = UIColor.black.withAlphaComponent(0.48)
            view.addSubview(label)
        }
        history.numberOfLines = 4
        history.textColor = .white.withAlphaComponent(0.8)
    }

    private func layoutReadout() {
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let left = safe.minX + 12
        let width = min(safe.width - 24, 275)
        stateLabel.frame = CGRect(x: left, y: safe.minY + 8, width: width, height: 26)
        windowLabel.frame = CGRect(x: left, y: stateLabel.frame.maxY, width: width, height: 26)
        history.frame = CGRect(x: left, y: safe.midY - 42, width: width, height: 84)
    }
}

extension PagerViewController: UIDocumentPickerDelegate {
    private func navigate(_ name: String) {
        guard !scroll.isDragging, !scroll.isDecelerating else { return }
        switch name {
        case "首页", "推荐": display(library, channel: "推荐")
        case "关注", "朋友": display(library.filter(\.followed), channel: "关注", empty: "点作者头像下的加号，关注后在这里看作品。")
        case "01  网络分段取数", "02  视频预加载", "03  视频预渲染":
            present(PlaybackLab(modeIndex: name.hasPrefix("03") ? 2 : (name.hasPrefix("02") ? 1 : 0)), animated: true)
        case "菜单", "我":
            let panel = UIAlertController(title: "我的视频", message: "互动仅保存在本次会话中", preferredStyle: .actionSheet)
            let demos = name == "菜单" ? ["01  网络分段取数", "02  视频预加载", "03  视频预渲染"] : []
            for title in demos + ["我的收藏", "点赞过的", "本地作品"] {
                panel.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in self?.navigate(title) })
            }
            panel.addAction(UIAlertAction(title: "取消", style: .cancel))
            panel.popoverPresentationController?.sourceView = chrome.header
            present(panel, animated: true)
        case "我的收藏": display(library.filter(\.saved), channel: name)
        case "点赞过的": display(library.filter(\.liked), channel: name)
        case "本地作品": display(library.filter { $0.author == "我" }, channel: name)
        case "消息":
            let replies = library.flatMap { clip in
                clip.comments.filter { $0.hasPrefix("我 · ") }.map { "@\(clip.author)   \($0.dropFirst(4))" }
            }
            inform("我的评论", replies.isEmpty ? "还没有发过评论" : replies.joined(separator: "\n"))
        case "搜索":
            let panel = UIAlertController(title: "搜索视频", message: nil, preferredStyle: .alert)
            panel.addTextField { $0.placeholder = "作者、内容或话题" }
            panel.addAction(UIAlertAction(title: "取消", style: .cancel))
            panel.addAction(UIAlertAction(title: "搜索", style: .default) { [weak self, weak panel] _ in
                guard let self, let query = panel?.textFields?.first?.text else { return }
                self.display(self.library.filter { ($0.author + $0.caption).localizedCaseInsensitiveContains(query) },
                             channel: "搜索", empty: "没有匹配的视频")
            })
            present(panel, animated: true)
        case "添加视频":
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.movie], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        default: display(library.filter { $0.channel == name }, channel: name)
        }
    }

    private func inform(_ title: String, _ text: String) {
        let panel = UIAlertController(title: title, message: text, preferredStyle: .alert)
        panel.addAction(UIAlertAction(title: "知道了", style: .default))
        present(panel, animated: true)
    }

    private func display(_ clips: [FeedVideo], channel: String, empty: String = "这里还没有视频") {
        guard !clips.isEmpty else { inform(channel, empty); return }
        adjusting = true
        for index in mounted.keys.sorted() { detach(index) }
        feed = clips
        ids = clips.map(\.id)
        selected = 0
        scroll.contentOffset = .zero
        scroll.contentSize.height = scroll.bounds.height * CGFloat(clips.count)
        chrome.select(channel)
        adjusting = false
        finish()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)
        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: .zero)]) { [weak self] _, image, _, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let image else { self.inform("无法打开", "请选择可播放的视频文件"); return }
                let clip = FeedVideo(UUID().uuidString, "我", "本地作品", url.deletingPathExtension().lastPathComponent,
                                     0, 0, [], url: url, cover: UIImage(cgImage: image))
                self.library.insert(clip, at: 0)
                self.display(self.library, channel: "推荐")
            }
        }
    }
}
