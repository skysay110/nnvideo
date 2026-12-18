import UIKit

/// 「我」：账号信息 + 播放历史 + 常用功能
final class MineViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let avatar = UIView()
    private let avatarLabel = UILabel()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let historyRow = UIScrollView()
    private let historyStack = UIStackView()

    private let functions: [(String, String)] = [
        ("我的收藏", "star"),
        ("我的下载", "arrow.down.circle"),
        ("账号登录", "person.crop.circle"),
        ("分享APP", "person.badge.plus"),
        ("公告通知", "bell"),
        ("意见反馈", "ellipsis.bubble"),
        ("帮助中心", "headphones"),
        ("设置", "gearshape")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                              name: .nnScrollToTop, object: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadHistory()
        refreshAccount()
    }

    /// 账号态：登录后显示用户名，未登录显示提示
    private func refreshAccount() {
        if Session.isLoggedIn {
            nameLabel.text = Session.username ?? "已登录"
            subLabel.text = "已登录 · \(AppVersion.display)"
        } else {
            nameLabel.text = "牛牛视频用户"
            subLabel.text = "本地模式 · 未登录 · \(AppVersion.display)"
        }
    }

    @objc private func onScrollTop() {
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
    }

    private func build() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInset.bottom = 110
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // 顶部两个图标
        let topRow = UIView()
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let home = UIButton(type: .system)
        home.setImage(UIImage(systemName: "house"), for: .normal)
        home.tintColor = .white
        home.translatesAutoresizingMaskIntoConstraints = false
        home.addTarget(self, action: #selector(homeTap), for: .touchUpInside)
        topRow.addSubview(home)

        let qr = UIButton(type: .system)
        qr.setImage(UIImage(systemName: "qrcode"), for: .normal)
        qr.tintColor = .white
        qr.translatesAutoresizingMaskIntoConstraints = false
        qr.addTarget(self, action: #selector(shareTap), for: .touchUpInside)
        topRow.addSubview(qr)

        NSLayoutConstraint.activate([
            topRow.heightAnchor.constraint(equalToConstant: 40),
            home.leadingAnchor.constraint(equalTo: topRow.leadingAnchor, constant: 18),
            home.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            home.widthAnchor.constraint(equalToConstant: 34),
            home.heightAnchor.constraint(equalToConstant: 34),
            qr.trailingAnchor.constraint(equalTo: topRow.trailingAnchor, constant: -18),
            qr.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            qr.widthAnchor.constraint(equalToConstant: 34),
            qr.heightAnchor.constraint(equalToConstant: 34)
        ])
        stack.addArrangedSubview(topRow)
        stack.setCustomSpacing(6, after: topRow)

        // 头像
        avatar.backgroundColor = Theme.accent
        avatar.layer.cornerRadius = 44
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.text = "牛牛"
        avatarLabel.font = Theme.font(26, .heavy)
        avatarLabel.textColor = .white
        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatar.addSubview(avatarLabel)

        let avatarBox = UIView()
        avatarBox.translatesAutoresizingMaskIntoConstraints = false
        avatarBox.addSubview(avatar)
        NSLayoutConstraint.activate([
            avatarBox.heightAnchor.constraint(equalToConstant: 96),
            avatar.centerXAnchor.constraint(equalTo: avatarBox.centerXAnchor),
            avatar.centerYAnchor.constraint(equalTo: avatarBox.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 88),
            avatar.heightAnchor.constraint(equalToConstant: 88),
            avatarLabel.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            avatarLabel.centerYAnchor.constraint(equalTo: avatar.centerYAnchor)
        ])
        stack.addArrangedSubview(avatarBox)
        stack.setCustomSpacing(2, after: avatarBox)

        nameLabel.text = "牛牛视频用户"
        nameLabel.font = Theme.font(22, .bold)
        nameLabel.textColor = .white
        nameLabel.textAlignment = .center
        stack.addArrangedSubview(nameLabel)
        stack.setCustomSpacing(4, after: nameLabel)

        // 版本号放这儿，装完一眼就能看出是不是新版
        subLabel.text = "本地模式 · 未登录 · \(AppVersion.display)"
        subLabel.font = Theme.font(13)
        subLabel.textColor = UIColor(white: 1, alpha: 0.45)
        subLabel.textAlignment = .center
        stack.addArrangedSubview(subLabel)

        // 播放历史
        let hisCard = makeCard()
        let hisTitle = UILabel()
        hisTitle.text = "播放历史"
        hisTitle.font = Theme.font(19, .bold)
        hisTitle.textColor = .white
        hisTitle.translatesAutoresizingMaskIntoConstraints = false
        hisCard.addSubview(hisTitle)

        let more = UIButton(type: .system)
        more.setTitle("查看更多 >", for: .normal)
        more.setTitleColor(UIColor(white: 1, alpha: 0.5), for: .normal)
        more.titleLabel?.font = Theme.font(13)
        more.addTarget(self, action: #selector(openHistory), for: .touchUpInside)
        more.translatesAutoresizingMaskIntoConstraints = false
        hisCard.addSubview(more)

        historyRow.showsHorizontalScrollIndicator = false
        historyRow.translatesAutoresizingMaskIntoConstraints = false
        hisCard.addSubview(historyRow)

        historyStack.axis = .horizontal
        historyStack.spacing = 10
        historyStack.translatesAutoresizingMaskIntoConstraints = false
        historyRow.addSubview(historyStack)

        NSLayoutConstraint.activate([
            hisTitle.leadingAnchor.constraint(equalTo: hisCard.leadingAnchor, constant: 16),
            hisTitle.topAnchor.constraint(equalTo: hisCard.topAnchor, constant: 16),

            more.trailingAnchor.constraint(equalTo: hisCard.trailingAnchor, constant: -14),
            more.centerYAnchor.constraint(equalTo: hisTitle.centerYAnchor),

            historyRow.topAnchor.constraint(equalTo: hisTitle.bottomAnchor, constant: 12),
            historyRow.leadingAnchor.constraint(equalTo: hisCard.leadingAnchor),
            historyRow.trailingAnchor.constraint(equalTo: hisCard.trailingAnchor),
            historyRow.bottomAnchor.constraint(equalTo: hisCard.bottomAnchor, constant: -14),
            historyRow.heightAnchor.constraint(equalToConstant: 108),

            historyStack.leadingAnchor.constraint(equalTo: historyRow.contentLayoutGuide.leadingAnchor, constant: 16),
            historyStack.trailingAnchor.constraint(equalTo: historyRow.contentLayoutGuide.trailingAnchor, constant: -16),
            historyStack.topAnchor.constraint(equalTo: historyRow.contentLayoutGuide.topAnchor),
            historyStack.bottomAnchor.constraint(equalTo: historyRow.contentLayoutGuide.bottomAnchor),
            historyStack.heightAnchor.constraint(equalTo: historyRow.frameLayoutGuide.heightAnchor)
        ])
        stack.addArrangedSubview(hisCard)

        // 常用功能
        let fnCard = makeCard()
        let fnTitle = UILabel()
        fnTitle.text = "常用功能"
        fnTitle.font = Theme.font(19, .bold)
        fnTitle.textColor = .white
        fnTitle.translatesAutoresizingMaskIntoConstraints = false
        fnCard.addSubview(fnTitle)

        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 18
        grid.distribution = .fillEqually
        grid.translatesAutoresizingMaskIntoConstraints = false
        fnCard.addSubview(grid)

        for row in 0..<2 {
            let line = UIStackView()
            line.axis = .horizontal
            line.distribution = .fillEqually
            for col in 0..<4 {
                let idx = row * 4 + col
                line.addArrangedSubview(makeFunction(functions[idx]))
            }
            grid.addArrangedSubview(line)
        }

        NSLayoutConstraint.activate([
            fnTitle.leadingAnchor.constraint(equalTo: fnCard.leadingAnchor, constant: 16),
            fnTitle.topAnchor.constraint(equalTo: fnCard.topAnchor, constant: 16),

            grid.topAnchor.constraint(equalTo: fnTitle.bottomAnchor, constant: 18),
            grid.leadingAnchor.constraint(equalTo: fnCard.leadingAnchor, constant: 8),
            grid.trailingAnchor.constraint(equalTo: fnCard.trailingAnchor, constant: -8),
            grid.bottomAnchor.constraint(equalTo: fnCard.bottomAnchor, constant: -18)
        ])
        stack.addArrangedSubview(fnCard)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    private func makeCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(white: 1, alpha: 0.06)
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        return card
    }

    private func makeFunction(_ item: (String, String)) -> UIView {
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: item.1))
        icon.tintColor = UIColor(white: 1, alpha: 0.9)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(icon)

        let lab = UILabel()
        lab.text = item.0
        lab.font = Theme.font(12.5)
        lab.textColor = UIColor(white: 1, alpha: 0.85)
        lab.textAlignment = .center
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        let tap = UITapGestureRecognizer(target: self, action: #selector(functionTap(_:)))
        box.addGestureRecognizer(tap)
        box.tag = functions.firstIndex { $0.0 == item.0 } ?? 0

        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 66),
            icon.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            icon.topAnchor.constraint(equalTo: box.topAnchor, constant: 4),
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 26),
            lab.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            lab.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 9),
            lab.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor)
        ])
        return box
    }

    private func reloadHistory() {
        for v in historyStack.arrangedSubviews {
            historyStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let list = Array(HistoryStore.shared.all.prefix(6))
        if list.isEmpty {
            let lab = UILabel()
            lab.text = "还没有观看记录，去首页看看吧"
            lab.font = Theme.font(12.5)
            lab.textColor = UIColor(white: 1, alpha: 0.35)
            lab.translatesAutoresizingMaskIntoConstraints = false
            historyStack.addArrangedSubview(lab)
            return
        }
        for rec in list {
            historyStack.addArrangedSubview(makeHistoryItem(rec))
        }
    }

    private func makeHistoryItem(_ rec: WatchRecord) -> UIView {
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false

        let thumb = UIImageView()
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.surface
        thumb.layer.cornerRadius = 8
        thumb.layer.cornerCurve = .continuous
        thumb.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(thumb)

        let time = UILabel()
        let mins = Int(rec.position) / 60
        let secs = Int(rec.position) % 60
        time.text = String(format: "%02d:%02d", mins, secs)
        time.font = Theme.numFont(10.5)
        time.textColor = .white
        time.backgroundColor = UIColor(white: 0, alpha: 0.55)
        time.textAlignment = .center
        time.layer.cornerRadius = 4
        time.clipsToBounds = true
        time.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(time)

        let name = UILabel()
        name.text = rec.vodName
        name.font = Theme.font(12)
        name.textColor = UIColor(white: 1, alpha: 0.85)
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(name)

        NSLayoutConstraint.activate([
            box.widthAnchor.constraint(equalToConstant: 126),
            thumb.topAnchor.constraint(equalTo: box.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            thumb.heightAnchor.constraint(equalToConstant: 72),

            time.trailingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: -5),
            time.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -5),
            time.widthAnchor.constraint(equalToConstant: 40),
            time.heightAnchor.constraint(equalToConstant: 15),

            name.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            name.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            name.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 6),
            name.heightAnchor.constraint(equalToConstant: 16)
        ])

        if let cached = ImageStore.shared.cached(rec.pic) {
            thumb.image = cached
        } else {
            ImageStore.shared.image(for: rec.pic) { [weak thumb] img in
                thumb?.image = img
            }
        }

        box.isUserInteractionEnabled = true
        box.addGestureRecognizer(TapBlock { [weak self] in
            let vc = DetailViewController(vodId: rec.vodId, fallbackName: rec.vodName, fallbackPic: rec.pic)
            self?.navigationController?.pushViewController(vc, animated: true)
        })
        return box
    }

    @objc private func homeTap() {
        tabBarController?.selectedIndex = 0
    }

    @objc private func openHistory() {
        navigationController?.pushViewController(HistoryViewController(), animated: true)
    }

    @objc private func shareTap() {
        let text = "牛牛视频 · 发现好片"
        let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        present(vc, animated: true, completion: nil)
    }

    @objc private func functionTap(_ g: UITapGestureRecognizer) {
        let idx = g.view?.tag ?? 0
        let name = functions[min(idx, functions.count - 1)].0
        if name == "分享APP" {
            shareTap()
            return
        }
        if name == "我的下载" {
            navigationController?.pushViewController(DownloadsViewController(), animated: true)
            return
        }
        if name == "账号登录" {
            navigationController?.pushViewController(LoginViewController(), animated: true)
            return
        }
        let alert = UIAlertController(title: name, message: "这个功能还在做，很快上线", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true, completion: nil)
    }
}

/// 简易点击手势包装
final class TapBlock: UITapGestureRecognizer {

    private var action: (() -> Void)?

    init(_ action: @escaping () -> Void) {
        self.action = action
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(fire))
    }

    @objc private func fire() {
        action?()
    }
}
