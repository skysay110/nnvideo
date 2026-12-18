import UIKit

/// 屏幕方向控制（iOS 16+ 用 requestGeometryUpdate，旧系统回退）
enum AppOrientation {

    /// 全局方向策略：容器控制器据此声明支持的方向
    static var forced: UIInterfaceOrientationMask?

    static var current: UIInterfaceOrientationMask { forced ?? .portrait }

    static func lock(_ mask: UIInterfaceOrientationMask) {
        forced = mask
        if #available(iOS 16.0, *) {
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
        } else {
            let value: Int
            switch mask {
            case .landscape: value = UIInterfaceOrientation.landscapeRight.rawValue
            case .portraitUpsideDown: value = UIInterfaceOrientation.portraitUpsideDown.rawValue
            default: value = UIInterfaceOrientation.portrait.rawValue
            }
            UIDevice.current.setValue(value, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

/// 让整条控制器链重新询问支持方向（含 tab/nav/模态）
private func refreshStack(_ vc: UIViewController) {
    if #available(iOS 16.0, *) {
        vc.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
    for child in vc.children { refreshStack(child) }
    if let presented = vc.presentedViewController { refreshStack(presented) }
}

/// 全屏播放容器：接管播放器视图、强制横屏、右上角常驻关闭按钮
final class PlayerFullscreenController: UIViewController {

    private let player: PlayerViewController
    private let closeBtn = UIButton(type: .system)
    private let hint = UILabel()

    var onClose: ((PlayerViewController) -> Void)?

    init(player: PlayerViewController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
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
        NSLayoutConstraint.activate([
            player.view.topAnchor.constraint(equalTo: view.topAnchor),
            player.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            player.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            player.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        player.didMove(toParent: self)
        player.applyMode()

        closeBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.backgroundColor = UIColor(white: 0, alpha: 0.45)
        closeBtn.layer.cornerRadius = 20
        closeBtn.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeBtn)

        hint.text = "点右上角 ✕ 退出全屏"
        hint.font = Theme.font(10.5)
        hint.textColor = UIColor(white: 1, alpha: 0.45)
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

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            UIView.animate(withDuration: 0.3) { self?.hint.alpha = 0 }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        AppOrientation.lock(.landscape)
        view.setNeedsLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 布局完成后再说一次，iOS 16+ 的几何更新要求视图已在窗口里
        AppOrientation.lock(.landscape)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        AppOrientation.lock(.portrait)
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