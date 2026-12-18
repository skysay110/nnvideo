import UIKit

/// 屏幕方向控制：正常页面竖屏，全屏播放要横屏
enum AppOrientation {

    static var forced: UIInterfaceOrientationMask?

    static var current: UIInterfaceOrientationMask { forced ?? .portrait }

    static func lock(_ mask: UIInterfaceOrientationMask) {
        forced = mask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let scene = scene else { return }
        for w in scene.windows {
            guard let root = w.rootViewController else { continue }
            refreshStack(root)
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { err in
            Log.write("rotate fail \(err)")
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

/// 让整条控制器链重新询问支持方向（含 tab/nav/模态）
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
    private var fakeRotated = false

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

        closeBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.backgroundColor = UIColor(white: 0, alpha: 0.45)
        closeBtn.layer.cornerRadius = 20
        closeBtn.alpha = 0
        closeBtn.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeBtn)

        hint.text = "点右上角 ✕ 退出全屏"
        hint.font = Theme.font(10.5)
        hint.textColor = UIColor(white: 1, alpha: 0.45)
        hint.alpha = 0
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            closeBtn.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            closeBtn.widthAnchor.constraint(equalToConstant: 40),
            closeBtn.heightAnchor.constraint(equalToConstant: 40),

            hint.centerXAnchor.constraint(equalTo: closeBtn.centerXAnchor),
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

    /// 请求系统横屏；系统不转就自己把画面转过来
    private func enterLandscape() {
        AppOrientation.lock(.landscape)
        UIView.animate(withDuration: 0.16) { self.closeBtn.alpha = 1 }

        for delay in [0.25, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, !self.isLandscape else { return }
                AppOrientation.lock(.landscape)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak self] in
            guard let self = self, !self.isLandscape else { return }
            self.applyFakeLandscape()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.hint.alpha = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                UIView.animate(withDuration: 0.25) { self?.hint.alpha = 0 }
            }
        }
    }

    private var isLandscape: Bool {
        view.window?.windowScene?.interfaceOrientation.isLandscape ?? false
    }

    /// 兜底：系统实在不让转，就把播放器按横屏尺寸摆好再转 90°
    private func applyFakeLandscape() {
        guard let window = view.window, !fakeRotated else { return }
        fakeRotated = true
        Log.write("rotate: 系统未转屏，改用画面旋转")
        let pv = player.view!
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true
        pv.transform = .identity
        let size = window.bounds.size
        pv.bounds = CGRect(x: 0, y: 0, width: size.height, height: size.width)
        pv.center = CGPoint(x: size.width / 2, y: size.height / 2)
        UIView.animate(withDuration: 0.28) {
            pv.transform = CGAffineTransform(rotationAngle: .pi / 2)
        }
    }

    // MARK: 收缩退出

    /// 收回到目标矩形后回调（由详情页负责 remove / dismiss / 重新嵌回）
    func zoomOut(to target: CGRect, done: @escaping () -> Void) {
        view.layoutIfNeeded()
        let pv = player.view!
        NSLayoutConstraint.deactivate(playerCons)
        pv.translatesAutoresizingMaskIntoConstraints = true

        if fakeRotated {
            fakeRotated = false
            pv.transform = .identity
            pv.bounds = CGRect(origin: .zero, size: view.bounds.size)
            pv.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        } else {
            pv.frame = view.bounds
        }
        pv.layer.cornerRadius = 0
        pv.clipsToBounds = true
        AppOrientation.lock(.portrait)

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
