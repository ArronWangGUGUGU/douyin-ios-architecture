import AVFoundation
import UIKit

final class VideoPage: UIViewController {
    let number: Int
    private var visible = false
    private var video: FeedVideo!
    private let player = AVQueuePlayer()
    private lazy var movie = AVPlayerLayer(player: player)
    private var loop: AVPlayerLooper?
    private var clock: Any?
    private var selected = false
    private var paused = false
    private let poster = UIImageView()
    private let fade = CAGradientLayer()
    private let pauseIcon = UIImageView(image: UIImage(systemName: "play.fill"))
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let author = UILabel()
    private let caption = UILabel()
    private let avatar = UIButton()
    private let follow = UIButton()
    private let like = UIButton()
    private let comment = UIButton()
    private let save = UIButton()
    private let share = UIButton()

    init(number: Int) {
        self.number = number
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setVisible(_ value: Bool) {
        guard value != visible else { return }
        visible = value
        beginAppearanceTransition(value, animated: false)
        endAppearanceTransition()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        view.addSubview(poster)
        movie.videoGravity = .resizeAspectFill
        view.layer.addSublayer(movie)
        fade.colors = [UIColor.black.withAlphaComponent(0.45).cgColor, UIColor.clear.cgColor,
                       UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.75).cgColor]
        fade.locations = [0, 0.24, 0.58, 1]
        view.layer.addSublayer(fade)
        view.tintColor = .white
        pauseIcon.tintColor = UIColor.white.withAlphaComponent(0.8)
        pauseIcon.contentMode = .scaleAspectFit
        pauseIcon.accessibilityIdentifier = "paused"
        progress.progressTintColor = .white
        progress.trackTintColor = .white.withAlphaComponent(0.25)
        progress.accessibilityIdentifier = "playback"
        author.font = .systemFont(ofSize: 18, weight: .semibold)
        caption.font = .systemFont(ofSize: 15, weight: .medium)
        caption.numberOfLines = 3
        for label in [author, caption] {
            label.textColor = .white
            label.shadowColor = UIColor.black.withAlphaComponent(0.35)
            label.shadowOffset = CGSize(width: 0, height: 1)
        }
        avatar.imageView?.contentMode = .scaleAspectFill
        avatar.layer.cornerRadius = 24
        avatar.clipsToBounds = true
        avatar.layer.borderColor = UIColor.white.cgColor
        avatar.layer.borderWidth = 1.6
        avatar.accessibilityLabel = "作者"
        avatar.addTarget(self, action: #selector(showAuthor), for: .touchUpInside)
        follow.layer.cornerRadius = 11
        follow.addTarget(self, action: #selector(toggleFollow), for: .touchUpInside)
        for (button, icon, label, action) in [
            (like, "heart.fill", "点赞", #selector(toggleLike)),
            (comment, "ellipsis.bubble.fill", "评论", #selector(showComments)),
            (save, "star.fill", "收藏", #selector(toggleSave)),
            (share, "arrowshape.turn.up.right.fill", "分享", #selector(showShare))
        ] {
            button.accessibilityLabel = label
            button.configuration = .plain()
            button.configuration?.imagePlacement = .top
            button.configuration?.imagePadding = 3
            button.configuration?.contentInsets = .zero
            button.symbol(icon, size: 31)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.28
            button.layer.shadowRadius = 2
            button.layer.shadowOffset = CGSize(width: 0, height: 1)
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        [pauseIcon, progress, author, caption, avatar, follow, like, comment, save, share].forEach(view.addSubview)
        let tap = UITapGestureRecognizer(target: self, action: #selector(togglePlay))
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleLike(_:)))
        double.numberOfTapsRequired = 2
        tap.require(toFail: double)
        tap.delegate = self
        double.delegate = self
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(double)
        view.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "播放或暂停") { [weak self] _ in self?.togglePlay(); return true }
        ]
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let rect = view.bounds
        let inset = view.safeAreaInsets
        let compact = rect.height < 510
        let left = inset.left + 14
        let right = rect.width - inset.right - 36
        let bottom = rect.height - 16
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        movie.frame = rect
        fade.frame = rect
        CATransaction.commit()
        poster.frame = rect
        pauseIcon.frame = CGRect(x: rect.midX - 24, y: rect.midY - 28, width: 48, height: 56)
        progress.frame = CGRect(x: 0, y: rect.height - 2, width: rect.width, height: 2)
        let width = right - left - 40
        let height = caption.sizeThatFits(CGSize(width: width, height: 84)).height
        caption.frame = CGRect(x: left, y: bottom - height, width: width, height: height)
        author.frame = CGRect(x: left, y: caption.frame.minY - 32, width: width, height: 26)
        let step: CGFloat = compact ? 52 : 73
        for (i, button) in [share, save, comment, like].enumerated() {
            button.frame = CGRect(x: right - 31, y: bottom - 58 - CGFloat(i) * step, width: 62, height: compact ? 50 : 62)
        }
        avatar.frame = CGRect(x: right - 24, y: like.frame.minY - 63, width: 48, height: 48)
        follow.frame = CGRect(x: right - 11, y: avatar.frame.maxY - 12, width: 22, height: 22)
    }

    // 邻页在挂载时装入本地资源，首帧就绪前显示同一素材的封面。
    func bind(_ clip: FeedVideo, id: String) {
        loadViewIfNeeded()
        video = clip
        author.text = "@\(clip.author)"
        author.accessibilityIdentifier = id
        caption.text = clip.caption
        poster.image = clip.cover
        avatar.setImage(clip.cover.withRenderingMode(.alwaysOriginal), for: .normal)
        pauseIcon.isHidden = true
        progress.progress = 0
        refreshActions()
        movie.player = player
        let trace = number == 1 ? StartupTrace.current : nil
        trace?.watch(player, layer: movie, on: self)
        if trace?.delayed != true { prepareLoop() }
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            guard let self, let duration = self.player.currentItem?.duration.seconds,
                  duration.isFinite, duration > 0 else { return }
            self.progress.progress = Float(time.seconds / duration)
        }
        view.setNeedsLayout()
    }

    weak var startupLabel: UILabel?

    private func prepareLoop() {
        if number == 1 { StartupTrace.current?.mark("prepare") }
        loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: video.url))
    }

    func setPlaying(_ active: Bool) {
        selected = active
        if active && !paused {
            if loop == nil { prepareLoop() }
            if number == 1 { StartupTrace.current?.mark("play") }
            player.play()
        } else { player.pause() }
    }

    func leavePage() {
        if number == 1 { StartupTrace.current?.cancel() }
        startupLabel?.removeFromSuperview()
        setPlaying(false)
        paused = false
        pauseIcon.isHidden = true
        player.seek(to: .zero)
    }

    func recycle() {
        startupLabel?.removeFromSuperview()
        if number == 1 { StartupTrace.current?.cancel() }
        setPlaying(false)
        paused = false
        if let clock { player.removeTimeObserver(clock) }
        clock = nil
        loop?.disableLooping()
        loop = nil
        movie.player = nil
        player.removeAllItems()
        video = nil
    }

    private func refreshActions() {
        func count(_ value: Int) -> String {
            value >= 10000 ? String(format: "%.1f万", Double(value) / 10000) : String(value)
        }
        follow.symbol(video.followed ? "checkmark" : "plus", size: 13, weight: .bold)
        follow.backgroundColor = video.followed ? .darkGray : .accentRed
        follow.accessibilityLabel = video.followed ? "取消关注" : "关注作者"
        like.tintColor = video.liked ? .accentRed : .white
        save.tintColor = video.saved ? .systemYellow : .white
        like.accessibilityValue = video.liked ? "已赞" : "未赞"
        save.accessibilityValue = video.saved ? "已收藏" : "未收藏"
        for (button, title) in [(like, count(video.likes + (video.liked ? 1 : 0))),
                                (comment, count(video.comments.count)),
                                (save, count(video.saves + (video.saved ? 1 : 0))), (share, "分享")] {
            button.configuration?.attributedTitle = AttributedString(title, attributes: AttributeContainer([
                .font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: UIColor.white
            ]))
        }
    }

    @objc private func togglePlay() {
        guard selected else { return }
        paused.toggle()
        pauseIcon.isHidden = !paused
        setPlaying(true)
    }

    @objc private func toggleLike() { video.liked.toggle(); refreshActions() }
    @objc private func toggleSave() { video.saved.toggle(); refreshActions() }
    @objc private func toggleFollow() { video.followed.toggle(); refreshActions() }

    @objc private func doubleLike(_ tap: UITapGestureRecognizer) {
        if !video.liked { toggleLike() }
        let heart = UIImageView(image: UIImage(systemName: "heart.fill"))
        heart.tintColor = .accentRed
        heart.frame = CGRect(origin: .zero, size: CGSize(width: 76, height: 68))
        heart.center = tap.location(in: view)
        view.addSubview(heart)
        UIView.animate(withDuration: 0.55, animations: {
            heart.transform = CGAffineTransform(rotationAngle: -0.16).scaledBy(x: 1.6, y: 1.6)
            heart.alpha = 0
        }, completion: { _ in heart.removeFromSuperview() })
    }

    @objc private func showComments() {
        let sheet = UIAlertController(title: "\(video.comments.count) 条评论",
                                      message: video.comments.joined(separator: "\n\n"), preferredStyle: .alert)
        sheet.addTextField { $0.placeholder = "留下评论（仅本次运行可见）" }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        sheet.addAction(UIAlertAction(title: "发送", style: .default) { [weak self, weak sheet] _ in
            guard let text = sheet?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return }
            self?.video.comments.insert("我 · " + text, at: 0)
            self?.refreshActions()
        })
        present(sheet, animated: true)
    }

    @objc private func showAuthor() {
        let sheet = UIAlertController(title: author.text, message: video.caption, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: follow.accessibilityLabel, style: .default) { [weak self] _ in self?.toggleFollow() })
        sheet.addAction(UIAlertAction(title: "关闭", style: .cancel))
        present(sheet, animated: true)
    }

    @objc private func showShare() {
        let sheet = UIActivityViewController(activityItems: [video.url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = share
        present(sheet, animated: true)
    }
}

extension VideoPage: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var target = touch.view
        while let current = target {
            if current is UIControl { return false }
            target = current.superview
        }
        return true
    }
}
