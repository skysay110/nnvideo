import UIKit
import AVFoundation

/// 只负责承载 AVPlayerLayer 的视图
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { return AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { return layer as! AVPlayerLayer }
}

/// 自定义全屏播放器：进度条、暂停/继续、倍速、下一集、缓冲提示、横竖屏自适应
final class PlayerViewController: UIViewController {

    var onNext: (() -> Void)?

    private var player: AVPlayer
    private var item: AVPlayerItem

    private let stage = PlayerLayerView()
    private let topGrad = GradientView(colors: [UIColor(white: 0, alpha: 0.75), UIColor(white: 0, alpha: 0)])
    private let bottomGrad = GradientView(colors: [UIColor(white: 0, alpha: 0), UIColor(white: 0, alpha: 0.88)])
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private let slider = UISlider()
    private let currentLabel = UILabel()
    private let durationLabel = UILabel()
    private let speedButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorLabel = UILabel()

    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var hideWork: DispatchWorkItem?
    private var isScrubbing = false
    private var speeds: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
    private var speedIndex = 0
    private var wantPlaying = true

    init(url: URL, title: String) {
        let it = AVPlayerItem(url: url)
        self.item = it
        self.player = AVPlayer(playerItem: it)
        super.init(nibName: nil, bundle: nil)
        self.titleLabel.text = title
        self.modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }
    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()
        bindObservers()
        player.play()
        spinner.startAnimating()
        scheduleAutoHide()
    }

    deinit {
        if let t = timeObserver {
            player.removeTimeObserver(t)
        }
        statusObs?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - 界面

    private func buildUI() {
        stage.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stage)
        stage.playerLayer.player = player
        stage.playerLayer.videoGravity = .resizeAspect

        topGrad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topGrad)
        bottomGrad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomGrad)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor(white: 1, alpha: 0.14)
        closeButton.layer.cornerRadius = 16
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(closeButton)

        titleLabel.font = Theme.font(14.5, .semibold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(titleLabel)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        currentLabel.text = "00:00"
        durationLabel.text = "--:--"
        for lab in [currentLabel, durationLabel] {
            lab.font = Theme.numFont(11, .medium)
            lab.textColor = UIColor(white: 1, alpha: 0.78)
            lab.textAlignment = .center
        }

        slider.minimumTrackTintColor = Theme.accent
        slider.maximumTrackTintColor = UIColor(white: 1, alpha: 0.22)
        slider.thumbTintColor = .white
        slider.addTarget(self, action: #selector(sliderDown), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        playButton.tintColor = .white
        playButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playButton.addTarget(self, action: #selector(togglePlay), for: .touchUpInside)

        speedButton.setTitle("倍速", for: .normal)
        speedButton.setTitleColor(.white, for: .normal)
        speedButton.titleLabel?.font = Theme.font(12, .semibold)
        speedButton.backgroundColor = UIColor(white: 1, alpha: 0.14)
        speedButton.layer.cornerRadius = 14
        speedButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        speedButton.addTarget(self, action: #selector(cycleSpeed), for: .touchUpInside)

        nextButton.setTitle("下一集", for: .normal)
        nextButton.setTitleColor(.white, for: .normal)
        nextButton.titleLabel?.font = Theme.font(12, .semibold)
        nextButton.backgroundColor = UIColor(white: 1, alpha: 0.14)
        nextButton.layer.cornerRadius = 14
        nextButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        nextButton.addTarget(self, action: #selector(tapNext), for: .touchUpInside)
        nextButton.isHidden = true

        let row1 = UIStackView(arrangedSubviews: [currentLabel, slider, durationLabel])
        row1.axis = .horizontal
        row1.spacing = 8
        row1.alignment = .center

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row2 = UIStackView(arrangedSubviews: [playButton, speedButton, nextButton, spacer])
        row2.axis = .horizontal
        row2.spacing = 10
        row2.alignment = .center

        let col = UIStackView(arrangedSubviews: [row1, row2])
        col.axis = .vertical
        col.spacing = 12
        col.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(col)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        errorLabel.font = Theme.font(13)
        errorLabel.textColor = UIColor(white: 1, alpha: 0.85)
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorLabel)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stage.topAnchor.constraint(equalTo: view.topAnchor),
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            topGrad.topAnchor.constraint(equalTo: view.topAnchor),
            topGrad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topGrad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topGrad.heightAnchor.constraint(equalToConstant: 150),

            bottomGrad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomGrad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomGrad.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomGrad.heightAnchor.constraint(equalToConstant: 190),

            topBar.topAnchor.constraint(equalTo: g.topAnchor, constant: 4),
            topBar.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 12),
            topBar.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            topBar.heightAnchor.constraint(equalToConstant: 40),

            closeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 32),
            closeButton.heightAnchor.constraint(equalToConstant: 32),

            titleLabel.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 14),
            bottomBar.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -14),
            bottomBar.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -8),
            bottomBar.heightAnchor.constraint(equalToConstant: 92),

            col.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            col.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            col.topAnchor.constraint(equalTo: bottomBar.topAnchor),
            col.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor),

            currentLabel.widthAnchor.constraint(equalToConstant: 46),
            durationLabel.widthAnchor.constraint(equalToConstant: 46),

            playButton.widthAnchor.constraint(equalToConstant: 34),
            playButton.heightAnchor.constraint(equalToConstant: 34),
            speedButton.heightAnchor.constraint(equalToConstant: 28),
            nextButton.heightAnchor.constraint(equalToConstant: 28),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            errorLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -80)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(onTapStage))
        stage.addGestureRecognizer(tap)
    }

    // MARK: - 播放状态

    private func bindObservers() {
        statusObs?.invalidate()
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard let self = self else { return }
            switch it.status {
            case .readyToPlay:
                self.spinner.stopAnimating()
                self.errorLabel.isHidden = true
                if self.wantPlaying { self.player.play() }
                self.updateDuration()
            case .failed:
                self.spinner.stopAnimating()
                self.showError(it.error?.localizedDescription ?? "播放失败")
            default:
                break
            }
        }

        if timeObserver == nil {
            let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
            timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] t in
                self?.tick(t)
            }
        }

        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onEnded(_:)),
                                               name: .AVPlayerItemDidPlayToEndTime,
                                               object: item)
    }

    private func tick(_ t: CMTime) {
        let sec = t.seconds
        if !isScrubbing {
            let dur = item.duration.seconds
            if dur.isFinite && dur > 0 {
                slider.maximumValue = Float(dur)
                slider.value = Float(sec)
                durationLabel.text = PlayerViewController.format(dur)
            }
            if sec.isFinite { currentLabel.text = PlayerViewController.format(sec) }
        }
        updatePlayIcon()

        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            spinner.startAnimating()
        } else if player.timeControlStatus == .playing {
            spinner.stopAnimating()
        }
    }

    private func updateDuration() {
        let dur = item.duration.seconds
        if dur.isFinite && dur > 0 {
            slider.maximumValue = Float(dur)
            durationLabel.text = PlayerViewController.format(dur)
        }
    }

    private func updatePlayIcon() {
        let playing = player.rate > 0
        playButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill"), for: .normal)
    }

    private func showError(_ msg: String) {
        errorLabel.text = "播放失败：\n\(msg)"
        errorLabel.isHidden = false
        showControls(autoHide: false)
    }

    // MARK: - 操作

    @objc private func close() {
        player.pause()
        dismiss(animated: true, completion: nil)
    }

    @objc private func togglePlay() {
        if player.rate > 0 {
            wantPlaying = false
            player.pause()
        } else {
            let dur = item.duration.seconds
            let cur = player.currentTime().seconds
            if dur.isFinite && cur >= dur - 0.4 {
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            wantPlaying = true
            player.rate = speeds[speedIndex]
        }
        updatePlayIcon()
        scheduleAutoHide()
    }

    @objc private func sliderDown() {
        isScrubbing = true
        hideWork?.cancel()
    }

    @objc private func sliderChanged() {
        currentLabel.text = PlayerViewController.format(Double(slider.value))
    }

    @objc private func sliderUp() {
        isScrubbing = false
        let target = CMTime(seconds: Double(slider.value), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        if wantPlaying { player.rate = speeds[speedIndex] }
        scheduleAutoHide()
    }

    @objc private func cycleSpeed() {
        speedIndex = (speedIndex + 1) % speeds.count
        let s = speeds[speedIndex]
        speedButton.setTitle(s == 1.0 ? "倍速" : String(format: "%gx", s), for: .normal)
        if player.rate > 0 { player.rate = s }
        scheduleAutoHide()
    }

    @objc private func tapNext() {
        onNext?()
    }

    @objc private func onEnded(_ note: Notification) {
        wantPlaying = false
        updatePlayIcon()
        showControls(autoHide: false)
        if onNext != nil {
            nextButton.isHidden = false
        }
    }

    @objc private func onTapStage() {
        if bottomBar.alpha > 0.5 {
            hideControls()
        } else {
            showControls()
        }
    }

    // MARK: - 控制层显隐

    private func showControls(autoHide: Bool = true) {
        UIView.animate(withDuration: 0.2) {
            self.topBar.alpha = 1
            self.bottomBar.alpha = 1
            self.topGrad.alpha = 1
            self.bottomGrad.alpha = 1
        }
        hideWork?.cancel()
        guard autoHide else { return }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hideControls()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
    }

    private func hideControls() {
        guard !isScrubbing, errorLabel.isHidden else { return }
        UIView.animate(withDuration: 0.25) {
            self.topBar.alpha = 0
            self.bottomBar.alpha = 0
            self.topGrad.alpha = 0
            self.bottomGrad.alpha = 0
        }
    }

    // MARK: - 换集

    func replace(url: URL, title: String) {
        let newItem = AVPlayerItem(url: url)
        item = newItem
        player.replaceCurrentItem(with: newItem)
        titleLabel.text = title
        slider.value = 0
        slider.maximumValue = 1
        currentLabel.text = "00:00"
        durationLabel.text = "--:--"
        errorLabel.isHidden = true
        nextButton.isHidden = true
        wantPlaying = true
        bindObservers()
        player.rate = speeds[speedIndex]
        spinner.startAnimating()
        showControls()
        updatePlayIcon()
    }

    func setNextEnabled(_ enabled: Bool) {
        onNext = enabled ? onNext : nil
        nextButton.isHidden = !enabled
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let s = Int(seconds.rounded())
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
