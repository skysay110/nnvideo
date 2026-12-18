import UIKit

/// 屏幕方向控制（最低 iOS 26，直接用 scene 的几何更新）
enum AppOrientation {

    /// 全局方向策略：AppDelegate / 容器控制器据此声明支持的方向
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

/// 全屏播放容器：接管播放器视图、横屏、右上角常驻关闭按钮
/// 进出都用「从内嵌视频那块区域放大 / 收缩回去」的动画，而不是整页淡入淡出
final class PlayerFullscreenController: UIViewController {

    private let player: PlayerViewController
    private let closeBtn = UIButton(type: .system)
    private let hint = UILabel()
    private var playerCons: [NSLayoutConstraint] = []

    var onClose: ((PlayerViewController) -> Void)?
    /// 内嵌视频在窗口里的矩形，放大动画的起点
    var startFrame: CGRect = .zero
    /// 系统拒绝转屏时，自己把画面转 90°
    private var fakeRotated = false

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
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { return .landscapeRight }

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

    /// 把播放器从内嵌矩形拉到全屏；动画结束后再转横屏
    func zoomIn() {
        view.layoutIfNeeded()
        guard startFrame.width > 1, startFrame.height > 1 else {
            closeBtn.alpha = 1
            AppOrientation.lock(.landscape)
            return
        }
        NSLayoutConstraint.deactivate(playerCons)
        player.view.translatesAutoresizingMaskIntoConstraints = true
        player.view.frame = startFrame
        player.view.layer.cornerRadius = 10
        player.view.layer.cornerCurve = .continuous
        player.view.clipsToBounds = true
        view.backgroundColor = UIColor.black.withAlphaComponent(0)

        UIView.animate(withDuration: 0.34, delay: 0,
                       usingSpringWithDamping: 0.9, initialSpringVelocity: 0.25,
                       options: [.curveEaseOut]) {
            self.view.backgroundColor = .black
            self.player.view.frame = self.view.bounds
            self.player.view.layer.cornerRadius = 0
        } completion: { _ in
            self.player.view.clipsToBounds = false
            self.restorePlayerCons()
            UIView.animate(withDuration: 0.18) {
                self.closeBtn.alpha = 1
            }
            self.rotateToLandscape()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                UIView.animate(withDuration: 0.3) { self?.hint.alpha = 1 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                    UIView.animate(withDuration: 0.3) { self?.hint.alpha = 0 }
                }
            }
        }
    }

    /// 先请求系统横屏；系统没转就自己把画面转过来，保证一定横着看
    private func rotateToLandscape() {
        AppOrientation.lock(.landscape)
        for delay in [0.2, 0.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, !self.isLandscape else { return }
                AppOrientation.lock(.landscape)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self = self, !self.isLandscape else { return }
            self.applyFakeLandscape()
        }
    }

    private var isLandscape: Bool {
        view.window?.windowScene?.interfaceOrientation.isLandscape ?? false
    }

    /// 系统不让转时，把播放器按横屏尺寸摆好再旋转 90°
    private func applyFakeLandscape() {
        guard let window = view.window, !fakeRotated else { return }
        fakeRotated = true
        Log.write("rotate: 系统未转屏，改用画面旋转")
        NSLayoutConstraint.deactivate(playerCons)
        player.view.translatesAutoresizingMaskIntoConstraints = true
        player.view.transform = .identity
        let size = window.bounds.size
        player.view.bounds = CGRect(x: 0, y: 0, width: size.height, height: size.width)
        player.view.center = CGPoint(x: size.width / 2, y: size.height / 2)
        player.view.transform = CGAffineTransform(rotationAngle: .pi / 2)
    }

    private func restorePlayerCons() {
        player.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate(playerCons)
        view.setNeedsLayout()
    }

    // MARK: 收缩退出

    /// 收回到目标矩形后回调（由详情页负责 remove / dismiss / 重新嵌回）
    func zoomOut(to target: CGRect, done: @escaping () -> Void) {
        view.layoutIfNeeded()
        if fakeRotated {
            fakeRotated = false
            player.view.transform = .identity
            player.view.bounds = CGRect(origin: .zero, size: view.bounds.size)
            player.view.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        }
        NSLayoutConstraint.deactivate(playerCons)
        player.view.translatesAutoresizingMaskIntoConstraints = true
        player.view.frame = view.bounds
        player.view.layer.cornerRadius = 0
        player.view.clipsToBounds = true

        UIView.animate(withDuration: 0.1) {
            self.closeBtn.alpha = 0
            self.hint.alpha = 0
        }

        UIView.animate(withDuration: 0.3, delay: 0,
                       usingSpringWithDamping: 0.95, initialSpringVelocity: 0.2,
                       options: [.curveEaseInOut]) {
            self.view.backgroundColor = UIColor.black.withAlphaComponent(0)
            self.player.view.frame = target
            self.player.view.layer.cornerRadius = 10
        } completion: { _ in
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
