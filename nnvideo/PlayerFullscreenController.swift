import UIKit

/// 方向策略（照你发的 OrientationVC + OrientationHost 的思路，改成 UIKit 版）：
/// 核心不是“命令系统转”，而是改“当前页面允许哪些方向”，再让 UIKit 重读一次；
/// 当前方向一旦不在允许列表里，系统就会真的把界面转过去。请求接口只作为第二步补刀。
enum AppOrientation {

    static var forced: UIInterfaceOrientationMask?
    /// 转屏过程显示到屏幕上的调试信息（定位完可删）
    static var reporter: ((String) -> Void)?
    private static var token = 0

    static var current: UIInterfaceOrientationMask { forced ?? .portrait }

    private static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    static func lock(_ mask: UIInterfaceOrientationMask) {
        forced = mask
        token += 1
        let myToken = token
        guard let scene = activeScene else {
            report("转屏失败：拿不到 window scene")
            return
        }
        let target = concrete(mask)
        report("请求\(mask.contains(.landscape) ? "横屏" : "竖屏") · 当前\(nowText(scene))")

        // 第 1 步：把所有页面允许的方向改成目标方向，并请系统重新读
        announce(scene)

        // 第 2 步：正式请求（iOS16 起唯一的转屏入口），转场期会被挡，重试三次
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 + Double(i) * 0.3) {
                guard myToken == token else { return }
                if matches(scene, target) { return }
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { err in
                    report("请求\(i)被拒：\(err.localizedDescription)")
                }
            }
        }

        // 第 3 步：1.3 秒还没转过去，重新申报一遍允许方向，再请求一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            guard myToken == token else { return }
            guard !matches(scene, target) else { return }
            report("系统没转，重新申报方向再请求")
            announce(scene)
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { err in
                report("补一次仍失败：\(err.localizedDescription)")
            }
        }
    }

    /// 让每一层页面重新上报 supportedInterfaceOrientations，并叫系统按新的允许方向重算
    private static func announce(_ scene: UIWindowScene) {
        for w in scene.windows {
            if let root = w.rootViewController { refreshStack(root) }
        }
        DispatchQueue.main.async {
            for w in scene.windows {
                if let root = w.rootViewController { refreshStack(root) }
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    private static func report(_ text: String) {
        Log.write(text)
        reporter?(text)
    }

    private static func nowText(_ scene: UIWindowScene) -> String {
        return isLandscapeNow(scene) ? "横" : "竖"
    }

    /// 把掩码收成系统能接受的具体方向
    private static func concrete(_ mask: UIInterfaceOrientationMask) -> UIInterfaceOrientationMask {
        if mask.contains(.landscape) { return .landscape }
        return .portrait
    }

    /// 只看真实窗口宽高：场景上报的方向会和实际画面不一致，不能信它
    private static func isLandscapeNow(_ scene: UIWindowScene) -> Bool {
        let win = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
        let w = win?.bounds.width ?? 0
        let h = win?.bounds.height ?? 0
        guard w > 0, h > 0 else { return false }
        return w > h
    }

    private static func matches(_ scene: UIWindowScene, _ mask: UIInterfaceOrientationMask) -> Bool {
        if mask.contains(.landscape) { return isLandscapeNow(scene) }
        return !isLandscapeNow(scene)
    }
}

private func refreshStack(_ vc: UIViewController) {
    vc.setNeedsUpdateOfSupportedInterfaceOrientations()
    for child in vc.children { refreshStack(child) }
    if let presented = vc.presentedViewController { refreshStack(presented) }
}

/// 全屏播放容器：接管播放器视图，左上角返回
/// 进入：先从视频框放大铺满，再请求系统横屏
/// 若手机开了方向锁定（系统不允许真转屏），自动改用整屏旋转兜底
final class PlayerFullscreenController: UIViewController {

    private let player: PlayerViewController
    private let stage = UIView()
    private let closeBtn = UIButton(type: .system)
    private let hint = UILabel()
    private let debugLabel = UILabel()
    private var lastReport = ""
    private var debugTimer: Timer?
    private var playerCons: [NSLayoutConstraint] = []
    /// 转场结束后才允许显示关闭按钮
    private var controlsReady = false
    /// 竖屏全屏时下滑退出用
    private var draggingDown = false

    var onClose: ((PlayerViewController) -> Void)?
    /// 内嵌视频在窗口里的矩形，放大动画的起点
    var startFrame: CGRect = .zero

    init(player: PlayerViewController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalPresentationCapturesStatusBarAppearance = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }
    // 跟着全局方向走（进全屏时会被设成 landscape），不要写死，否则系统无法转屏
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return AppOrientation.current }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        stage.frame = view.bounds
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stage)

        // 竖屏全屏时，往下拖可以退出全屏（和 QQ 里的视频一样）
        let dragDown = UIPanGestureRecognizer(target: self, action: #selector(handleDragDown(_:)))
        dragDown.cancelsTouchesInView = false
        dragDown.maximumNumberOfTouches = 1
        view.addGestureRecognizer(dragDown)

        player.mode = .fullscreen
        if player.parent == nil { addChild(player) }
        player.view.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(player.view)
        playerCons = [
            player.view.topAnchor.constraint(equalTo: stage.topAnchor),
            player.view.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            player.view.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            player.view.bottomAnchor.constraint(equalTo: stage.bottomAnchor)
        ]
        NSLayoutConstraint.activate(playerCons)
        player.didMove(toParent: self)
        player.applyMode()
        // 关闭按钮跟着播放器控制层一起出现/消失
        player.onControlsVisibleChanged = { [weak self] visible in
            self?.updateCloseAlpha(visible)
        }

        closeBtn.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.backgroundColor = UIColor(white: 0, alpha: 0.45)
        closeBtn.layer.cornerRadius = 19
        closeBtn.alpha = 0
        closeBtn.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(closeBtn)

        debugLabel.font = Theme.font(9)
        debugLabel.textColor = UIColor(white: 1, alpha: 0.55)
        debugLabel.numberOfLines = 3
        debugLabel.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(debugLabel)
        AppOrientation.reporter = { [weak self] text in
            self?.lastReport = text
            self?.refreshDebug()
        }
        debugTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.refreshDebug()
        }

        hint.text = "点左上角返回退出全屏"
        hint.font = Theme.font(10.5)
        hint.textColor = UIColor(white: 1, alpha: 0.45)
        hint.alpha = 0
        hint.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(hint)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            closeBtn.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 14),
            closeBtn.widthAnchor.constraint(equalToConstant: 38),
            closeBtn.heightAnchor.constraint(equalToConstant: 38),

            hint.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            hint.topAnchor.constraint(equalTo: closeBtn.bottomAnchor, constant: 4),

            debugLabel.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 16),
            debugLabel.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -14),
            debugLabel.trailingAnchor.constraint(lessThanOrEqualTo: stage.trailingAnchor, constant: -16)
        ])
    }

    private func refreshDebug() {
        var text = "界面 \(Int(view.bounds.width))x\(Int(view.bounds.height))"
        if let o = view.window?.windowScene?.effectiveGeometry.interfaceOrientation {
            text += " · 场景\(o.isPortrait ? "竖" : "横")"
        } else {
            text += " · 无场景"
        }
        if !lastReport.isEmpty { text += "\n" + lastReport }
        debugLabel.text = text
    }

    // MARK: 放大进入

    /// 从内嵌视频那块矩形放大铺满
    func zoomIn() {
        view.layoutIfNeeded()
        let pv = player.view!
        guard startFrame.width > 1, startFrame.height > 1 else {
            enterLandscape()
            return
        }
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true
        pv.layer.cornerRadius = 10
        pv.layer.cornerCurve = .continuous
        pv.clipsToBounds = true
        pv.frame = startFrame
        view.backgroundColor = UIColor.black.withAlphaComponent(0)

        pv.alpha = 0.92
        UIView.animate(withDuration: 0.18, delay: 0,
                       options: [.curveEaseInOut]) {
            self.view.backgroundColor = .black
            pv.alpha = 1
            pv.frame = self.view.bounds
            pv.layer.cornerRadius = 0
        } completion: { _ in
            self.restorePlayerCons()
            pv.clipsToBounds = false
            self.enterLandscape()
        }
        // 竖屏片不转；横屏片在放大到一半时就请求转屏，两个动作同时进行
        if !player.isPortraitVideo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self = self, self.view.window != nil else { return }
                AppOrientation.lock(.landscape)
            }
        }
    }

    private func restorePlayerCons() {
        player.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate(playerCons)
        view.setNeedsLayout()
    }

    private func updateCloseAlpha(_ visible: Bool) {
        guard controlsReady else {
            closeBtn.alpha = 0
            return
        }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut]) {
            self.closeBtn.alpha = visible ? 1 : 0
        }
    }

    private func enterLandscape() {
        // 竖屏片（短剧、竖版视频）不进横屏，全屏就是竖着铺满
        if player.isPortraitVideo {
            controlsReady = true
            updateCloseAlpha(player.controlsVisibleForHost)
            return
        }
        AppOrientation.lock(.landscape)
        controlsReady = true
        updateCloseAlpha(player.controlsVisibleForHost)
        // 1.2 秒还没转过去就再要一次真转屏（不做假转）
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self else { return }
            if self.isStillPortrait() { AppOrientation.lock(.landscape) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.hint.alpha = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                UIView.animate(withDuration: 0.25) { self?.hint.alpha = 0 }
            }
        }
    }

    /// 只看真实布局，别信场景上报的方向（两者会不一致，导致重复旋转）
    private func isStillPortrait() -> Bool {
        return view.bounds.height >= view.bounds.width
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if draggingDown { return }
        stage.transform = .identity
        if stage.frame != view.bounds, !isRotating { stage.frame = view.bounds }
    }

    /// 下滑退出：只在竖屏全屏（竖屏片或竖着拿手机）时生效
    @objc private func handleDragDown(_ g: UIPanGestureRecognizer) {
        guard view.bounds.height >= view.bounds.width else { return }
        let t = g.translation(in: view)
        switch g.state {
        case .began:
            draggingDown = true
            controlsReady = false
        case .changed:
            let dy = max(0, t.y)
            let scale = max(0.84, 1 - dy / (view.bounds.height * 2.4))
            stage.transform = CGAffineTransform(translationX: 0, y: dy).scaledBy(x: scale, y: scale)
            view.backgroundColor = UIColor.black.withAlphaComponent(max(0.3, 1 - dy / 420))
        case .ended, .cancelled:
            draggingDown = false
            let dy = max(0, t.y)
            let vy = g.velocity(in: view).y
            if dy > 110 || vy > 900 {
                UIView.animate(withDuration: 0.2) {
                    self.stage.transform = CGAffineTransform(translationX: 0, y: self.view.bounds.height)
                    self.view.backgroundColor = .clear
                } completion: { _ in
                    self.onClose?(self.player)
                }
            } else {
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.86,
                               initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
                    self.stage.transform = .identity
                    self.view.backgroundColor = .black
                } completion: { _ in
                    self.controlsReady = true
                    self.updateCloseAlpha(self.player.controlsVisibleForHost)
                }
            }
        default:
            break
        }
    }

    // MARK: 跟着系统转场一起动

    private var isRotating = false

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        isRotating = true
        coordinator.animate(alongsideTransition: { _ in
            // 放大动画跑到一半就要转屏了：把视频改成跟随画布的约束，转屏过程中跟着一起长
            if self.player.view.superview === self.stage {
                self.player.view.layer.cornerRadius = 0
                self.restorePlayerCons()
            }
            self.stage.frame = CGRect(origin: .zero, size: size)
            self.view.layoutIfNeeded()
        }, completion: { _ in
            self.isRotating = false
            self.stage.frame = self.view.bounds
            if size.height >= size.width { self.finishExitIfNeeded() }
        })
    }

    /// 退全屏分两步：先转回竖屏（系统动画），转完再收缩回原位
    private var awaitingPortrait = false

    func prepareExit() {
        // 本来就是竖屏（竖屏片全屏）就不用等转场了
        if view.bounds.height >= view.bounds.width, !AppOrientation.current.contains(.landscape) {
            onRotatedToPortrait?()
            return
        }
        awaitingPortrait = true
        AppOrientation.lock(.portrait)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            self?.finishExitIfNeeded()
        }
    }

    private func finishExitIfNeeded() {
        guard awaitingPortrait else { return }
        awaitingPortrait = false
        onRotatedToPortrait?()
    }

    var onRotatedToPortrait: (() -> Void)?

    // MARK: 收缩退出

    /// 收回到目标矩形后回调（由详情页负责 remove / dismiss / 重新嵌回）
    /// 收缩到目标矩形（容器坐标），期间系统同时转回竖屏
    func animateShrink(to target: CGRect, done: @escaping () -> Void) {
        view.layoutIfNeeded()
        guard let pv = player.view else { done(); return }
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true
        let current = view.convert(pv.frame, from: pv.superview)
        pv.removeFromSuperview()
        view.addSubview(pv)
        pv.frame = current
        stage.transform = .identity
        pv.clipsToBounds = true
        controlsReady = false

        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut]) {
            pv.frame = target
            pv.layer.cornerRadius = 10
            self.view.backgroundColor = .clear
            self.closeBtn.alpha = 0
            self.hint.alpha = 0
            self.debugLabel.alpha = 0
        } completion: { _ in
            done()
        }
    }

    /// 立刻把播放器摘下来交还（不转屏、不收缩动画）
    @discardableResult
    func releasePlayer() -> PlayerViewController {
        let p = player
        NSLayoutConstraint.deactivate(playerCons)
        p.view.removeFromSuperview()
        if p.parent === self {
            p.willMove(toParent: nil)
            p.removeFromParent()
        }
        return p
    }

    /// 把视频瞬间摆到指定矩形（窗口坐标），不做动画
    func snapPlayer(to windowRect: CGRect) {
        guard let pv = player.view else { return }
        view.layoutIfNeeded()
        let inStage = stage.convert(windowRect, from: nil)
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true
        pv.frame = inStage
    }

    func zoomOut(to target: CGRect, done: @escaping () -> Void) {
        view.layoutIfNeeded()
        let pv = player.view!
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true

        pv.frame = view.bounds
        pv.layer.cornerRadius = 0
        pv.clipsToBounds = true
        controlsReady = false

        UIView.animate(withDuration: 0.1) {
            self.closeBtn.alpha = 0
            self.hint.alpha = 0
        }

        let shrink = {
            UIView.animate(withDuration: 0.3, delay: 0,
                           usingSpringWithDamping: 0.96, initialSpringVelocity: 0.2,
                           options: [.curveEaseInOut]) {
                self.view.backgroundColor = UIColor.black.withAlphaComponent(0)
                pv.frame = target
                pv.layer.cornerRadius = 10
            } completion: { _ in
                pv.transform = .identity
                done()
            }
        }

        shrink()
    }

    @objc private func closeTap() {
        onClose?(player)
    }

    func requestClose() {
        onClose?(player)
    }
}

/// 导航控制器：把方向决定权交给 AppOrientation（详情页竖屏、全屏播放横屏）
final class AppNavController: UINavigationController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return AppOrientation.current }
    override var shouldAutorotate: Bool { return true }
}
