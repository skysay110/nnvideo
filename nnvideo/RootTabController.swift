import UIKit

/// 根容器：首页 / 榜单 / 历史 + 悬浮液态玻璃 TabBar
/// 交互按系统 TabBar 做：按住不放可以横向划动，胶囊跟着手指走，松手即选中切换
final class RootTabController: UIViewController {

    private var navs: [UINavigationController] = []
    private let tabGlass = GlassView(tone: .regular, radius: 32)
    private let capsule = TabCapsule()
    private var items: [TabItem] = []
    private var capsuleCenters: [NSLayoutConstraint] = []
    private var activeCenter: NSLayoutConstraint?
    private var current = 0
    private var preview = 0
    private var capsuleIndex = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildChildren()
        buildTabBar()
    }

    override var childForStatusBarStyle: UIViewController? {
        return navs.indices.contains(current) ? navs[current] : nil
    }

    private func buildChildren() {
        let controllers: [UIViewController] = [MainViewController(), RankViewController(), HistoryViewController()]
        for (i, vc) in controllers.enumerated() {
            let nav = UINavigationController(rootViewController: vc)
            nav.setNavigationBarHidden(true, animated: false)
            // 隐藏导航栏后系统默认会关掉边缘返回手势，这里手动打开
            nav.interactivePopGestureRecognizer?.isEnabled = true
            nav.interactivePopGestureRecognizer?.delegate = self
            nav.view.backgroundColor = Theme.bg
            addChild(nav)
            view.addSubview(nav.view)
            nav.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                nav.view.topAnchor.constraint(equalTo: view.topAnchor),
                nav.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                nav.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                nav.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            nav.didMove(toParent: self)
            nav.view.isHidden = (i != 0)
            navs.append(nav)
        }
    }

    private func buildTabBar() {
        tabGlass.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabGlass)

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        tabGlass.content.addSubview(row)

        let configs: [(String, String)] = [("house.fill", "首页"),
                                           ("chart.bar.fill", "榜单"),
                                           ("clock.arrow.circlepath", "历史")]
        for cfg in configs {
            let item = TabItem(icon: cfg.0, title: cfg.1)
            row.addArrangedSubview(item)
            items.append(item)
        }

        // 滑块胶囊：放在行下面，随手指横向滑动
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.isUserInteractionEnabled = false
        tabGlass.content.insertSubview(capsule, belowSubview: row)

        NSLayoutConstraint.activate([
            tabGlass.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 26),
            tabGlass.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -26),
            tabGlass.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            tabGlass.heightAnchor.constraint(equalToConstant: 62),

            row.topAnchor.constraint(equalTo: tabGlass.content.topAnchor),
            row.leadingAnchor.constraint(equalTo: tabGlass.content.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: tabGlass.content.trailingAnchor, constant: -6),
            row.bottomAnchor.constraint(equalTo: tabGlass.content.bottomAnchor),

            capsule.centerYAnchor.constraint(equalTo: tabGlass.content.centerYAnchor),
            capsule.heightAnchor.constraint(equalToConstant: 50),
            capsule.widthAnchor.constraint(equalTo: items[0].widthAnchor, constant: -12)
        ])

        for item in items {
            item.tag = capsuleCenters.count
            capsuleCenters.append(capsule.centerXAnchor.constraint(equalTo: item.centerXAnchor))
        }
        activeCenter = capsuleCenters[0]
        activeCenter?.isActive = true

        items.first?.isSelected = true
        capsule.setHighlighted(true, animated: false)

        // 整条栏都能按、都能划
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleScrub(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        tabGlass.content.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tabGlass.content.addGestureRecognizer(tap)
    }

    // MARK: - 按住滑动 / 点按

    @objc private func handleScrub(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: tabGlass.content)
        switch g.state {
        case .began:
            preview = index(at: p)
            capsule.grow(true)
            items.forEach { $0.isSelected = ($0.tag == preview) }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()

        case .changed:
            let idx = index(at: p)
            guard idx != preview else { return }
            preview = idx
            items.forEach { $0.isSelected = ($0.tag == idx) }
            moveCapsule(to: idx, animated: true, quick: true)
            UISelectionFeedbackGenerator().selectionChanged()

        case .ended:
            capsule.grow(false)
            commit(preview, fromTap: false)

        case .cancelled, .failed:
            capsule.grow(false)
            preview = current
            items.forEach { $0.isSelected = ($0.tag == current) }
            moveCapsule(to: current, animated: true)

        default:
            break
        }
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        let idx = index(at: g.location(in: tabGlass.content))
        capsule.grow(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            self?.capsule.grow(false)
        }
        commit(idx, fromTap: true)
    }

    private func index(at point: CGPoint) -> Int {
        for (i, item) in items.enumerated() {
            let f = item.convert(item.bounds, to: tabGlass.content)
            if point.x < f.maxX { return i }
        }
        return max(0, items.count - 1)
    }

    private func commit(_ idx: Int, fromTap: Bool) {
        preview = idx
        items.forEach { $0.isSelected = ($0.tag == idx) }
        moveCapsule(to: idx, animated: true)
        if items.indices.contains(idx) { items[idx].bounceIcon() }

        guard idx != current, navs.indices.contains(idx) else {
            // 再点一次当前 Tab：有二级页面就回根页，否则列表回到顶部
            if fromTap, navs.indices.contains(idx) {
                let nav = navs[idx]
                if nav.viewControllers.count > 1 {
                    nav.popToRootViewController(animated: true)
                } else {
                    NotificationCenter.default.post(name: .nnScrollToTop, object: nil)
                }
            }
            return
        }
        let from: UIView = navs[current].view
        let to: UIView = navs[idx].view
        to.isHidden = false
        to.alpha = 0
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            to.alpha = 1
            from.alpha = 0
        } completion: { _ in
            from.isHidden = true
            from.alpha = 1
        }
        current = idx
        setNeedsStatusBarAppearanceUpdate()
    }

    private func moveCapsule(to index: Int, animated: Bool, quick: Bool = false) {
        guard capsuleCenters.indices.contains(index) else { return }
        let target = capsuleCenters[index]
        guard target !== activeCenter else { return }
        activeCenter?.isActive = false
        target.isActive = true
        activeCenter = target

        // 像时钟 App 那样：移动时沿方向先拉长一点，再收回来
        capsule.stretch(index >= capsuleIndex ? 1 : -1)
        capsuleIndex = index

        guard animated else {
            tabGlass.content.layoutIfNeeded()
            return
        }
        let duration = quick ? 0.18 : 0.44
        let damping: CGFloat = quick ? 0.9 : 0.74
        UIView.animate(withDuration: duration, delay: 0,
                       usingSpringWithDamping: damping, initialSpringVelocity: quick ? 0.2 : 0.8,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.tabGlass.content.layoutIfNeeded()
        }
    }
}

