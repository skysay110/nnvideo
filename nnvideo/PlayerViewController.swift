import UIKit
import AVFoundation
import AVKit
import MediaPlayer

/// 只负责承载 AVPlayerLayer 的视图
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { return AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { return layer as! AVPlayerLayer }
}

/// 全屏播放器：手势（双击暂停 / 横滑进度 / 左右竖滑亮度音量）、倍速、画中画、
/// 进度记忆、自动连播、选集抽屉、弹幕、错误重试
final class PlayerViewController: UIViewController {

    // MARK: 数据

    private var session: PlaySession
    private var startAt: Double
    private var currentURL: URL?
    private var resolvedVia = ""
    private var requestToken = 0
    private var notifiedOrientation = false
    private var orientationTimer: Timer?
    /// 当前片子是不是竖屏片（未知时按横屏处理）
    private(set) var isPortraitVideo = false

    // MARK: 播放内核

    private let player = AVPlayer()
    private let layerView = PlayerLayerView()
    private let overlay = DanmakuOverlayView(frame: .zero)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let bigPlay = UIImageView()
    private let errorLabel = UILabel()
    private var statusObservation: NSKeyValueObservation?
    /// 一直转圈的看门狗：超时就交给详情页换线路
    private var loadWatchdog: Timer?
    private var signedLoader: SignedResourceLoader?
    private var localPlaylistTried = false
    /// 失败后自动重来的次数（缓存线路预热需要时间，别一次失败就判死）
    private var autoRetries = 0
    private var timeObserver: Any?
    private var pip: AVPictureInPictureController?
    private let volumeView = MPVolumeView(frame: CGRect(x: -200, y: -200, width: 20, height: 20))
    /// 临时挂载 volumeView 的序号，防止旧的回调把它提前摘掉
    private var volumeAttachToken = 0

    // MARK: 控件

    private let topBar = UIView()
    private let bottomBar = UIView()
    private let topShade = CAGradientLayer()
    private let bottomShade = CAGradientLayer()
    private let sideStack = UIStackView()
    private let fsButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let danmakuToggle = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let currentLabel = UILabel()
    private let totalLabel = UILabel()
    private let slider = UISlider()
    private let playButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let speedButton = UIButton(type: .system)
    private let episodeButton = UIButton(type: .system)
    private let hud = GlassView(tone: .dark, radius: 18)
    private let hudLabel = UILabel()

    private var bottomConstraint: NSLayoutConstraint?
    private var hideTimer: Timer?
    private var lastSave: Double = 0
    private var lastVolumeFloat: Float?
    private var controlsVisible = true
    /// 控件刚显示出来的时间，避免刚弹出来点一下就被藏了
    private var controlsShownAt = Date.distantPast
    private var danmakuOn = true
    private var isSeeking = false
    private var seekStartTime: Double = 0
    /// 拖进度条前是否在播，松手后要恢复
    private var resumeAfterSeek = false
    /// 拖动预览 seek 的节流时间戳
    private var lastPreviewSeek: CFTimeInterval = 0
    /// 拖动预览用的序号，防止旧 seek 回调覆盖新位置
    private var previewToken = 0
    private var holdingSpeed = false
    private var panMode = 0            // 0 无 1 进度 2 亮度 3 音量
    private var panBase: CGFloat = 0
    private var panBrightness: CGFloat = 0
    private var panVolume: Float = 0

    private var speeds: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
    private var speedIndex = 0

    // MARK: 初始化

