import UIKit

/// 方向策略：平时跟着手机走；全屏播放时锁横屏，退出后放开
enum AppOrientation {

    static var forced: UIInterfaceOrientationMask?

    static var current: UIInterfaceOrientationMask { forced ?? .allButUpsideDown }

    private static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    static func lock(_ mask: UIInterfaceOrientationMask) {
        forced = mask
        guard let scene = activeScene else { return }
        for w in scene.windows {
            if let root = w.rootViewController { refreshStack(root) }
        }
        // 放到下一帧：先让 setNeedsUpdate 生效，系统的几何请求才会被接受
        DispatchQueue.main.async {
            let target = concrete(mask)
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { err in
                Log.write("rotate request failed: \(err)")
                legacyRotate(target, scene: scene)
            }
            // 0.5 秒后还没转过去就兜底强转（这条在真机上最稳）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let now = scene.effectiveGeometry.interfaceOrientation
                if now.isPortrait == target.contains(.portrait) { return }
                Log.write("rotate fallback from \(now.rawValue)")
                legacyRotate(target, scene: scene)
            }
        }
    }

    /// 把掩码收成系统能接受的具体方向（请求里给单个方向最可靠）
    private static func concrete(_ mask: UIInterfaceOrientationMask) -> UIInterfaceOrientationMask {
        if mask.contains(.landscape) {
            return UIDevice.current.orientation == .landscapeLeft ? .landscapeLeft : .landscapeRight
        }
        return .portrait
    }

    /// 兜底：直接改设备方向再请求一次旋转
    private static func legacyRotate(_ mask: UIInterfaceOrientationMask, scene: UIWindowScene) {
        let target: UIInterfaceOrientation
        if mask.contains(.landscape) {
            target = (UIDevice.current.orientation == .landscapeLeft) ? .landscapeLeft : .landscapeRight
        } else {
            target = .portrait
        }
        UIDevice.current.setValue(NSNumber(value: target.rawValue), forKey: "orientation")
        for w in scene.windows {
            if let root = w.rootViewController { refreshStack(root) }
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

private func refreshStack(_ vc: UIViewController) {
    vc.setNeedsUpdateOfSupportedInterfaceOrientations()
    for child in vc.children { refreshStack(child) }
    if let presented = vc.presentedViewController { refreshStack(presented) }
}

/// 全屏播放容器：接管播放器视图、右上角常驻关闭按钮
/// 进入：先放大到铺满，再请求系统横屏（系统自带转屏动画，就是过渡）
/// 万一系统拒绝转屏，兜底把画面自己转 90°
final class PlayerFullscreenController: UIViewController {

    private let player: PlayerViewController
    private let closeBtn = UIButton(type: .system)
    private let hint = UILabel()
    private var playerCons: [NSLayoutConstraint] = []
    /// 转场结束后才允许显示关闭按钮
    private var controlsReady = false


    var onClose: ((PlayerViewController) -> Void)?
    /// 内嵌视频在窗口里的矩形，放大动画的起点
    var startFrame: CGRect = .zero

    init(player: PlayerViewController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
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
        view.backgroundColor = .black

        player.mode = .fullscreen
        if player.parent == nil { addChild(player) }
        player.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(player.view)
        playerCons = [
            player.view.topAnchor.constraint(equalTo: view.topAnchor),
            player.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            player.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            player.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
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
        view.addSubview(closeBtn)

        hint.text = "点左上角返回退出全屏"
        hint.font = Theme.font(10.5)
        hint.textColor = UIColor(white: 1, alpha: 0.45)
        hint.alpha = 0
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            closeBtn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            closeBtn.widthAnchor.constraint(equalToConstant: 38),
            closeBtn.heightAnchor.constraint(equalToConstant: 38),

            hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hint.topAnchor.constraint(equalTo: closeBtn.bottomAnchor, constant: 4)
        ])
    }

    // MARK: 放大进入

    /// 从内嵌视频那块矩形放大铺满，同时立刻请求系统横屏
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

        UIView.animate(withDuration: 0.22, delay: 0,
                       options: [.curveEaseOut]) {
            self.view.backgroundColor = .black
            pv.frame = self.view.bounds
            pv.layer.cornerRadius = 0
        } completion: { _ in
            self.restorePlayerCons()
            pv.clipsToBounds = false
            self.enterLandscape()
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
        UIView.animate(withDuration: 0.22) { self.closeBtn.alpha = visible ? 1 : 0 }
    }

    /// 放大结束后锁横屏（系统自带转屏动画），关闭按钮随控制层显隐
    private func enterLandscape() {
        AppOrientation.lock(.landscape)
        controlsReady = true
        updateCloseAlpha(player.controlsVisibleForHost)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.hint.alpha = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                UIView.animate(withDuration: 0.25) { self?.hint.alpha = 0 }
            }
        }
    }

    // MARK: 收缩退出

    /// 收回到目标矩形后回调（由详情页负责 remove / dismiss / 重新嵌回）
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
