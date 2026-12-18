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
    // 窗口保持竖屏，横屏是靠画面旋转实现，避免系统转屏的等待和硬切
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return .portrait }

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

    /// 横屏画面对应的旋转角度（拨手机往左看；如果反了就改成 -.pi / 2）
    private static let landscapeAngle: CGFloat = .pi / 2

    /// 内嵌视频一边放大一边转到横屏，动画本身就是过渡，不依赖系统转屏
    func zoomIn() {
        view.layoutIfNeeded()
        guard startFrame.width > 1, startFrame.height > 1 else {
            closeBtn.alpha = 1
            return
        }
        NSLayoutConstraint.deactivate(playerCons)
        let pv = player.view!
        pv.translatesAutoresizingMaskIntoConstraints = true
        pv.transform = .identity
        pv.bounds = CGRect(origin: .zero, size: startFrame.size)
        pv.center = CGPoint(x: startFrame.midX, y: startFrame.midY)
        pv.layer.cornerRadius = 10
        pv.layer.cornerCurve = .continuous
        pv.clipsToBounds = true
        view.backgroundColor = UIColor.black.withAlphaComponent(0)

        let size = view.bounds.size
        let landscape = CGRect(x: 0, y: 0, width: size.height, height: size.width)
        UIView.animate(withDuration: 0.42, delay: 0,
                       usingSpringWithDamping: 0.94, initialSpringVelocity: 0.3,
                       options: [.curveEaseOut]) {
            self.view.backgroundColor = .black
            pv.bounds = landscape
            pv.center = CGPoint(x: size.width / 2, y: size.height / 2)
            pv.transform = CGAffineTransform(rotationAngle: Self.landscapeAngle)
            pv.layer.cornerRadius = 0
        } completion: { _ in
            UIView.animate(withDuration: 0.16) {
                self.closeBtn.alpha = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                UIView.animate(withDuration: 0.25) { self?.hint.alpha = 1 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    UIView.animate(withDuration: 0.25) { self?.hint.alpha = 0 }
                }
            }
        }
    }
    // MARK: 收缩退出

    /// 收回到目标矩形后回调（由详情页负责 remove / dismiss / 重新嵌回）
    func zoomOut(to target: CGRect, done: @escaping () -> Void) {
        view.layoutIfNeeded()
        NSLayoutConstraint.deactivate(playerCons)
        let pv = player.view!
        pv.translatesAutoresizingMaskIntoConstraints = true
        let size = view.bounds.size
        // 从横屏铺满的姿态开始，转回竖屏并缩回视频块
        pv.bounds = CGRect(x: 0, y: 0, width: size.height, height: size.width)
        pv.center = CGPoint(x: size.width / 2, y: size.height / 2)
        pv.transform = CGAffineTransform(rotationAngle: Self.landscapeAngle)
        pv.layer.cornerRadius = 0
        pv.clipsToBounds = true

        UIView.animate(withDuration: 0.1) {
            self.closeBtn.alpha = 0
            self.hint.alpha = 0
        }

        UIView.animate(withDuration: 0.34, delay: 0,
                       usingSpringWithDamping: 0.96, initialSpringVelocity: 0.2,
                       options: [.curveEaseInOut]) {
            self.view.backgroundColor = UIColor.black.withAlphaComponent(0)
            pv.bounds = CGRect(origin: .zero, size: target.size)
            pv.center = CGPoint(x: target.midX, y: target.midY)
            pv.transform = .identity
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