    init(session: PlaySession, startAt: Double = 0) {
        self.session = session
        self.startAt = startAt
        super.init(nibName: nil, bundle: nil)
        modalPresentationCapturesStatusBarAppearance = true
        // 播放状态以 AVPlayer 为准：缓冲、中断、播完都能同步到按钮
        playStateObs = player.observe(\.timeControlStatus, options: [.new, .initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.syncPlayUI() }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: 内嵌 / 全屏

    enum Mode {
        case fullscreen
        case inline
    }

    /// 播放器呈现形态：详情页内嵌 or 整屏
    var mode: Mode = .fullscreen
    /// 整屏直接弹出（没有外层容器）时，自己显示左上角关闭键
    var showsOwnClose = false
    /// 形态切换过程中不要触发自动暂停
    var isTransitioning = false
    private var topSafeC: NSLayoutConstraint?
    private var topRawC: NSLayoutConstraint?
    private var bottomHeightC: NSLayoutConstraint?
    private var topHeightC: NSLayoutConstraint?
    private var bigPlayW: NSLayoutConstraint?
    private var bigPlayH: NSLayoutConstraint?
    /// 点左上角收起（详情页负责把它收起或退出全屏）
    var onRequestClose: ((PlayerViewController) -> Void)?
    /// 点右下角全屏按钮（详情页负责切换形态）
    var onToggleFullscreen: ((PlayerViewController) -> Void)?
    /// 这条线路播不了（详情页负责自动换源）
    var onPlaybackFailed: ((PlayerViewController) -> Void)?
    /// 拿到视频真实画面尺寸后回调：true = 横屏片（详情页负责自动全屏横屏）
    var onReadyOrientation: ((PlayerViewController, Bool) -> Void)?
    /// 控制层显示/隐藏回调（全屏容器据此同步右上角关闭按钮）
    var onControlsVisibleChanged: ((Bool) -> Void)?
    /// 切换了剧集（详情页据此同步选集高亮）
    var onEpisodeChanged: ((Int) -> Void)?
    /// 当前控制层是否可见（给外层容器读）
    var controlsVisibleForHost: Bool { controlsVisible }
    /// 播放状态观察
    private var playStateObs: NSKeyValueObservation?

    /// 依据当前形态刷新按钮语义与紧凑度
    func applyMode() {
        let inline = (mode == .inline)
        closeButton.setImage(UIImage(systemName: inline ? "chevron.down" : "xmark"), for: .normal)
        fsButton.setImage(UIImage(systemName: inline ? "arrow.up.left.and.arrow.down.right"
                                                    : "arrow.down.right.and.arrow.up.left"),
                          for: .normal)

        // 内嵌时紧凑排版，把高度尽量留给画面
        topHeightC?.constant = inline ? 44 : 56
        bottomHeightC?.constant = inline ? 74 : 92
        topRawC?.isActive = inline
        topSafeC?.isActive = !inline
        bigPlayW?.constant = inline ? 52 : 76
        bigPlayH?.constant = inline ? 52 : 76
        // 关闭交给页面自己的返回键（内嵌）和外层容器的 ✕（全屏），这里全部让开，避免叠在同一个角
        // 直接以整屏方式弹出来（比如从「我的下载」进来）没有外层容器，这时必须自己给一个关闭键
        closeButton.isHidden = !showsOwnClose
        fsButton.isHidden = !inline
        titleLabel.isHidden = !inline
        subtitleLabel.isHidden = true
        sideStack.isHidden = inline
        setNeedsStatusBarAppearanceUpdate()

        guard isViewLoaded else { return }
        view.setNeedsLayout()
        // 还没上屏时直接排版，别做动画，否则刚进页面会看到控件跳一下
        if view.window == nil {
            view.layoutIfNeeded()
        } else {
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }
    }

    // MARK: 生命周期

    override var prefersStatusBarHidden: Bool { return mode == .fullscreen }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildVideo()
        buildTopBar()
        buildBottomBar()
        buildPanels()
        bindPlayer()
        danmakuOn = UserDefaults.standard.object(forKey: "nn.danmaku.on") as? Bool ?? true
        overlay.isHidden = !danmakuOn
        updateDanmakuButton()
        loadCurrent()
        applyMode()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        topShade.frame = topBar.bounds
        bottomShade.frame = bottomBar.bounds
        let top = mode == .inline ? 52 : view.safeAreaInsets.top + 62
        overlay.setTopInset(top)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isTransitioning { return }
        saveHistory()
        player.pause()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scheduleHide()
    }

    deinit {
        hideTimer?.invalidate()
        loadWatchdog?.invalidate()
        if let ob = timeObserver {
            player.removeTimeObserver(ob)
        }
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: 搭建画面

    private func buildVideo() {
        layerView.translatesAutoresizingMaskIntoConstraints = false
        layerView.playerLayer.player = player
        layerView.playerLayer.videoGravity = .resizeAspect
        layerView.backgroundColor = .black
        view.addSubview(layerView)

        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.timeProvider = { [weak self] in
            guard let self = self else { return 0 }
            let t = self.player.currentTime().seconds
            return t.isFinite ? t : 0
        }
        view.addSubview(overlay)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        bigPlay.image = UIImage(systemName: "play.circle.fill")
        bigPlay.tintColor = UIColor(white: 1, alpha: 0.90)
        bigPlay.alpha = 0
        bigPlay.isUserInteractionEnabled = false
        bigPlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bigPlay)

        errorLabel.textColor = UIColor(white: 1, alpha: 0.86)
        errorLabel.font = Theme.font(13)
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.isHidden = true
        errorLabel.isUserInteractionEnabled = true
        errorLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(retryTap)))
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorLabel)

        NSLayoutConstraint.activate([
            layerView.topAnchor.constraint(equalTo: view.topAnchor),
            layerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            layerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            layerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            bigPlay.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bigPlay.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            errorLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40)
        ])

        bigPlayW = bigPlay.widthAnchor.constraint(equalToConstant: 76)
        bigPlayH = bigPlay.heightAnchor.constraint(equalToConstant: 76)
        bigPlayW?.isActive = true
        bigPlayH?.isActive = true

        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        single.cancelsTouchesInView = false
        single.delegate = self
        view.addGestureRecognizer(single)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = self
        view.addGestureRecognizer(doubleTap)
        single.require(toFail: doubleTap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.cancelsTouchesInView = false
        pan.maximumNumberOfTouches = 1
        pan.minimumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)

        // 长按：临时倍速
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))
        hold.minimumPressDuration = 0.35
        hold.allowableMovement = 12
        hold.cancelsTouchesInView = false
        hold.delegate = self
        view.addGestureRecognizer(hold)
    }

    private func buildTopBar() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        topShade.colors = [UIColor(white: 0, alpha: 0.78).cgColor, UIColor(white: 0, alpha: 0).cgColor]
        topShade.locations = [0, 1]
        topBar.layer.addSublayer(topShade)

        closeButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        closeButton.tintColor = .white
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        topBar.addSubview(closeButton)

        titleLabel.text = session.vodName
        titleLabel.font = Theme.font(14, .semibold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(titleLabel)

        subtitleLabel.text = session.episodeName
        subtitleLabel.font = Theme.font(10.5)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.62)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(subtitleLabel)

        moreButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreButton.tintColor = .white
        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.addTarget(self, action: #selector(moreTap), for: .touchUpInside)
        topBar.addSubview(moreButton)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            closeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 4),
            titleLabel.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: moreButton.leadingAnchor, constant: -8),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 0),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: moreButton.leadingAnchor, constant: -8),

            moreButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            moreButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 34),
            moreButton.heightAnchor.constraint(equalToConstant: 34)
        ])

        topHeightC = topBar.heightAnchor.constraint(equalToConstant: 54)
        topHeightC?.isActive = true
        // 内嵌时贴住容器顶部（不吃详情页的状态栏安全区）
        topSafeC = topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        topRawC = topBar.topAnchor.constraint(equalTo: view.topAnchor)
        topSafeC?.isActive = true
    }

    private func buildBottomBar() {
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        bottomShade.colors = [UIColor(white: 0, alpha: 0).cgColor, UIColor(white: 0, alpha: 0.9).cgColor]
        bottomShade.locations = [0, 1]
        bottomBar.layer.addSublayer(bottomShade)

        currentLabel.text = "00:00"
        currentLabel.font = Theme.numFont(11)
        currentLabel.textColor = UIColor(white: 1, alpha: 0.9)
        currentLabel.textAlignment = .left
        currentLabel.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(currentLabel)

        totalLabel.text = "00:00"
        totalLabel.font = Theme.numFont(11)
        totalLabel.textColor = UIColor(white: 1, alpha: 0.55)
        totalLabel.textAlignment = .right
        totalLabel.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(totalLabel)

        slider.minimumTrackTintColor = Theme.accent
        slider.maximumTrackTintColor = UIColor(white: 1, alpha: 0.22)
        slider.setThumbImage(PlayerViewController.thumbImage(), for: .normal)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        bottomBar.addSubview(slider)

        styleIcon(prevButton, "backward.end.fill")
        styleIcon(playButton, "play.fill")
        styleIcon(nextButton, "forward.end.fill")
        prevButton.addTarget(self, action: #selector(prevTap), for: .touchUpInside)
        playButton.addTarget(self, action: #selector(playTap), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTap), for: .touchUpInside)
        bottomBar.addSubview(prevButton)
        bottomBar.addSubview(playButton)
        bottomBar.addSubview(nextButton)

        // 右下角全屏按钮
        fsButton.tintColor = .white
        fsButton.translatesAutoresizingMaskIntoConstraints = false
        fsButton.addTarget(self, action: #selector(fullscreenTap), for: .touchUpInside)
        bottomBar.addSubview(fsButton)

        // 右侧竖排功能键（全屏时显示）
        styleSide(danmakuToggle, icon: "text.bubble.fill")
        danmakuToggle.addTarget(self, action: #selector(toggleDanmaku), for: .touchUpInside)

        speedButton.setTitle("1.0x", for: .normal)
        styleSide(speedButton)
        speedButton.addTarget(self, action: #selector(speedTap), for: .touchUpInside)

        styleSide(episodeButton, icon: "list.bullet")
        episodeButton.addTarget(self, action: #selector(episodeTap), for: .touchUpInside)

        sideStack.axis = .vertical
        sideStack.spacing = 12
        sideStack.alignment = .center
        sideStack.translatesAutoresizingMaskIntoConstraints = false
        sideStack.addArrangedSubview(danmakuToggle)
        sideStack.addArrangedSubview(speedButton)
        sideStack.addArrangedSubview(episodeButton)
        view.addSubview(sideStack)

        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            currentLabel.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            currentLabel.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 10),
            currentLabel.widthAnchor.constraint(equalToConstant: 44),

            totalLabel.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            totalLabel.centerYAnchor.constraint(equalTo: currentLabel.centerYAnchor),
            totalLabel.widthAnchor.constraint(equalToConstant: 44),

            slider.leadingAnchor.constraint(equalTo: currentLabel.trailingAnchor, constant: 8),
            slider.trailingAnchor.constraint(equalTo: totalLabel.leadingAnchor, constant: -8),
            slider.centerYAnchor.constraint(equalTo: currentLabel.centerYAnchor),

            playButton.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            playButton.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -12),

            prevButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            prevButton.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 18),
            nextButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            nextButton.leadingAnchor.constraint(equalTo: prevButton.trailingAnchor, constant: 18),

            fsButton.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            fsButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            fsButton.widthAnchor.constraint(equalToConstant: 34),
            fsButton.heightAnchor.constraint(equalToConstant: 34),

            sideStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            sideStack.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -14)
        ])

        bottomHeightC = bottomBar.heightAnchor.constraint(equalToConstant: 92)
        bottomHeightC?.isActive = true

        let bc = bottomBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        bc.isActive = true
        bottomConstraint = bc
    }

    /// 右侧竖排按钮：半透明圆形
    private func styleSide(_ b: UIButton, icon: String? = nil) {
        b.backgroundColor = UIColor(white: 0, alpha: 0.34)
        b.layer.cornerRadius = 20
        b.layer.cornerCurve = .continuous
        b.layer.borderWidth = 0.8
        b.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        b.tintColor = .white
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = Theme.numFont(11, .semibold)
        if let icon = icon {
            b.setImage(UIImage(systemName: icon), for: .normal)
        }
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    @objc private func fullscreenTap() {
        onToggleFullscreen?(self)
    }

    private func makeDanmakuShortcut() -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle("弹", for: .normal)
        b.titleLabel?.font = Theme.font(13, .heavy)
        b.setTitleColor(.white, for: .normal)
        b.layer.borderWidth = 0.8
        b.layer.borderColor = UIColor(white: 1, alpha: 0.30).cgColor
        b.layer.cornerRadius = 12
        b.layer.cornerCurve = .continuous
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 28).isActive = true
        b.heightAnchor.constraint(equalToConstant: 24).isActive = true
        b.addTarget(self, action: #selector(toggleDanmaku), for: .touchUpInside)
        danmakuShortcut = b
        return b
    }

    private weak var danmakuShortcut: UIButton?

    private func styleIcon(_ b: UIButton, _ name: String) {
        if !name.isEmpty {
            b.setImage(UIImage(systemName: name), for: .normal)
            b.tintColor = .white
        }
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 38).isActive = true
        b.heightAnchor.constraint(equalToConstant: 38).isActive = true
    }

    private func buildPanels() {
        hud.translatesAutoresizingMaskIntoConstraints = false
        hud.alpha = 0
        hud.isUserInteractionEnabled = false
        view.addSubview(hud)

        hudLabel.font = Theme.numFont(13, .semibold)
        hudLabel.textColor = .white
        hudLabel.textAlignment = .center
        hudLabel.translatesAutoresizingMaskIntoConstraints = false
        hud.content.addSubview(hudLabel)

        NSLayoutConstraint.activate([
            hud.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hud.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 74),
            hud.heightAnchor.constraint(equalToConstant: 34),
            hud.widthAnchor.constraint(greaterThanOrEqualToConstant: 90),

            hudLabel.leadingAnchor.constraint(equalTo: hud.content.leadingAnchor, constant: 14),
            hudLabel.trailingAnchor.constraint(equalTo: hud.content.trailingAnchor, constant: -14),
            hudLabel.centerYAnchor.constraint(equalTo: hud.content.centerYAnchor)
        ])

        // 注意：MPVolumeView 一旦常驻在窗口里，系统就再也不会弹自己的音量条
        // （音量全交给这个隐藏视图处理）。所以平时不挂到视图树上，
        // 只在我们主动改音量时临时挂上，改完立刻摘掉，系统音量条恢复显示。
        volumeView.alpha = 0.01
    }

    // MARK: 播放内核绑定

    private func bindPlayer() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                     queue: .main) { [weak self] time in
            guard let self = self else { return }
            let t = time.seconds
            if !self.isSeeking && t.isFinite {
                self.updateTimeUI(t)
            }
            if self.controlsVisible {
                self.scheduleHide()
            }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(didPlayToEnd),
                                               name: .AVPlayerItemDidPlayToEndTime, object: nil)
    }

    // MARK: 载入

    func load(session: PlaySession, startAt: Double = 0) {
        self.session = session
        notifiedOrientation = false
        isPortraitVideo = false
        autoRetries = 0
        self.startAt = startAt
        titleLabel.text = session.vodName
        subtitleLabel.text = session.episodeName
        loadCurrent()
    }

    private func loadCurrent() {
        guard session.index >= 0, session.index < session.episodes.count else {
            showError("没有更多剧集")
            return
        }
        requestToken += 1
        let token = requestToken
        let ep = session.episodes[session.index]

        showError("")
        spinner.startAnimating()
        bigPlay.alpha = 0

        PlayResolver.shared.resolve(playerId: session.playerId, epUrl: ep.url) { [weak self] url, via in
            DispatchQueue.main.async {
                guard let self = self, token == self.requestToken else { return }
                guard let url = url else {
                    self.spinner.stopAnimating()
                    if self.autoRetries < 2 {
                        self.autoRetries += 1
                        self.showError("正在重试（\(self.autoRetries)/2）…\n\(via)")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                            guard let self = self, token == self.requestToken else { return }
                            self.loadCurrent()
                        }
                        return
                    }
                    self.autoRetries = 0
                    self.showError("这个源暂时播不了\n\(via)\n点此重试")
                    self.onPlaybackFailed?(self)
                    return
                }
                self.autoRetries = 0
                self.currentURL = url
                self.resolvedVia = via
                self.startPlayback(url: url)
            }
        }

        // 弹幕
        overlay.load([])
        DanmakuLoader.load(vodId: session.vodId, episode: session.index) { [weak self] items in
            guard let self = self, token == self.requestToken else { return }
            self.overlay.load(items)
        }
    }

    private func startPlayback(url: URL) {
        localPlaylistTried = false
        let asset: AVURLAsset
        if let signer = Src24.shared.signer(for: url),
           LocalProxy.shared.start(signer: signer),
           let local = LocalProxy.shared.url(for: url) {
            // 走本地 HTTP 代理：真实 http 响应，避开自定义 scheme 的媒体类型嗅探问题
            asset = AVURLAsset(url: local, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": signer.userAgent, "Accept": "*/*"]
            ])
        } else if let signer = Src24.shared.signer(for: url) {
            // CDN 需要逐条签名：交给资源加载器统一处理（播放列表重写 + 分片签名）
            let loader = SignedResourceLoader(signer: signer)
            signedLoader = loader
            let wrapped = SignedResourceLoader.wrap(url)
            // 显式告诉 AVFoundation 这是 HLS，自定义 scheme 无法靠扩展名/嗅探判定
            asset = AVURLAsset(url: wrapped,
                               options: ["AVURLAssetOutOfBandMIMETypeKey": "application/vnd.apple.mpegurl"])
            asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "nn.src24.loader"))
        } else {
            let extraHeaders = Src24.shared.headers(for: url)
            if !extraHeaders.isEmpty, LocalProxy.shared.start(headers: extraHeaders),
               let local = LocalProxy.shared.url(for: url) {
                // 地址本身已带签名，只需要补 UA：走本地代理，绕开 AVPlayer 改不了请求头的问题
                asset = AVURLAsset(url: local, options: [
                    "AVURLAssetHTTPHeaderFieldsKey": extraHeaders
                ])
            } else if !extraHeaders.isEmpty {
                // AVURLAssetHTTPHeaderFieldsKey 必须用字符串字面量，Swift 里没有对应常量
                asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": extraHeaders])
            } else if url.pathExtension.isEmpty {
                // 解析出来的 mp4 直链常常没有后缀，显式声明媒体类型，否则 AVPlayer 打不开
                asset = AVURLAsset(url: url, options: ["AVURLAssetOutOfBandMIMETypeKey": "video/mp4"])
            } else {
                asset = AVURLAsset(url: url)
            }
        }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 5
        statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            guard let self = self else { return }
            switch item.status {
            case .readyToPlay:
                self.spinner.stopAnimating()
                self.showError("")
                self.disarmLoadWatchdog()
                self.applyStartPosition()
                self.notifyOrientationIfNeeded()
            case .failed:
                self.spinner.stopAnimating()
                // 自定义 scheme 被 AVPlayer 拒时，改用「本地 m3u8 + 预签名地址」再试一次
                if !self.localPlaylistTried, let signer = Src24.shared.signer(for: url) {
                    self.localPlaylistTried = true
                    self.showError("正在切换播放方式…")
                    SignedResourceLoader.makeLocalPlaylist(real: url, signer: signer) { [weak self] file in
                        guard let self = self, let file = file else {
                            self?.scheduleAutoRetry(item.error?.localizedDescription ?? "")
                            return
                        }
                        self.playLocalPlaylist(file)
                    }
                    return
                }
                self.scheduleAutoRetry(item.error?.localizedDescription ?? "")
            default:
                break
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        armLoadWatchdog()
        startOrientationPolling()
        player.rate = speeds[speedIndex]
        overlay.playing = true
        updatePlayIcon()
        scheduleHide()
        setupPIP()
        Log.write("player start host=\(url.host ?? "-") via=\(resolvedVia)")
    }

    /// 兜底播放：本地 m3u8（每条分片已预签名）
    private func playLocalPlaylist(_ file: URL) {
        let ua = currentURL.flatMap { Src24.shared.signer(for: $0)?.userAgent } ?? "Mozi"
        let asset = AVURLAsset(url: file, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua, "Accept": "*/*"]
        ])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            guard let self = self else { return }
            switch item.status {
            case .readyToPlay:
                self.spinner.stopAnimating()
                self.showError("")
                self.disarmLoadWatchdog()
                self.applyStartPosition()
                self.notifyOrientationIfNeeded()
            case .failed:
                self.spinner.stopAnimating()
                self.scheduleAutoRetry(item.error?.localizedDescription ?? "")
            default:
                break
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        armLoadWatchdog()
        Log.write("player local playlist \(file.lastPathComponent)")
    }

    /// 转圈看门狗：14 秒还没就绪就认为这条线路这一集取不到流
    private func armLoadWatchdog() {
        disarmLoadWatchdog()
        loadWatchdog = Timer.scheduledTimer(withTimeInterval: 14, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            guard self.player.currentItem?.status != .readyToPlay else { return }
            Log.write("load watchdog fired")
            self.spinner.stopAnimating()
            self.onPlaybackFailed?(self)
        }
    }

    private func disarmLoadWatchdog() {
        loadWatchdog?.invalidate()
        loadWatchdog = nil
    }

    /// 失败后自动重来：缓存线路预热需要一点时间，一次失败不代表这集不能放
    private func scheduleAutoRetry(_ detail: String) {
        if autoRetries < 2 {
            autoRetries += 1
            showError("正在重试（\(autoRetries)/2）…" + (detail.isEmpty ? "" : "\n\(detail)"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self = self else { return }
                self.loadCurrent()
            }
        } else {
            autoRetries = 0
            showError("加载失败，点此重试" + (detail.isEmpty ? "" : "\n\(detail)"))
            onPlaybackFailed?(self)
        }
    }

    /// 有些线路 presentationSize 要等几秒才有，轮询兜底（最多约 8 秒）
    private func startOrientationPolling() {
        orientationTimer?.invalidate()
        var ticks = 0
        orientationTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            ticks += 1
            self.notifyOrientationIfNeeded()
            if self.notifiedOrientation || ticks >= 16 {
                t.invalidate()
                self.orientationTimer = nil
            }
        }
    }

    /// 视频真实画面比例：宽 > 高说明是横屏片
    private func notifyOrientationIfNeeded() {
        guard !notifiedOrientation, let item = player.currentItem else { return }
        let size = item.presentationSize
        guard size.width > 1, size.height > 1 else { return }
        isPortraitVideo = size.height > size.width * 1.02
        notifiedOrientation = true
        onReadyOrientation?(self, size.width > size.height * 1.05)
    }

    private func applyStartPosition() {
        guard startAt > 1 else { return }
        let target = CMTime(seconds: startAt, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            self?.overlay.resetCursor(to: self?.startAt ?? 0)
        }
        startAt = 0
    }

    // MARK: 播放控制

    @objc private func playTap() {
        if player.timeControlStatus != .paused {
            player.pause()
            overlay.playing = false
        } else {
            player.play()
            player.rate = speeds[speedIndex]
            overlay.playing = true
        }
        updatePlayIcon()
        scheduleHide()
    }

    @objc private func prevTap() {
        guard session.index > 0 else {
            toast("已经是第一集")
            return
        }
        jump(to: session.index - 1)
    }

    @objc private func nextTap() {
        guard session.index + 1 < session.episodes.count else {
            toast("已经是最后一集")
            return
        }
        jump(to: session.index + 1)
    }

    private func jump(to index: Int) {
        saveHistory()
        session.index = index
        startAt = 0
        subtitleLabel.text = session.episodeName
        loadCurrent()
        onEpisodeChanged?(index)
        toast(session.episodeName.isEmpty ? "第 \(index + 1) 集" : session.episodeName)
    }

    @objc private func didPlayToEnd() {
        overlay.playing = false
        if session.index + 1 < session.episodes.count {
            jump(to: session.index + 1)
        } else {
            showControls()
            bigPlay.alpha = 0
            toast("已播放完最后一集")
        }
    }

    /// 播放/暂停图标统一从这里刷，避免和真实播放状态脱节
    private func syncPlayUI() {
        // waitingToPlayAtSpecifiedRate 也算「在播」，只是卡在缓冲
        let playing = player.timeControlStatus != .paused
        playButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill"), for: .normal)
        overlay.playing = playing
    }

    private func updatePlayIcon() {
        syncPlayUI()
    }

    private func updateTimeUI(_ t: Double) {
        let d = player.currentItem?.duration.seconds ?? 0
        let dur = d.isFinite ? max(0, d) : 0
        currentLabel.text = Theme.duration(t)
        totalLabel.text = Theme.duration(dur)
        if dur > 0 {
            slider.value = Float(min(1.0, max(0.0, t / dur)))
        }
        if t - lastSave > 5 || t < lastSave {
            lastSave = t
            saveHistory(position: t, duration: dur)
        }
    }

    private func saveHistory() {
        let t = player.currentTime().seconds
        let d = player.currentItem?.duration.seconds ?? 0
        guard t.isFinite, t > 0 else { return }
        saveHistory(position: t, duration: d.isFinite ? d : 0)
    }

    private func saveHistory(position: Double, duration: Double) {
        guard position > 1 else { return }
        let rec = WatchRecord(vodId: session.vodId,
                              vodName: session.vodName,
                              pic: session.pic,
                              playerId: session.playerId,
                              sourceIndex: session.sourceIndex,
                              index: session.index,
                              episodeName: session.episodeName,
                              position: position,
                              duration: duration,
                              updatedAt: Date().timeIntervalSince1970)
        HistoryStore.shared.upsert(rec)
    }

    // MARK: 进度条

    @objc private func sliderTouchDown() {
        isSeeking = true
        resumeAfterSeek = player.timeControlStatus != .paused
        lastPreviewSeek = 0
    }

    @objc private func sliderChanged() {
        let d = player.currentItem?.duration.seconds ?? 0
        guard d.isFinite, d > 0 else { return }
        let target = Double(slider.value) * d
        currentLabel.text = Theme.duration(target)
        overlay.resetCursor(to: target)
        scrubPreview(to: target)
    }

    /// 拖动过程中就把画面带过去（节流 + 放宽容差换响应速度）
    private func scrubPreview(to target: Double) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastPreviewSeek > 0.12 else { return }
        lastPreviewSeek = now
        if player.timeControlStatus != .paused { player.pause() }
        previewToken += 1
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: CMTime(seconds: 0.4, preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 0.4, preferredTimescale: 600),
                    completionHandler: { _ in })
    }

    @objc private func sliderTouchUp() {
        let d = player.currentItem?.duration.seconds ?? 0
        let resume = resumeAfterSeek
        resumeAfterSeek = false
        isSeeking = false
        guard d.isFinite, d > 0 else {
            if resume { resumePlayback() }
            scheduleHide()
            return
        }
        let target = Double(slider.value) * d
        previewToken += 1
        currentLabel.text = Theme.duration(target)
        overlay.resetCursor(to: target)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self else { return }
            self.overlay.resetCursor(to: target)
            if resume { self.resumePlayback() }
        }
        scheduleHide()
    }

    private func resumePlayback() {
        player.play()
        player.rate = speeds[speedIndex]
        syncPlayUI()
    }

    // MARK: 手势

    @objc private func singleTap() {
        // 点画面空白处：有控件就收起来，没控件就弹出来
        if controlsVisible {
            if Date().timeIntervalSince(controlsShownAt) < 0.7 { return }
            hideControls()
        } else {
            showControls()
        }
    }

    @objc private func doubleTap() {
        playTap()
    }

    /// 长按临时倍速，松开恢复成当前设置的速度
    @objc private func handleHold(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            // 正在滑进度的时候不要触发倍速
            guard !holdingSpeed, !isSeeking, panMode == 0 else { return }
            holdingSpeed = true
            player.rate = 2.0
            hudShow("长按中 · 2.0× 倍速")
        case .ended, .cancelled, .failed:
            guard holdingSpeed else { return }
            holdingSpeed = false
            player.rate = speeds[speedIndex]
            hudShow(String(format: "%.2g× 倍速", speeds[speedIndex]))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.hideHud()
            }
        default:
            break
        }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let p = g.translation(in: view)
        switch g.state {
        case .began:
            // 开始滑动就退出长按倍速，滑动和倍速不叠加
            if holdingSpeed {
                holdingSpeed = false
                player.rate = speeds[speedIndex]
                hideHud()
            }
            // 只有横向滑动有效：左右滑进度。竖向不再调亮度/音量
            let v0 = g.velocity(in: view)
            if abs(p.x) > abs(p.y) || abs(v0.x) > abs(v0.y) {
                panMode = 1
                seekStartTime = player.currentTime().seconds
                isSeeking = true
                resumeAfterSeek = player.timeControlStatus != .paused
                lastPreviewSeek = 0
                hideTimer?.invalidate()
            } else {
                panMode = 0
            }
        case .changed:
            if panMode == 1 {
                let d = player.currentItem?.duration.seconds ?? 0
                if d.isFinite, d > 0 {
                    let delta = Double(p.x / max(1, view.bounds.width)) * d * 0.6
                    let target = min(d, max(0, seekStartTime + delta))
                    currentLabel.text = Theme.duration(target)
                    // 进度条跟着一起走
                    slider.value = Float(min(1, max(0, target / d)))
                    hudShow("\(Theme.duration(target)) / \(Theme.duration(d))")
                    scrubPreview(to: target)
                }
            }
        case .ended, .cancelled:
            if panMode == 1 {
                let d = player.currentItem?.duration.seconds ?? 0
                let resume = resumeAfterSeek
                resumeAfterSeek = false
                if d.isFinite, d > 0 {
                    let delta = Double(p.x / max(1, view.bounds.width)) * d * 0.6
                    let target = min(d, max(0, seekStartTime + delta))
                    previewToken += 1
                    player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                                toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                        guard let self = self else { return }
                        self.overlay.resetCursor(to: target)
                        if resume { self.resumePlayback() }
                    }
                } else if resume {
                    resumePlayback()
                }
                isSeeking = false
            }
            panMode = 0
            hideHud()
            scheduleHide()
        default:
            break
        }
    }

    private func currentVolume() -> Float {
        return AVAudioSession.sharedInstance().outputVolume
    }

    private func setVolume(_ v: Float) {
        // 临时把 volumeView 挂进层级（否则设不动系统音量），设完马上摘掉，
        // 保证音量键仍能拉起系统音量条
        volumeAttachToken += 1
        let token = volumeAttachToken
        if volumeView.superview == nil {
            volumeView.alpha = 0.01
            volumeView.isHidden = false
            view.addSubview(volumeView)
        }
        for sub in volumeView.subviews {
            if let s = sub as? UISlider {
                s.value = v
                break
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.volumeAttachToken == token else { return }
            self.volumeView.removeFromSuperview()
        }
    }

    // MARK: 控制层显隐

    private func showControls() {
        controlsVisible = true
        controlsShownAt = Date()
        UIView.animate(withDuration: 0.24) {
            self.topBar.alpha = 1
            self.sideStack.alpha = 1
            self.bottomBar.alpha = 1
        }
        if player.rate <= 0 {
            bigPlay.alpha = 1
        }
        onControlsVisibleChanged?(true)
        scheduleHide()
    }

    private func hideControls() {
        controlsVisible = false
        UIView.animate(withDuration: 0.24) {
            self.topBar.alpha = 0
            self.sideStack.alpha = 0
            self.bottomBar.alpha = 0
            self.bigPlay.alpha = 0
        }
        onControlsVisibleChanged?(false)
        hideTimer?.invalidate()
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        guard player.rate > 0 else { return }
        hideTimer = Timer.scheduledTimer(withTimeInterval: 4.5, repeats: false) { [weak self] _ in
            self?.hideControls()
        }
    }

    private func hudShow(_ text: String) {
        hudLabel.text = text
        hud.alpha = 1
    }

    private func hideHud() {
        UIView.animate(withDuration: 0.3) {
            self.hud.alpha = 0
        }
    }

    private func toast(_ text: String) {
        hudLabel.text = text
        hud.alpha = 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.hideHud()
        }
    }

    private func showError(_ text: String) {
        if text.isEmpty {
            errorLabel.isHidden = true
            return
        }
        errorLabel.text = text
        errorLabel.isHidden = false
    }

    @objc private func retryTap() {
        loadCurrent()
    }

    // MARK: 弹幕

    @objc private func toggleDanmaku() {
        danmakuOn.toggle()
        UserDefaults.standard.set(danmakuOn, forKey: "nn.danmaku.on")
        overlay.isHidden = !danmakuOn
        overlay.playing = danmakuOn
        updateDanmakuButton()
        toast(danmakuOn ? "弹幕已开启" : "弹幕已关闭")
    }

    private func updateDanmakuButton() {
        danmakuToggle.tintColor = danmakuOn ? .white : UIColor(white: 1, alpha: 0.35)
        danmakuShortcut?.alpha = danmakuOn ? 1.0 : 0.45
        danmakuShortcut?.layer.borderColor = (danmakuOn ? UIColor(white: 1, alpha: 0.30)
            : UIColor(white: 1, alpha: 0.12)).cgColor
    }

    // MARK: 菜单

    @objc private func speedTap() {
        speedIndex = (speedIndex + 1) % speeds.count
        let s = speeds[speedIndex]
        player.rate = s
        speedButton.setTitle(String(format: "%.2gx", s), for: .normal)
        overlay.speedFactor = CGFloat(s)
        toast("\(String(format: "%.2g", s)) 倍速")
    }

    @objc private func moreTap() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: danmakuOn ? "关闭弹幕" : "开启弹幕", style: .default) { [weak self] _ in
            self?.toggleDanmaku()
        })
        sheet.addAction(UIAlertAction(title: "弹幕字号：\(Int(overlay.fontSize))", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let next = self.overlay.fontSize >= 19 ? 13 : self.overlay.fontSize + 2
            self.overlay.fontSize = next
            self.toast("弹幕字号 \(Int(next))")
        })
        sheet.addAction(UIAlertAction(title: "弹幕速度", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.overlay.speedFactor = self.overlay.speedFactor >= 1.8 ? 0.8 : self.overlay.speedFactor + 0.4
            self.toast("弹幕速度 \(String(format: "%.1f", self.overlay.speedFactor))x")
        })
        if AVPictureInPictureController.isPictureInPictureSupported() {
            sheet.addAction(UIAlertAction(title: "画中画", style: .default) { [weak self] _ in
                self?.startPIP()
            })
        }
        sheet.addAction(UIAlertAction(title: "选集", style: .default) { [weak self] _ in
            self?.episodeTap()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = moreButton
            pop.sourceRect = moreButton.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func episodeTap() {
        // 高亮实时取自 session，避免抽屉里显示的集号和正在播的对不上
        let sheet = EpisodeSheetViewController(episodes: session.episodes,
                                               currentProvider: { [weak self] in self?.session.index ?? 0 })
        sheet.onPick = { [weak self] idx in
            guard let self = self else { return }
            self.jump(to: idx)
        }
        sheet.modalPresentationStyle = .pageSheet
        present(sheet, animated: true, completion: nil)
    }

    // MARK: 画中画

    private func setupPIP() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if pip == nil {
            pip = AVPictureInPictureController(playerLayer: layerView.playerLayer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
        }
    }

    private func startPIP() {
        guard let pip = pip else {
            toast("当前设备不支持画中画")
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }

    @objc private func keyboardWillHide() {
        bottomConstraint?.constant = -8
        UIView.animate(withDuration: 0.24) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func closeTap() {
        saveHistory()
        player.pause()
        if let close = onRequestClose {
            close(self)
            return
        }
        dismiss(animated: true, completion: nil)
    }

    static func thumbImage() -> UIImage {
        let size = CGSize(width: 14, height: 14)
        UIGraphicsBeginImageContextWithOptions(size, false, 0)
        let ctx = UIGraphicsGetCurrentContext()
        ctx?.setFillColor(UIColor.white.cgColor)
        ctx?.fillEllipse(in: CGRect(x: 1, y: 1, width: 12, height: 12))
        ctx?.setFillColor(Theme.accent.cgColor)
        ctx?.fillEllipse(in: CGRect(x: 4, y: 4, width: 6, height: 6))
        let img = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return img ?? UIImage()
    }
}

// MARK: - 手势过滤（避免吃掉控件区的点击/拖动）

extension PlayerViewController: UIGestureRecognizerDelegate {

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        // 竖直方向的拖动交给外层容器（竖屏全屏下滑退出），这里只管横向滑进度。
        // 判定放宽一点：速度还很小时别急着否决，否则要按一会儿手势才起得来
        if let p = g as? UIPanGestureRecognizer {
            let v = p.velocity(in: view)
            let px = abs(v.x), py = abs(v.y)
            if px < 60, py < 60 { return true }
            if py > px * 1.15 { return false }
        }
        return true
    }

    func gestureRecognizer(_ a: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        if a is UILongPressGestureRecognizer || b is UILongPressGestureRecognizer { return true }
        // 和外层的下滑退出手势并存，避免互相取消导致左右滑动要试好几次
        if a is UIPanGestureRecognizer, b is UIPanGestureRecognizer { return true }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in: view)
        if topBar.frame.contains(p) { return false }
        if bottomBar.frame.contains(p) { return false }
        return true
    }
}

// MARK: - 选集抽屉

final class EpisodeSheetViewController: UIViewController {

    var onPick: ((Int) -> Void)?

    private let episodes: [Episode]
    /// 当前在播的是第几集，每次取都读最新值
    private let currentProvider: () -> Int
    private let table = UITableView(frame: .zero, style: .plain)
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var scrolledOnce = false

    init(episodes: [Episode], currentProvider: @escaping () -> Int) {
        self.episodes = episodes
        self.currentProvider = currentProvider
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        view.layer.cornerRadius = 24
        view.layer.cornerCurve = .continuous

        titleLabel.text = "选集 · 共 \(episodes.count) 集"
        titleLabel.font = Theme.font(15, .semibold)
        titleLabel.textColor = Theme.txt
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = Theme.dim
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        view.addSubview(closeButton)

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 50
        table.register(EpisodeRowCell.self, forCellReuseIdentifier: EpisodeRowCell.reuseID)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),

            closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 32),
            closeButton.heightAnchor.constraint(equalToConstant: 32),

            table.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func closeTap() {
        dismiss(animated: true, completion: nil)
    }

    /// 打开时直接滚到正在播的那一集
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !scrolledOnce, !episodes.isEmpty else { return }
        scrolledOnce = true
        let row = min(max(0, currentProvider()), episodes.count - 1)
        if row > 0 {
            table.scrollToRow(at: IndexPath(row: row, section: 0), at: .middle, animated: false)
        }
    }
}

extension EpisodeSheetViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return episodes.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: EpisodeRowCell.reuseID, for: indexPath) as! EpisodeRowCell
        var name = episodes[indexPath.row].name
        if name.isEmpty { name = "第 \(indexPath.row + 1) 集" }
        cell.bind(name, current: indexPath.row == currentProvider())
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        (cell as? EpisodeRowCell)?.setCurrent(indexPath.row == currentProvider())
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        onPick?(indexPath.row)
        dismiss(animated: true, completion: nil)
    }
}