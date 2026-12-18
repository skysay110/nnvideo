import UIKit

/// 根容器：首页 / 榜单 / 历史 + 悬浮液态玻璃 TabBar（选中胶囊会滑动过去）
final class RootTabController: UIViewController {

    private var navs: [UINavigationController] = []
    private let tabGlass = GlassView(tone: .regular, radius: 32)
    private let capsule = TabCapsule()
    private var items: [TabItem] = []
    private var capsuleCenters: [NSLayoutConstraint] = []
    private var activeCenter: NSLayoutConstraint?
    private var current = 0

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
        row.translatesAutoresizingMaskIntoConstraints = false
        tabGlass.content.addSubview(row)

        let configs: [(String, String)] = [("house.fill", "首页"),
                                           ("chart.bar.fill", "榜单"),
                                           ("clock.arrow.circlepath", "历史")]
        for (i, cfg) in configs.enumerated() {
            let item = TabItem(icon: cfg.0, title: cfg.1)
            item.tag = i
            item.addTarget(self, action: #selector(tabTap(_:)), for: .touchUpInside)
            item.onPress = { [weak self] down in
                self?.capsule.grow(down)
            }
            row.addArrangedSubview(item)
            items.append(item)
        }

        // 滑块胶囊：放在行下面，随选中项滑动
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
            capsuleCenters.append(capsule.centerXAnchor.constraint(equalTo: item.centerXAnchor))
        }
        activeCenter = capsuleCenters[0]
        activeCenter?.isActive = true

        items.first?.isSelected = true
        capsule.setHighlighted(true, animated: false)
    }

    @objc private func tabTap(_ sender: TabItem) {
        let index = sender.tag
        guard index != current, navs.indices.contains(index) else { return }

        // 切换内容（淡入，避免硬切）
        let from: UIView = navs[current].view
        let to: UIView = navs[index].view
        to.isHidden = false
        to.alpha = 0
        from.alpha = 1
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            to.alpha = 1
            from.alpha = 0
        } completion: { _ in
            from.isHidden = true
            from.alpha = 1
        }

        current = index
        for item in items {
            item.isSelected = (item.tag == index)
        }
        moveCapsule(to: index, animated: true)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func moveCapsule(to index: Int, animated: Bool) {
        guard capsuleCenters.indices.contains(index) else { return }
        let target = capsuleCenters[index]
        guard target !== activeCenter else { return }
        activeCenter?.isActive = false
        target.isActive = true
        activeCenter = target

        if animated {
            UIView.animate(withDuration: 0.46, delay: 0,
                           usingSpringWithDamping: 0.74, initialSpringVelocity: 0.85,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.tabGlass.content.layoutIfNeeded()
            }
            capsule.pop()
        } else {
            tabGlass.content.layoutIfNeeded()
        }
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
        alpha = 0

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

    /// 第一次出现时淡入，之后每次切换轻微回弹
    func setHighlighted(_ on: Bool, animated: Bool) {
        if !animated {
            alpha = on ? 1 : 0
            return
        }
        if on && alpha < 1 {
            UIView.animate(withDuration: 0.26) { self.alpha = 1 }
        }
    }

    func pop() {
        transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.5, delay: 0,
                       usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }

    /// 手指按在 Tab 上时，胶囊跟着鼓起来（松手回弹）
    func grow(_ on: Bool) {
        UIView.animate(withDuration: on ? 0.16 : 0.4,
                       delay: 0,
                       usingSpringWithDamping: on ? 0.7 : 0.5,
                       initialSpringVelocity: on ? 0.4 : 0.9,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = on ? CGAffineTransform(scaleX: 1.06, y: 1.08) : .identity
        }
    }
}

/// 底部一个 Tab：图标 + 文字（选中状态只改颜色，胶囊由容器统一绘制）
private final class TabItem: UIControl {

    private let icon = UIImageView()
    private let label = UILabel()
    private let symbolName: String
    var onPress: ((Bool) -> Void)?

    override var isSelected: Bool {
        didSet { update() }
    }

    init(icon symbol: String, title: String) {
        self.symbolName = symbol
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

        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func pressDown() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onPress?(true)
        UIView.animate(withDuration: 0.16, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 1.05, y: 1.05)
        }
    }

    @objc private func pressUp() {
        onPress?(false)
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 0.9,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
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
}