/// 边缘滑动返回：只在有二级页面时允许，并允许和页面内的滚动视图同时识别
extension RootTabController: UIGestureRecognizerDelegate {

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        for nav in navs where nav.interactivePopGestureRecognizer === g {
            return nav.viewControllers.count > 1
        }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // 只允许边缘返回手势和系统级手势并行，避免与页面内横滑列表互相拖拽
        return false
    }
}

/// 选中项下面那块会滑动的玻璃胶囊
private final class TabCapsule: UIView {

    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
    private let sheen = CAGradientLayer()
    private let glow = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.cornerRadius = 25
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.borderWidth = 0.9
        layer.borderColor = UIColor(white: 1, alpha: 0.34).cgColor

        blur.isUserInteractionEnabled = false
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)

        sheen.colors = [UIColor(white: 1, alpha: 0.26).cgColor,
                        UIColor(white: 1, alpha: 0.02).cgColor]
        sheen.startPoint = CGPoint(x: 0.5, y: 0)
        sheen.endPoint = CGPoint(x: 0.5, y: 1)
        layer.addSublayer(sheen)

        glow.type = .radial
        glow.colors = [UIColor(red: 1.0, green: 0.28, blue: 0.48, alpha: 0.22).cgColor,
                       UIColor(red: 1.0, green: 0.28, blue: 0.48, alpha: 0).cgColor]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1.1, y: 1.1)
        layer.addSublayer(glow)

        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheen.frame = bounds
        glow.frame = bounds
        CATransaction.commit()
    }

    func setHighlighted(_ on: Bool, animated: Bool) {
        if !animated {
            alpha = on ? 1 : 0
            return
        }
        UIView.animate(withDuration: 0.26) { self.alpha = on ? 1 : 0 }
    }

    /// 手指按上去：玻璃鼓起来；松手：弹性回落
    func grow(_ on: Bool) {
        UIView.animate(withDuration: on ? 0.18 : 0.42,
                       delay: 0,
                       usingSpringWithDamping: on ? 0.68 : 0.5,
                       initialSpringVelocity: on ? 0.4 : 0.9,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = on ? CGAffineTransform(scaleX: 1.06, y: 1.10) : .identity
        }
    }

    /// 液态拉伸：沿移动方向拉长再收拢（时钟 App 那种果冻感）
    /// 用 additive 动画叠加，不会和按下时的缩放冲突
    func stretch(_ dir: CGFloat) {
        let x = CAKeyframeAnimation(keyPath: "transform.scale.x")
        x.isAdditive = true
        x.values = [0, 0.18, 0]
        x.keyTimes = [0, 0.42, 1]
        x.duration = 0.38
        x.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let y = CAKeyframeAnimation(keyPath: "transform.scale.y")
        y.isAdditive = true
        y.values = [0, -0.07, 0]
        y.keyTimes = [0, 0.42, 1]
        y.duration = 0.38
        y.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let shift = CABasicAnimation(keyPath: "transform.translation.x")
        shift.isAdditive = true
        shift.fromValue = -7 * dir
        shift.toValue = 0
        shift.duration = 0.34
        shift.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(x, forKey: "liquidStretchX")
        layer.add(y, forKey: "liquidStretchY")
        layer.add(shift, forKey: "liquidShift")
    }
}

/// 底部一个 Tab：图标 + 文字（单纯显示，触摸由整条 TabBar 统一处理）
private final class TabItem: UIControl {

    private let icon = UIImageView()
    private let label = UILabel()

    override var isSelected: Bool {
        didSet { update() }
    }

    init(icon symbol: String, title: String) {
        super.init(frame: .zero)

        icon.image = UIImage(systemName: symbol)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)

        label.text = title
        label.font = Theme.font(10, .medium)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            icon.widthAnchor.constraint(equalToConstant: 21),
            icon.heightAnchor.constraint(equalToConstant: 21),

            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 3),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2)
        ])

        update()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func update() {
        if isSelected {
            icon.tintColor = .white
            label.textColor = .white
            label.font = Theme.font(10, .semibold)
        } else {
            icon.tintColor = UIColor(white: 1, alpha: 0.52)
            label.textColor = UIColor(white: 1, alpha: 0.52)
            label.font = Theme.font(10, .medium)
        }
    }

    /// 选中瞬间图标弹一下
    func bounceIcon() {
        UIView.animate(withDuration: 0.12) {
            self.icon.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
        } completion: { _ in
            UIView.animate(withDuration: 0.36, delay: 0,
                           usingSpringWithDamping: 0.5, initialSpringVelocity: 0.7,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.icon.transform = .identity
            }
        }
    }
}
