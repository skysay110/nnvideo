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
final class PlayerFullscreenController: UIViewController, UIGestureRecognizerDelegate {

    private let player: PlayerViewController
    private let stage = UIView()
    /// 全屏时铺在视频下面的黑底，下滑退出时淡出，露出详情页
    private let dim = UIView()
    private let closeBtn = UIButton(type: .system)
    private let hint = UILabel()
    private var playerCons: [NSLayoutConstraint] = []
    /// 转场结束后才允许显示关闭按钮
    private var controlsReady = false
    /// 竖屏全屏时下滑退出用
    private var draggingDown = false
    /// 是不是下滑退出的（这种情况画面已经淡出，不用再做收缩动画）
    private(set) var closedByDrag = false

    var onClose: ((PlayerViewController) -> Void)?
    /// 内嵌视频在窗口里的矩形，放大动画的起点
    var startFrame: CGRect = .zero

    init(player: PlayerViewController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
        // 用 overFullScreen，下滑退出时下面露出来的是播放页而不是黑屏
        modalPresentationStyle = .overFullScreen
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
        view.backgroundColor = .clear

        dim.backgroundColor = .black
        dim.frame = view.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dim)

        stage.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stage)
        NSLayoutConstraint.activate([
            stage.topAnchor.constraint(equalTo: view.topAnchor),
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stage.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // 竖屏全屏时，往下拖可以退出全屏（和 QQ 里的视频一样）
        let dragDown = UIPanGestureRecognizer(target: self, action: #selector(handleDragDown(_:)))
        dragDown.cancelsTouchesInView = false
        dragDown.maximumNumberOfTouches = 1
        dragDown.delegate = self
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
            hint.topAnchor.constraint(equalTo: closeBtn.bottomAnchor, constant: 4)
        ])

        // 第一帧就摆在内嵌视频那块位置上，避免弹出瞬间闪一下
        applyStartTransform()
    }

    // MARK: 放大进入

    /// 从内嵌视频那块矩形放大铺满
    func zoomIn() {
        view.layoutIfNeeded()
        let pv = player.view!
        exitRequested = false
        enterToken += 1
        let token = enterToken
        applyStartTransform()
        UIView.animate(withDuration: 0.24, delay: 0,
                       options: [.curveEaseInOut]) {
            self.stage.transform = .identity
            pv.layer.cornerRadius = 0
            self.dim.alpha = 1
        } completion: { _ in
            pv.clipsToBounds = false
            guard !self.exitRequested, self.enterToken == token else { return }
            self.enterLandscape()
        }
        // 竖屏片不转；横屏片一边放大一边转屏
        if !player.isPortraitVideo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                guard let self = self, self.view.window != nil,
                      !self.exitRequested, self.enterToken == token else { return }
                AppOrientation.lock(.landscape)
            }
        }
    }

    /// 起始状态：整块画布缩到内嵌视频那个矩形上（用 transform，转屏时不会跳帧）
    func applyStartTransform() {
        guard let pv = player.view else { return }
        let b = view.bounds
        guard b.width > 2, b.height > 2 else { return }
        startApplied = true
        guard startFrame.width > 2, startFrame.height > 2 else {
            stage.transform = .identity
            return
        }
        let scale = max(startFrame.width / b.width, startFrame.height / b.height)
        // 横屏片在放大途中就会转屏，带偏移会显得位置在飘；以画面中心缩放更稳
        let dx = player.isPortraitVideo ? startFrame.midX - b.midX : 0
        let dy = player.isPortraitVideo ? startFrame.midY - b.midY : 0
        stage.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        pv.layer.cornerRadius = 10
        pv.layer.cornerCurve = .continuous
        pv.clipsToBounds = true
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
        guard !exitRequested else { return }
        let token = enterToken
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
        // 1.2 秒还没转过去就再要一次真转屏；期间用户已经退出就一律作废
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self, !self.exitRequested, self.enterToken == token else { return }
            if self.isStillPortrait() { AppOrientation.lock(.landscape) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self = self, !self.exitRequested, self.enterToken == token else { return }
            UIView.animate(withDuration: 0.25) { self.hint.alpha = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, !self.exitRequested, self.enterToken == token else { return }
                UIView.animate(withDuration: 0.25) { self.hint.alpha = 0 }
            }
        }
    }

    /// 只看真实布局，别信场景上报的方向（两者会不一致，导致重复旋转）
    private func isStillPortrait() -> Bool {
        return view.bounds.height >= view.bounds.width
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 画布大小交给约束；第一帧尺寸到位时补上起始缩放，避免闪一下全屏
        if !startApplied { applyStartTransform() }
    }

    // MARK: 手势代理：竖向（上滑/下滑）退出给容器，纯横向留给播放器滑进度

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer else { return true }
        guard view.bounds.height >= view.bounds.width else { return false }
        let v = p.velocity(in: view)
        // 竖向占优才接管；略有横向分量也算，方便一边拖一边左右晃
        if abs(v.x) > abs(v.y) * 1.15 { return false }
        return true
    }

    func gestureRecognizer(_ a: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        // 和播放器内部的手势同时识别：各管各的方向
        return (a is UIPanGestureRecognizer) && (b is UIPanGestureRecognizer)
    }

    /// 上滑/下滑退出：只在竖屏全屏（竖屏片或竖着拿手机）时生效
    /// 拖拽时跟手：画面跟着手指走，并以手指落点为锚点按拖动距离缩小，
    /// 也就是手指按住的那块画面在缩小过程中始终留在手指下面
    @objc private func handleDragDown(_ g: UIPanGestureRecognizer) {
        guard view.bounds.height >= view.bounds.width else { return }
        let t = g.translation(in: view)
        switch g.state {
        case .began:
            draggingDown = true
            controlsReady = false
            dragPivot = g.location(in: view)
        case .changed:
            let h = max(1, view.bounds.height)
            let dy = max(-h * 0.6, min(h, t.y))
            // 按手指离起点的直线距离缩放：上下左右同权
            let dist = min(h, (t.x * t.x + dy * dy).squareRoot())
            let scale = max(0.3, 1 - dist / (h * 0.55))
            // 缩放锚点放在手指落点上，但幅度做限制：窗口只微微朝手指收，不会一下跑很远
            let c = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            let keep = 1 - scale
            var ax = dragPivot.x - c.x
            var ay = dragPivot.y - c.y
            let maxOff = min(view.bounds.width, view.bounds.height) * 0.18
            let alen = (ax * ax + ay * ay).squareRoot()
            if alen > maxOff, alen > 0.001 {
                ax = ax / alen * maxOff
                ay = ay / alen * maxOff
            }
            let tx = t.x + keep * ax
            let ty = dy + keep * ay
            stage.transform = CGAffineTransform(translationX: tx, y: ty)
                .scaledBy(x: scale, y: scale)
            // 跟着手指一起淡出，别到最后一下子消失
            stage.alpha = max(0.12, 1 - dist / (h * 0.85))
            self.dim.alpha = max(0, 1 - dist / (h * 0.6))
        case .ended, .cancelled:
            draggingDown = false
            let h = self.view.bounds.height
            let dy = t.y
            let vy = g.velocity(in: view).y
            let passed = abs(dy) > 90 || abs(vy) > 750
            if passed {
                // 往哪边甩就往哪边飞出去；保留松手时的缩放和横向位置
                let targetY = dy >= 0 ? h : -h
                let keep = max(0.3, self.stage.transform.a)
                let cur = self.stage.transform
                UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
                    self.stage.transform = CGAffineTransform(a: keep, b: 0, c: 0, d: keep,
                                                             tx: cur.tx, ty: targetY)
                    self.stage.alpha = 0
                    self.dim.alpha = 0
                } completion: { _ in
                    self.closedByDrag = true
                    self.onClose?(self.player)
                }
            } else {
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.86,
                               initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
                    self.stage.transform = .identity
                    self.stage.alpha = 1
                    self.dim.alpha = 1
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
    /// 起始缩放是否已经摆好
    private var startApplied = false
    /// 拖拽起点（手指落点），缩放围绕它进行
    private var dragPivot: CGPoint = .zero
    /// 已经点了退出：进入动画和转屏的延时任务全部作废
    private var exitRequested = false
    /// 进入流程代际，退出时 +1，旧任务的回调对新代际一律无效
    private var enterToken = 0

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        isRotating = true
        coordinator.animate(alongsideTransition: { _ in
            // 画布由约束铺满，转屏时只需要重新布局
            self.view.layoutIfNeeded()
        }, completion: { _ in
            self.isRotating = false
            if size.height >= size.width { self.finishExitIfNeeded() }
        })
    }

    /// 退全屏分两步：先转回竖屏（系统动画），转完再收缩回原位
    private var awaitingPortrait = false

    func prepareExit() {
        // 进入流程作废：放大完成回调、0.06/1.2 秒的转屏请求都不许再执行
        exitRequested = true
        enterToken += 1
        // 还在放大途中就点了返回：把画面停在稳定全屏状态，直接进入收缩
        stage.layer.removeAllAnimations()
        dim.layer.removeAllAnimations()
        closeBtn.layer.removeAllAnimations()
        stage.transform = .identity
        stage.alpha = 1
        stage.isHidden = false
        dim.alpha = 1

        // 已经是竖屏（竖屏片全屏 / 还没转过去就点了返回）就不用等转场，立刻收缩
        if view.bounds.height >= view.bounds.width {
            awaitingPortrait = false
            AppOrientation.lock(.portrait)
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
        stage.transform = .identity
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true
        // 就在画布里缩，不再把视频搬到别的父视图（搬家会黑一帧）
        let from = view.convert(pv.frame, from: pv.superview)
        pv.frame = stage.convert(from, from: view)
        pv.clipsToBounds = true
        controlsReady = false
        // 黑幕随收缩一起淡掉：下面详情页已经摆成最终样子，落地时正好接上
        let to = stage.convert(view.convert(target, from: nil), from: view)

        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseInOut]) {
            pv.frame = to
            pv.layer.cornerRadius = 10
            self.dim.alpha = 0
            self.closeBtn.alpha = 0
            self.hint.alpha = 0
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
                self.dim.alpha = 0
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

