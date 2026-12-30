import AVFoundation
import UIKit

final class PlaybackLab: UIViewController {
    private let clips = FeedVideo.samples()
    private var origin: RangeOrigin?
    private var loader: RangePlayback?
    private var index = 0
    private var player = AVPlayer()
    private var candidate: Preview?
    private var serial = 0
    private var activeID = 0
    private var clockObserver: Any?
    private var motion: Int?
    private var rendering: Bool { mode.selectedSegmentIndex == 2 }

    // 小窗和大图使用同一个 AVPlayerLayer。候选从未调用 play。
    private final class Preview {
        let id: Int
        let source: String
        let loader: RangePlayback
        let player: AVPlayer
        let layer: AVPlayerLayer
        let started = CACurrentMediaTime()
        var ready: Double?
        var readAtReady = 0
        var observation: NSKeyValueObservation?

        init(id: Int, source: String, loader: RangePlayback, item: AVPlayerItem) {
            self.id = id
            self.source = source
            self.loader = loader
            player = AVPlayer(playerItem: item)
            player.isMuted = true
            layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            layer.borderColor = UIColor.systemMint.cgColor
            layer.borderWidth = 2
            layer.cornerRadius = 8
            layer.masksToBounds = true
            observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    guard let self, self.layer.isReadyForDisplay, self.ready == nil else { return }
                    self.readAtReady = loader.hitBytes
                    self.ready = CACurrentMediaTime()
                    print("RENDER ready #\(id) source=\(source) buildMs=\(Int((self.ready! - self.started) * 1000)) bytes=\(loader.hitBytes) network=\(loader.received) rate=\(self.player.rate)")
                }
            }
        }

        var usable: Bool {
            ready != nil && layer.isReadyForDisplay && player.currentItem?.status == .readyToPlay
                && player.rate == 0 && loader.hitBytes > 0
        }

        func discard() {
            observation = nil
            layer.removeFromSuperlayer()
            layer.player = nil
            player.replaceCurrentItem(with: nil)
            loader.close()
        }
    }
    private var layer = AVPlayerLayer()
    private var observation: NSKeyValueObservation?
    private var timer: Timer?
    private var started = 0.0
    private var firstFrame: Int?
    private var promoted = false
    private var networkAtReady = 0
    private var hitAtReady = 0
    private var closed = false

    private let mode = UISegmentedControl(items: ["01   按需分段", "02   预载下一条", "03   预渲染"])
    private let video = UIImageView()
    private let titleLine = UILabel()
    private let phase = UILabel()
    private let stats = UILabel()
    private let detail = UILabel()
    private let ahead = UIProgressView(progressViewStyle: .default)
    private let nextBar = UIProgressView(progressViewStyle: .default)
    private let delay = UIButton(type: .system)
    private let previous = UIButton(type: .system)
    private let forward = UIButton(type: .system)
    private let reset = UIButton(type: .system)
    private let close = UIButton(type: .system)
    private let heading = UILabel()
    private let stack = UIStackView()

    init(modeIndex: Int) {
        super.init(nibName: nil, bundle: nil)
        mode.selectedSegmentIndex = modeIndex
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(white: 0.06, alpha: 1)
        view.tintColor = .white
        heading.text = "起播实验"
        heading.font = .boldSystemFont(ofSize: 21)
        close.symbol("xmark.circle.fill", size: 24)
        close.accessibilityLabel = "关闭实验"
        close.addTarget(self, action: #selector(exitLab), for: .touchUpInside)
        mode.addTarget(self, action: #selector(restart), for: .valueChanged)
        video.contentMode = .scaleAspectFill
        video.clipsToBounds = true
        video.isUserInteractionEnabled = true
        video.layer.cornerRadius = 14
        video.isAccessibilityElement = true
        video.accessibilityIdentifier = "labVideo"
        for direction: UISwipeGestureRecognizer.Direction in [.up, .down] {
            let gesture = UISwipeGestureRecognizer(target: self, action: #selector(swipe(_:)))
            gesture.direction = direction
            video.addGestureRecognizer(gesture)
        }
        titleLine.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLine.accessibilityIdentifier = "labTitle"
        phase.font = .systemFont(ofSize: 15, weight: .semibold)
        phase.textColor = .systemMint
        phase.text = "正在启动本机 HTTP 服务"
        phase.accessibilityIdentifier = "labPhase"
        stats.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        stats.numberOfLines = 4
        stats.accessibilityIdentifier = "labStats"
        detail.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 2
        detail.accessibilityIdentifier = "labRange"
        ahead.progressTintColor = .systemTeal
        nextBar.progressTintColor = .systemMint
        stack.axis = .vertical
        stack.spacing = 9
        for label in [titleLine, phase, stats, detail] {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.75
        }
        let actions = UIStackView(arrangedSubviews: [previous, reset, forward])
        actions.distribution = .fillEqually
        actions.spacing = 8
        for (button, name, action) in [(previous, "上一条", #selector(back)),
                                       (forward, "下一条", #selector(advance)),
                                       (reset, "冷启动", #selector(restart))] {
            button.configuration = .gray()
            button.setTitle(name, for: .normal)
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        delay.setTitle("每段 +160 ms", for: .normal)
        delay.titleLabel?.font = .systemFont(ofSize: 13)
        delay.addTarget(self, action: #selector(toggleDelay), for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [phase, delay])
        delay.setContentHuggingPriority(.required, for: .horizontal)
        [titleLine, row, ahead, stats, nextBar, detail, actions].forEach(stack.addArrangedSubview)
        [heading, close, mode, video, stack].forEach(view.addSubview)
        do {
            let server = try RangeOrigin(clips: clips)
            origin = server
            server.start { [weak self] result in
                guard let self, !self.closed else { return }
                do {
                    self.loader = try RangePlayback(port: result.get(), clips: self.clips)
                    self.restart()
                } catch { self.phase.text = error.localizedDescription }
            }
        } catch { phase.text = error.localizedDescription }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 16, dy: 4)
        heading.frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width - 50, height: 38)
        close.frame = CGRect(x: safe.maxX - 42, y: safe.minY, width: 42, height: 38)
        mode.frame = CGRect(x: safe.minX, y: heading.frame.maxY + 6, width: safe.width, height: 34)
        let top = mode.frame.maxY + 12
        let h = safe.maxY - top
        if safe.width > 590 {
            video.frame = CGRect(x: safe.minX, y: top, width: safe.width * 0.4, height: h)
            stack.frame = CGRect(x: video.frame.maxX + 16, y: top, width: safe.width * 0.6 - 16, height: min(258, h))
        } else {
            video.frame = CGRect(x: safe.minX, y: top, width: safe.width, height: h - 270)
            stack.frame = CGRect(x: safe.minX, y: safe.maxY - 258, width: safe.width, height: 258)
        }
        layer.frame = video.bounds
        candidate?.layer.frame = previewFrame
    }

    private var previewFrame: CGRect {
        let width = min(video.bounds.width * 0.28, video.bounds.height * 0.32)
        return CGRect(x: video.bounds.width - width - 10, y: 10, width: width, height: width * 1.35)
    }

    private func preparePreview(_ loader: RangePlayback) {
        guard rendering, candidate == nil, let next = loader.makePreview() else { return }
        serial += 1
        let preview = Preview(id: serial, source: clips[index + 1].id, loader: next.loader, item: next.item)
        candidate = preview
        preview.layer.frame = previewFrame
        video.layer.addSublayer(preview.layer)
    }

    private func detachPlayer() {
        if let clockObserver { player.removeTimeObserver(clockObserver) }
        clockObserver = nil
        observation = nil
        player.pause()
        layer.player = nil
        layer.removeFromSuperlayer()
        player.replaceCurrentItem(with: nil)
    }

    @objc private func swipe(_ gesture: UISwipeGestureRecognizer) {
        if gesture.direction == .up { advance() } else { back() }
    }
    @objc private func back() { if index > 0 { play(index - 1, cold: false) } }
    @objc private func advance() { if index + 1 < clips.count { play(index + 1, cold: false) } }
    @objc private func restart() { play(index, cold: true) }

    @objc private func toggleDelay() {
        delay.isSelected.toggle()
        delay.setTitle(delay.isSelected ? "每段 +600 ms" : "每段 +160 ms", for: .normal)
        restart()
    }

    private func play(_ target: Int, cold: Bool) {
        guard let loader else { return }
        timer?.invalidate()
        started = CACurrentMediaTime()
        let hit = !cold && rendering && candidate?.source == clips[target].id && candidate?.usable == true
        detachPlayer()
        motion = nil
        index = target
        previous.isEnabled = index > 0
        forward.isEnabled = index + 1 < clips.count
        video.image = clips[index].cover
        titleLine.text = "\(index + 1) / \(clips.count)    @\(clips[index].author)    ·    上下划切换"
        video.accessibilityLabel = clips[index].author
        firstFrame = nil
        promoted = hit
        if hit, let preview = candidate, let ready = preview.ready {
            preview.observation = nil
            loader.close()
            self.loader = preview.loader
            player = preview.player
            layer = preview.layer
            activeID = preview.id
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.borderWidth = 0
            layer.cornerRadius = 0
            layer.frame = video.bounds
            CATransaction.commit()
            player.isMuted = false
            firstFrame = Int((started - ready) * 1000)
            networkAtReady = preview.loader.received
            hitAtReady = preview.readAtReady
            print("RENDER promote #\(activeID) source=\(preview.source) leadMs=\(firstFrame!) network=\(networkAtReady) sameLayer=\(layer === preview.layer) samePlayer=\(player === preview.player)")
            preview.loader.activatePreview(after: loader)
        } else {
            candidate?.discard()
            serial += 1
            activeID = serial
            let item = loader.select(index, preload: mode.selectedSegmentIndex > 0, slow: delay.isSelected, cold: cold)
            layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            layer.frame = video.bounds
            video.layer.addSublayer(layer)
            observation = layer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
                DispatchQueue.main.async {
                    guard let self, self.layer === layer, layer.isReadyForDisplay, self.firstFrame == nil else { return }
                    self.firstFrame = Int((CACurrentMediaTime() - self.started) * 1000)
                    self.networkAtReady = loader.received
                    self.hitAtReady = loader.hitBytes
                    print("LAB ready clip=\(target) ms=\(self.firstFrame!) read=\(loader.hitBytes) network=\(loader.received)")
                }
            }
            player.replaceCurrentItem(with: item)
        }
        candidate = nil
        let boundary = CMTime(value: 1, timescale: 30)
        clockObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: boundary)], queue: .main) { [weak self, weak layer] in
            guard let self, self.layer === layer, self.motion == nil, !self.closed else { return }
            self.motion = Int((CACurrentMediaTime() - self.started) * 1000)
        }
        player.playImmediately(atRate: 1)
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.update() }
    }

    private func update() {
        guard let loader, let item = player.currentItem else { return }
        let now = player.currentTime()
        let range = item.loadedTimeRanges.map(\.timeRangeValue).first { CMTimeRangeContainsTime($0, time: now) }
        let seconds = range.map { CMTimeRangeGetEnd($0).seconds - now.seconds } ?? 0
        let running = player.timeControlStatus == .playing && firstFrame != nil
        loader.updateBuffer(seconds.isFinite ? seconds : 0, playing: running)
        preparePreview(loader)
        let ended = item.duration.seconds.isFinite && now.seconds >= item.duration.seconds - 0.04
        if let failure = loader.failure ?? item.error?.localizedDescription {
            phase.text = failure
        } else {
            if let preview = candidate {
                if preview.usable {
                    phase.text = "下一条 #\(preview.id) 首帧已就绪"
                } else if preview.player.currentItem?.status == .failed || CACurrentMediaTime() - preview.started > 2 {
                    phase.text = "首帧未就绪，可按预载切换"
                } else {
                    phase.text = "正在准备下一条首帧"
                }
            } else {
                phase.text = loader.phase
            }
        }
        if ended && player.rate == 0 && loader.failure == nil {
            player.seek(to: .zero)
            player.playImmediately(atRate: 1)
        }
        ahead.progress = Float(min(loader.buffer / 1.8, 1))
        nextBar.progress = Float(loader.nextBytes) / Float(RangePlayback.goal)
        let elapsed = firstFrame.map { promoted ? "提前 \($0) ms" : "就绪 \($0) ms" } ?? "等待中"
        let time = motion.map { "\($0) ms" } ?? "等待中"
        let progress = mode.selectedSegmentIndex == 0
            ? "当前请求 \(loader.responseCount) 段     下载 \(loader.received / 1024) KiB"
            : "当前 #\(activeID)   播放越过 1/30 秒   \(time)"
        let aheadText = String(format: "%.1f", loader.buffer)
        let split = firstFrame == nil ? "等待首帧" : "预载读出 \(hitAtReady / 1024) · 新收 \(networkAtReady / 1024) KiB"
        stats.text = """
        可播 \(aheadText) s     首帧\(elapsed)
        首帧前   \(split)
        \(progress)
        读到预载 \(loader.hitBytes / 1024) KiB     下一条 \(loader.nextBytes / 1024) KiB
        """
        detail.text = loader.lastRange + "\n本机 HTTP · 128 KiB / 段 · 已取消 \(loader.cancellations) 次"
    }

    @objc private func exitLab() {
        closed = true
        timer?.invalidate()
        detachPlayer()
        candidate?.discard()
        candidate = nil
        loader?.close()
        origin?.stop()
        dismiss(animated: true)
    }
}
