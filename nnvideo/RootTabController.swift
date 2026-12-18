import UIKit

/// 根容器：首页 / 榜单 / 历史 + 悬浮液态玻璃 TabBar
final class RootTabController: UIViewController {

    private var navs: [UINavigationController] = []
    private let tabGlass = GlassView(tone: .regular, radius: 32)
    private var items: [TabItem] = []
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
            row.addArrangedSubview(item)
            items.append(item)
        }
        items.first?.isSelected = true

        NSLayoutConstraint.activate([
            tabGlass.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 26),
            tabGlass.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -26),
            tabGlass.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            tabGlass.heightAnchor.constraint(equalToConstant: 62),

            row.topAnchor.constraint(equalTo: tabGlass.content.topAnchor),
            row.leadingAnchor.constraint(equalTo: tabGlass.content.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: tabGlass.content.trailingAnchor, constant: -6),
            row.bottomAnchor.constraint(equalTo: tabGlass.content.bottomAnchor)
        ])
    }

    @objc private func tabTap(_ sender: TabItem) {
        let index = sender.tag
        guard index != current, navs.indices.contains(index) else { return }
        navs[current].view.isHidden = true
        navs[index].view.isHidden = false
        current = index
        for item in items {
            item.isSelected = (item.tag == index)
        }
        setNeedsStatusBarAppearanceUpdate()
    }
}

/// 底部一个 Tab：图标 + 文字 + 选中光斑
private final class TabItem: UIControl {

    private let pill = UIView()
    private let icon = UIImageView()
    private let label = UILabel()
    private let symbolName: String

    override var isSelected: Bool {
        didSet { update() }
    }

    init(icon symbol: String, title: String) {
        self.symbolName = symbol
        super.init(frame: .zero)

        pill.backgroundColor = .clear
        pill.layer.cornerRadius = 20
        pill.layer.cornerCurve = .continuous
        pill.isUserInteractionEnabled = false
        pill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pill)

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
            pill.centerXAnchor.constraint(equalTo: centerXAnchor),
            pill.centerYAnchor.constraint(equalTo: centerYAnchor),
            pill.widthAnchor.constraint(equalTo: widthAnchor, constant: -10),
            pill.heightAnchor.constraint(equalToConstant: 46),

            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 12),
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
            pill.backgroundColor = UIColor(red: 1.0, green: 0.20, blue: 0.40, alpha: 0.22)
            pill.layer.borderWidth = 0.8
            pill.layer.borderColor = UIColor(red: 1.0, green: 0.45, blue: 0.60, alpha: 0.45).cgColor
        } else {
            icon.tintColor = UIColor(white: 1, alpha: 0.55)
            label.textColor = UIColor(white: 1, alpha: 0.55)
            label.font = Theme.font(10, .medium)
            pill.backgroundColor = .clear
            pill.layer.borderWidth = 0
        }
    }
}
