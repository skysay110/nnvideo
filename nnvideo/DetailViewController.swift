import UIKit
import AVFoundation

/// 详情页：模糊海报头图 + 立即播放 / 继续观看 + 简介 + 播放源 + 选集
final class DetailViewController: UIViewController {

    private let vodId: String
    private var fallbackName: String
    private var fallbackPic: String
    private var currentPic = ""

    private let hero = UIView()
    private let heroImage = UIImageView()
    private let heroBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let heroFade = GradientView(colors: [UIColor(white: 0, alpha: 0.10),
                                                 UIColor(red: 0.024, green: 0.024, blue: 0.039, alpha: 0.86),
                                                 UIColor(red: 0.024, green: 0.024, blue: 0.039, alpha: 1)],
                                        locations: [0.0, 0.55, 1.0])
    private let poster = UIImageView()
    private let nameLabel = UILabel()
    private let metaLabel = UILabel()
    private let scoreLabel = UILabel()
    private let textBox = UIStackView()
    private let backButton = GlassIconButton(icon: "chevron.left", size: 34)
    private let topFade = GradientView(colors: [UIColor(white: 0, alpha: 0.55), UIColor(white: 0, alpha: 0)])

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let tipView = GlassView(tone: .dark, radius: 18)
    private let tipLabel = UILabel()

    private var sources: [PlaySource] = []
    private var sourceIndex = 0
    private var didAutoSwitch = false
    private var didAutoFullscreen = false
    private var selectedEpisode = -1
    private var episodeCollection: UICollectionView?
    private var episodeHeight: NSLayoutConstraint?
    private var descLabel: UILabel?
    private var descMore: UIButton?
    private var descOpen = false
    private var sourceBar: ChipBar?
    private var sourceButtons: [UIButton] = []
    private let statusLabel = UILabel()
    private var playButton: PrimaryButton?
    private var continueButton: GlassButton?
    private var detailData: [String: Any]?

    // MARK: 内嵌播放器

    private let playerBox = UIView()
    private var inlinePlayer: PlayerViewController?
    private var playerHeightC: NSLayoutConstraint?
    /// 进全屏前内嵌视频框的位置（竖屏坐标），退出时按这个位置收回去
    private var inlineRectPortrait: CGRect = .zero
    private var playerCons: [NSLayoutConstraint] = []
    private var playerVisible = false
    private var didAutoPlay = false

    init(vodId: String, fallbackName: String = "", fallbackPic: String = "") {
        self.vodId = vodId
        self.fallbackName = fallbackName
        self.fallbackPic = fallbackPic
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildChrome()
        // 线路中文名来自 /config，先拉一次；到了再刷新胶囊文字
        PlayerCatalog.load { [weak self] in self?.refreshSourceTitles() }
        loadDetail()
    }

    // MARK: - 骨架

    private func buildChrome() {
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // 顶部播放区：全宽 16:9，未播放时显示海报
        playerBox.backgroundColor = .black
        playerBox.clipsToBounds = true
        playerBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(playerBox)

        heroImage.contentMode = .scaleAspectFill
        heroImage.clipsToBounds = true
        heroImage.backgroundColor = .black
        heroImage.translatesAutoresizingMaskIntoConstraints = false
        playerBox.addSubview(heroImage)

        let replay = UIButton(type: .system)
        replay.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
        replay.tintColor = UIColor(white: 1, alpha: 0.92)
        replay.addTarget(self, action: #selector(tapPlay), for: .touchUpInside)
        replay.translatesAutoresizingMaskIntoConstraints = false
        playerBox.addSubview(replay)

        statusLabel.font = Theme.font(10.5, .medium)
        statusLabel.textColor = UIColor(white: 1, alpha: 0.75)
        statusLabel.backgroundColor = UIColor(white: 0, alpha: 0.45)
        statusLabel.layer.cornerRadius = 4
        statusLabel.clipsToBounds = true
        statusLabel.textAlignment = .center
        statusLabel.text = "  正在加载…  "
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        playerBox.addSubview(statusLabel)

        let h = floor(UIScreen.main.bounds.width * 9 / 16)
        let ph = playerBox.heightAnchor.constraint(equalToConstant: h)
        playerHeightC = ph

        NSLayoutConstraint.activate([
            playerBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            playerBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ph,

            heroImage.topAnchor.constraint(equalTo: playerBox.topAnchor),
            heroImage.leadingAnchor.constraint(equalTo: playerBox.leadingAnchor),
            heroImage.trailingAnchor.constraint(equalTo: playerBox.trailingAnchor),
            heroImage.bottomAnchor.constraint(equalTo: playerBox.bottomAnchor),

            replay.centerXAnchor.constraint(equalTo: playerBox.centerXAnchor),
            replay.centerYAnchor.constraint(equalTo: playerBox.centerYAnchor),
            replay.widthAnchor.constraint(equalToConstant: 52),
            replay.heightAnchor.constraint(equalToConstant: 52),

            statusLabel.leadingAnchor.constraint(equalTo: playerBox.leadingAnchor, constant: 10),
            statusLabel.bottomAnchor.constraint(equalTo: playerBox.bottomAnchor, constant: -10),
            statusLabel.heightAnchor.constraint(equalToConstant: 18),

            scroll.topAnchor.constraint(equalTo: playerBox.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -50),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        view.addSubview(backButton)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)
        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4)
        ])

        tipView.translatesAutoresizingMaskIntoConstraints = false
        tipView.alpha = 0
        tipView.isUserInteractionEnabled = false
        view.addSubview(tipView)

        tipLabel.font = Theme.font(12.5)
        tipLabel.textColor = .white
        tipLabel.textAlignment = .center
        tipLabel.numberOfLines = 0
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        tipView.content.addSubview(tipLabel)

        NSLayoutConstraint.activate([
            tipView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            tipView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 54),
            tipView.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),

            tipLabel.leadingAnchor.constraint(equalTo: tipView.content.leadingAnchor, constant: 14),
            tipLabel.trailingAnchor.constraint(equalTo: tipView.content.trailingAnchor, constant: -14),
            tipLabel.topAnchor.constraint(equalTo: tipView.content.topAnchor, constant: 8),
            tipLabel.bottomAnchor.constraint(equalTo: tipView.content.bottomAnchor, constant: -8)
        ])

        if !fallbackPic.isEmpty {
            ImageStore.shared.image(for: fallbackPic) { [weak self] img in
                self?.heroImage.image = img
            }
        }
    }

    func setStatus(_ text: String) {
        let apply = { [weak self] in
            guard let self = self else { return }
            self.statusLabel.text = "  \(text)  "
            self.statusLabel.isHidden = text.isEmpty
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let h = playerBoxHeight
        if let c = playerHeightC, abs(c.constant - h) > 0.5 {
            c.constant = h
        }
    }

    /// 从详情页退出去时一定要把方向收回竖屏，避免把别的页面留在横屏
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true {
            AppOrientation.lock(.portrait)
        }
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    // MARK: - 数据

    private func loadDetail() {
        API.shared.get("/detail?vod_id=\(Query.encode(vodId))") { [weak self] obj in
            guard let self = self else { return }
            guard let d = obj?["data"] as? [String: Any] else {
                self.flashTip("详情加载失败，返回重试")
                return
            }
            self.detailData = d
            self.render(d)
            self.prewarmCache()
        }
    }

    private static func parseSources(_ d: [String: Any]) -> [PlaySource] {
        let arr = d["sources"] as? [[String: Any]] ?? []
        var out: [PlaySource] = []
        for s in arr {
            let pid = API.text(s["player_id"])
            let eps = (s["episodes"] as? [[String: Any]] ?? []).map { e in
                Episode(name: API.text(e["name"]), url: API.text(e["url"]))
            }
            if eps.isEmpty { continue }
            out.append(PlaySource(playerId: pid, prio: API.int(s["prio"]), episodes: eps))
        }
        out.sort { a, b in
            if a.playerId == "madou" { return true }
            if b.playerId == "madou" { return false }
            return a.prio < b.prio
        }
        return out
    }

    private static func sourceLabel(_ pid: String) -> String {
        return PlayerCatalog.name(pid)
    }

    /// 一进详情页就替首集/续播集排队缓存，别等用户点了播放才慢慢预热
    private func prewarmCache() {
        guard let src = sources.first(where: { s in
            s.episodes.contains { Src24.shared.tokenLike($0.url) }
        }) else { return }
        var tokens: [String] = []
        if let t = src.episodes.first?.url, Src24.shared.tokenLike(t) { tokens.append(t) }
        if let rec = HistoryStore.shared.record(vodId), rec.index >= 0, rec.index < src.episodes.count {
            let t = src.episodes[rec.index].url
            if Src24.shared.tokenLike(t), !tokens.contains(t) { tokens.append(t) }
        }
        Src24.shared.prewarm(tokens: tokens)
    }

    private func render(_ d: [String: Any]) {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        episodeCollection = nil
        episodeHeight = nil
        descLabel = nil
        descMore = nil
        sourceBar = nil
        playButton = nil
        continueButton = nil
        sourceButtons = []
        selectedEpisode = -1

        let name = API.text(d["vod_name"])
        fallbackName = name.isEmpty ? fallbackName : name
        nameLabel.text = fallbackName

        let pic = API.text(d["vod_pic"])
        currentPic = pic.isEmpty ? fallbackPic : pic

        // 关键：解析播放线路（之前这段丢失，导致永远提示「无可用播放源」）
        sources = DetailViewController.parseSources(d)
        sourceIndex = 0
        didAutoSwitch = false
        didAutoFullscreen = false
        if let rec = HistoryStore.shared.record(vodId),
           let idx = sources.firstIndex(where: { $0.playerId == rec.playerId }) {
            sourceIndex = idx
        }
        if !currentPic.isEmpty {
            ImageStore.shared.image(for: currentPic) { [weak self] img in
                self?.heroImage.image = img
            }
        }

        // 1. 视频 / 评论 tab + 发弹幕
        let tabs = makeTabRow()
        stack.addArrangedSubview(tabs)
        stack.setCustomSpacing(12, after: tabs)

        // 2. 线路提示条
        let tips = makeTipsBar("放的时候可以尝试切换网络，或者换条线路，会更顺一些")
        stack.addArrangedSubview(tips)
        stack.setCustomSpacing(16, after: tips)

        // 3. 标题
        nameLabel.font = Theme.font(19, .heavy)
        nameLabel.textColor = .white
        nameLabel.numberOfLines = 2
        nameLabel.layer.shadowOpacity = 0
        nameLabel.layer.shadowRadius = 0
        stack.addArrangedSubview(nameLabel)
        stack.setCustomSpacing(6, after: nameLabel)

        // 4. 元信息 + 简介入口
        var bits: [String] = []
        for k in ["vod_year", "vod_area", "vod_class"] where !API.text(d[k]).isEmpty {
            bits.append(API.text(d[k]))
        }
        if bits.isEmpty {
            for k in ["vod_year", "vod_area", "vod_type_name"] where !API.text(d[k]).isEmpty {
                bits.append(API.text(d[k]))
            }
        }
        let score = API.text(d["vod_douban_score"])
        if !score.isEmpty && score != "0" && score != "0.0" {
            bits.append("★ " + score)
        }
        metaLabel.text = bits.joined(separator: " / ")
        metaLabel.font = Theme.font(12)
        metaLabel.textColor = UIColor(white: 1, alpha: 0.5)
        metaLabel.numberOfLines = 1

        let metaRow = UIView()
        metaRow.translatesAutoresizingMaskIntoConstraints = false
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        metaRow.addSubview(metaLabel)

        let intro = UIButton(type: .system)
        intro.setTitle("简介 >", for: .normal)
        intro.setTitleColor(UIColor(white: 1, alpha: 0.45), for: .normal)
        intro.titleLabel?.font = Theme.font(12)
        intro.addTarget(self, action: #selector(tapIntro), for: .touchUpInside)
        intro.translatesAutoresizingMaskIntoConstraints = false
        metaRow.addSubview(intro)

        NSLayoutConstraint.activate([
            metaRow.heightAnchor.constraint(equalToConstant: 24),
            metaLabel.leadingAnchor.constraint(equalTo: metaRow.leadingAnchor),
            metaLabel.centerYAnchor.constraint(equalTo: metaRow.centerYAnchor),
            metaLabel.trailingAnchor.constraint(lessThanOrEqualTo: intro.leadingAnchor, constant: -8),
            intro.trailingAnchor.constraint(equalTo: metaRow.trailingAnchor),
            intro.centerYAnchor.constraint(equalTo: metaRow.centerYAnchor)
        ])
        stack.addArrangedSubview(metaRow)
        stack.setCustomSpacing(14, after: metaRow)

        // 5. 功能行
        let fnRow = makeFunctionRow()
        stack.addArrangedSubview(fnRow)
        stack.setCustomSpacing(18, after: fnRow)

        if sources.isEmpty {
            let e = UILabel()
            e.text = "该内容暂无可用播放源"
            e.font = Theme.font(12.5)
            e.textColor = UIColor(white: 1, alpha: 0.4)
            stack.addArrangedSubview(e)
            return
        }

        // 6. 播放线路：一条横向小胶囊，不再整块占高度
        let srcTitle = sectionTitle("播放线路")
        stack.addArrangedSubview(srcTitle)
        stack.setCustomSpacing(8, after: srcTitle)

        let bar = ChipBar()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.heightAnchor.constraint(equalToConstant: bar.barHeight).isActive = true
        bar.setItems(sourceTitles(), selected: sourceIndex)
        bar.onSelect = { [weak self] idx in
            self?.selectSource(idx)
        }
        sourceBar = bar
        stack.addArrangedSubview(bar)
        stack.setCustomSpacing(18, after: bar)

        // 7. 选集
        let epBox = UIView()
        epBox.translatesAutoresizingMaskIntoConstraints = false

        let epTitle = sectionTitle("选集")
        epTitle.translatesAutoresizingMaskIntoConstraints = false
        epBox.addSubview(epTitle)

        let cv = UICollectionView(frame: .zero, collectionViewLayout: episodeFlow())
        cv.backgroundColor = .clear
        cv.isScrollEnabled = false
        cv.dataSource = self
        cv.delegate = self
        cv.register(EpisodeCell.self, forCellWithReuseIdentifier: EpisodeCell.reuseID)
        cv.translatesAutoresizingMaskIntoConstraints = false
        epBox.addSubview(cv)
        episodeCollection = cv

        episodeHeight = cv.heightAnchor.constraint(equalToConstant: 48)
        episodeHeight?.isActive = true

        NSLayoutConstraint.activate([
            epTitle.topAnchor.constraint(equalTo: epBox.topAnchor),
            epTitle.leadingAnchor.constraint(equalTo: epBox.leadingAnchor),
            epTitle.trailingAnchor.constraint(lessThanOrEqualTo: epBox.trailingAnchor),

            cv.topAnchor.constraint(equalTo: epTitle.bottomAnchor, constant: 10),
            cv.leadingAnchor.constraint(equalTo: epBox.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: epBox.trailingAnchor),
            cv.bottomAnchor.constraint(equalTo: epBox.bottomAnchor)
        ])

        stack.addArrangedSubview(epBox)
        stack.setCustomSpacing(20, after: epBox)
        reloadEpisodes()

        // 8. 温馨提示
        stack.addArrangedSubview(makeWarmCard())
        stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)

        // 9. 详情介绍
        let head = UILabel()
        head.text = "◀ ◀  详情介绍  ▶ ▶"
        head.font = Theme.font(12.5, .semibold)
        head.textColor = UIColor(white: 1, alpha: 0.35)
        head.textAlignment = .center
        stack.addArrangedSubview(head)
        stack.setCustomSpacing(12, after: head)

        let infoRows: [(String, String)] = [
            ("导演", API.text(d["vod_director"])),
            ("主演", API.text(d["vod_actor"])),
            ("类型", API.text(d["vod_class"]).isEmpty ? API.text(d["type_name"]) : API.text(d["vod_class"])),
            ("地区", API.text(d["vod_area"])),
            ("年份", API.text(d["vod_year"])),
            ("状态", API.text(d["vod_remarks"]))
        ]
        let infoCard = GlassView(tone: .regular, radius: 16)
        infoCard.translatesAutoresizingMaskIntoConstraints = false
        let infoBox = UIStackView()
        infoBox.axis = .vertical
        infoBox.spacing = 10
        infoBox.translatesAutoresizingMaskIntoConstraints = false
        infoCard.content.addSubview(infoBox)
        for (k, v) in infoRows where !v.isEmpty {
            let line = UIView()
            line.translatesAutoresizingMaskIntoConstraints = false
            let key = UILabel()
            key.text = k
            key.font = Theme.font(12.5)
            key.textColor = UIColor(white: 1, alpha: 0.42)
            key.translatesAutoresizingMaskIntoConstraints = false
            line.addSubview(key)
            let val = UILabel()
            val.text = v
            val.font = Theme.font(12.5)
            val.textColor = UIColor(white: 1, alpha: 0.82)
            val.numberOfLines = 2
            val.translatesAutoresizingMaskIntoConstraints = false
            line.addSubview(val)
            NSLayoutConstraint.activate([
                key.leadingAnchor.constraint(equalTo: line.leadingAnchor),
                key.topAnchor.constraint(equalTo: line.topAnchor),
                key.widthAnchor.constraint(equalToConstant: 42),
                val.leadingAnchor.constraint(equalTo: key.trailingAnchor, constant: 10),
                val.trailingAnchor.constraint(equalTo: line.trailingAnchor),
                val.topAnchor.constraint(equalTo: line.topAnchor),
                val.bottomAnchor.constraint(equalTo: line.bottomAnchor),
                key.bottomAnchor.constraint(lessThanOrEqualTo: line.bottomAnchor)
            ])
            infoBox.addArrangedSubview(line)
        }
        NSLayoutConstraint.activate([
            infoBox.topAnchor.constraint(equalTo: infoCard.content.topAnchor, constant: 14),
            infoBox.leadingAnchor.constraint(equalTo: infoCard.content.leadingAnchor, constant: 14),
            infoBox.trailingAnchor.constraint(equalTo: infoCard.content.trailingAnchor, constant: -14),
            infoBox.bottomAnchor.constraint(equalTo: infoCard.content.bottomAnchor, constant: -14)
        ])
        if infoBox.arrangedSubviews.isEmpty {
            let none = UILabel()
            none.text = "暂无作品信息"
            none.font = Theme.font(12.5)
            none.textColor = UIColor(white: 1, alpha: 0.35)
            infoBox.addArrangedSubview(none)
        }
        stack.addArrangedSubview(infoCard)
        stack.setCustomSpacing(14, after: infoCard)

        // 10. 剧情简介
        let content = API.text(d["vod_content"])
        if !content.isEmpty {
            let card = GlassView(tone: .regular, radius: 16)
            card.translatesAutoresizingMaskIntoConstraints = false
            let box = UIStackView()
            box.axis = .vertical
            box.spacing = 8
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addArrangedSubview(sectionTitle("剧情简介"))
            card.content.addSubview(box)

            let lab = UILabel()
            lab.text = content
            lab.font = Theme.font(12.5)
            lab.textColor = Theme.body
            lab.numberOfLines = descOpen ? 0 : 4
            lab.lineBreakMode = .byTruncatingTail
            box.addArrangedSubview(lab)
            descLabel = lab

            let more = UIButton(type: .system)
            more.setTitle(descOpen ? "收起" : "展开全部", for: .normal)
            more.titleLabel?.font = Theme.font(12, .semibold)
            more.setTitleColor(Theme.green, for: .normal)
            more.contentHorizontalAlignment = .left
            more.addTarget(self, action: #selector(toggleDesc), for: .touchUpInside)
            box.addArrangedSubview(more)
            descMore = more

            NSLayoutConstraint.activate([
                box.topAnchor.constraint(equalTo: card.content.topAnchor, constant: 14),
                box.leadingAnchor.constraint(equalTo: card.content.leadingAnchor, constant: 14),
                box.trailingAnchor.constraint(equalTo: card.content.trailingAnchor, constant: -14),
                box.bottomAnchor.constraint(equalTo: card.content.bottomAnchor, constant: -14)
            ])
            stack.addArrangedSubview(card)
        }

        scheduleAutoPlay()
    }

    // MARK: - 详情页组件

    private func makeTabRow() -> UIView {
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let active = UILabel()
        active.text = "视频"
        active.font = Theme.font(16, .heavy)
        active.textColor = .white
        active.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(active)

        let bar = UIView()
        bar.backgroundColor = Theme.green
        bar.layer.cornerRadius = 1.5
        bar.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bar)

        let comment = UILabel()
        comment.text = "评论"
        comment.font = Theme.font(16, .semibold)
        comment.textColor = UIColor(white: 1, alpha: 0.4)
        comment.isUserInteractionEnabled = true
        comment.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(comment)
        comment.addGestureRecognizer(TapBlock { [weak self] in
            self?.flashTip("评论功能即将开放")
        })

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 38),
            active.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            active.centerYAnchor.constraint(equalTo: row.centerYAnchor, constant: -4),
            bar.topAnchor.constraint(equalTo: active.bottomAnchor, constant: 4),
            bar.leadingAnchor.constraint(equalTo: active.leadingAnchor),
            bar.widthAnchor.constraint(equalToConstant: 16),
            bar.heightAnchor.constraint(equalToConstant: 2.5),

            comment.leadingAnchor.constraint(equalTo: active.trailingAnchor, constant: 22),
            comment.centerYAnchor.constraint(equalTo: active.centerYAnchor)
        ])
        return row
    }

    private func makeTipsBar(_ text: String) -> UIView {
        let box = UIView()
        box.backgroundColor = UIColor(white: 1, alpha: 0.07)
        box.layer.cornerRadius = 8
        box.layer.cornerCurve = .continuous
        box.translatesAutoresizingMaskIntoConstraints = false

        let lab = UILabel()
        lab.text = text
        lab.font = Theme.font(11.5)
        lab.textColor = UIColor(white: 1, alpha: 0.55)
        lab.numberOfLines = 0
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        NSLayoutConstraint.activate([
            lab.topAnchor.constraint(equalTo: box.topAnchor, constant: 9),
            lab.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -9),
            lab.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            lab.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12)
        ])
        return box
    }

    private func makeFunctionRow() -> UIView {
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let items: [(String, String)] = [
            ("催更", "bolt.fill"),
            ("收藏", "star"),
            ("下载", "arrow.down.circle"),
            ("分享", "square.and.arrow.up"),
            ("一起看", "person.2.fill")
        ]
        let line = UIStackView()
        line.axis = .horizontal
        line.distribution = .fillEqually
        line.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(line)

        for (i, item) in items.enumerated() {
            let box = UIView()
            box.tag = i
            box.isUserInteractionEnabled = true
            box.translatesAutoresizingMaskIntoConstraints = false

            let icon = UIImageView(image: UIImage(systemName: item.1))
            icon.tintColor = UIColor(white: 1, alpha: 0.88)
            icon.contentMode = .scaleAspectFit
            icon.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(icon)

            let lab = UILabel()
            lab.text = item.0
            lab.font = Theme.font(11.5)
            lab.textColor = UIColor(white: 1, alpha: 0.75)
            lab.textAlignment = .center
            lab.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(lab)

            NSLayoutConstraint.activate([
                box.heightAnchor.constraint(equalToConstant: 56),
                icon.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                icon.topAnchor.constraint(equalTo: box.topAnchor, constant: 2),
                icon.widthAnchor.constraint(equalToConstant: 23),
                icon.heightAnchor.constraint(equalToConstant: 23),
                lab.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                lab.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 7)
            ])
            box.addGestureRecognizer(TapBlock { [weak self] in
                self?.handleFunction(i)
            })
            line.addArrangedSubview(box)
        }

        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: row.topAnchor),
            line.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            row.heightAnchor.constraint(equalToConstant: 56)
        ])
        return row
    }

    /// 下载当前这一集到本地（我的 → 我的下载 里能看）
    private func startDownload() {
        guard sourceIndex < sources.count else {
            flashTip("还没选好线路，先播一下再下载")
            return
        }
        let src = sources[sourceIndex]
        guard !src.episodes.isEmpty else {
            flashTip("这一集没有可下载的地址")
            return
        }
        let epIndex = min(max(0, selectedEpisode), src.episodes.count - 1)
        let ep = src.episodes[epIndex]
        // 同一集把所有线路都排进候选：当前线路解析不出来自动换下一条
        var cands: [(playerId: String, url: String)] = [(src.playerId, ep.url)]
        for s in sources where s.playerId != src.playerId {
            guard epIndex < s.episodes.count else { continue }
            cands.append((s.playerId, s.episodes[epIndex].url))
        }
        DownloadManager.shared.start(vodId: vodId, vodName: fallbackName,
                                     episode: ep.name, candidates: cands) { [weak self] _, msg in
            self?.flashTip(msg)
        }
    }

    private func handleFunction(_ idx: Int) {
        switch idx {
        case 0:
            flashTip("已经帮你去催了，片方收到就更快了")
        case 1:
            let key = "fav." + vodId
            let on = !UserDefaults.standard.bool(forKey: key)
            UserDefaults.standard.set(on, forKey: key)
            flashTip(on ? "已收藏，在「我的」里能找到" : "已取消收藏")
        case 2:
            startDownload()
        case 3:
            flashTip("分享功能还没开放")
        default:
            flashTip("一起看需要先登录，后面会开放")
        }
    }

    private func makeSourceCard(_ idx: Int, _ src: PlaySource) -> UIButton {
        let card = UIButton(type: .system)
        card.tag = idx
        var c = UIButton.Configuration.plain()
        c.title = "\(DetailViewController.sourceLabel(src.playerId)) · \(src.episodes.count)个视频"
        c.image = UIImage(systemName: "play.rectangle.fill")
        c.imagePadding = 9
        c.baseForegroundColor = .white
        c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        card.configuration = c
        card.contentHorizontalAlignment = .leading
        card.layer.cornerRadius = 12
        card.layer.cornerCurve = .continuous
        card.backgroundColor = UIColor(white: 1, alpha: 0.06)
        card.addTarget(self, action: #selector(tapSource(_:)), for: .touchUpInside)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: 48).isActive = true
        return card
    }

    @objc private func tapSource(_ b: UIButton) {
        selectSource(b.tag)
    }

    private func styleSources() {
        sourceBar?.select(sourceIndex)
    }

    /// 胶囊文字：中文线路名 + 集数
    private func sourceTitles() -> [String] {
        return sources.map { src in
            DetailViewController.sourceLabel(src.playerId) + " · " + String(src.episodes.count) + "集"
        }
    }

    /// 中文名从 /config 拉回来之后，把已有胶囊的文字刷新一遍
    private func refreshSourceTitles() {
        guard !sources.isEmpty, let bar = sourceBar else { return }
        bar.setItems(sourceTitles(), selected: sourceIndex)
    }

    /// 点线路：换源后把选集重置回默认
    private func selectSource(_ idx: Int) {
        guard idx < sources.count, idx != sourceIndex else { return }
        sourceIndex = idx
        selectedEpisode = -1
        styleSources()
        reloadEpisodes()
    }

    @objc private func tapIntro() {
        descOpen = true
        descLabel?.numberOfLines = 0
        descMore?.setTitle("收起", for: .normal)
        let target = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.setContentOffset(CGPoint(x: 0, y: target), animated: true)
    }

    private func makeWarmCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(white: 1, alpha: 0.05)
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        let head = UILabel()
        head.text = "✦  温馨提示  ✦"
        head.font = Theme.font(12.5, .semibold)
        head.textColor = Theme.gold
        head.textAlignment = .center
        head.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(head)

        let body = UILabel()
        body.text = "视频来自网络收集，仅供学习交流。若遇到卡顿，切到其它线路通常就好了。"
        body.font = Theme.font(11.5)
        body.textColor = UIColor(white: 1, alpha: 0.45)
        body.numberOfLines = 0
        body.textAlignment = .center
        body.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(body)

        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            head.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            head.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            body.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 8),
            body.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            body.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            body.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    /// 进页面就自动开播（有历史则从上次位置续播）
    private func scheduleAutoPlay() {
        guard !didAutoPlay, !sources.isEmpty else { return }
        didAutoPlay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.inlinePlayer == nil else { return }
            if let rec = HistoryStore.shared.record(self.vodId), rec.position > 5,
               let idx = self.sources.firstIndex(where: { $0.playerId == rec.playerId }) {
                self.sourceIndex = idx
                self.sourceBar?.select(idx)
                self.play(rec.index, startAt: rec.position)
            } else {
                self.play(0, startAt: 0)
            }
        }
    }

    private func episodeFlow() -> UICollectionViewFlowLayout {
        let f = UICollectionViewFlowLayout()
        f.minimumInteritemSpacing = 8
        f.minimumLineSpacing = 8
        return f
    }

    private func reloadEpisodes() {
        guard sourceIndex < sources.count else { return }
        let count = sources[sourceIndex].episodes.count
        let rows = max(1, (count + 3) / 4)
        episodeHeight?.constant = CGFloat(rows) * 48 - 8
        view.layoutIfNeeded()
        episodeCollection?.reloadData()
    }

    private func sectionTitle(_ text: String) -> UIView {
        let box = UIView()
        let bar = UIView()
        bar.backgroundColor = Theme.accent
        bar.layer.cornerRadius = 2
        bar.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(bar)

        let lab = UILabel()
        lab.text = text
        lab.font = Theme.font(14.5, .semibold)
        lab.textColor = Theme.txt
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            bar.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            bar.widthAnchor.constraint(equalToConstant: 3),
            bar.heightAnchor.constraint(equalToConstant: 14),

            lab.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 7),
            lab.topAnchor.constraint(equalTo: box.topAnchor),
            lab.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            lab.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor)
        ])
        return box
    }

    @objc private func toggleDesc() {
        guard let lab = descLabel else { return }
        descOpen.toggle()
        lab.numberOfLines = descOpen ? 0 : 4
        descMore?.setTitle(descOpen ? "收起" : "展开全部", for: .normal)
    }

    // MARK: - 提示

    private func flashTip(_ text: String) {
        tipLabel.text = text
        tipView.alpha = 1
        UIView.animate(withDuration: 0.2, delay: 2.2, options: [], animations: {
            self.tipView.alpha = 0
        }, completion: nil)
    }

    // MARK: - 播放

    @objc private func tapPlay() {
        play(selectedEpisode >= 0 ? selectedEpisode : 0, startAt: 0)
    }

    @objc private func tapContinue() {
        guard let rec = HistoryStore.shared.record(vodId) else {
            tapPlay()
            return
        }
        if let idx = sources.firstIndex(where: { $0.playerId == rec.playerId }) {
            sourceIndex = idx
            if let bar = sourceBar {
                bar.select(idx)
            }
        }
        play(rec.index, startAt: rec.position)
    }

    private func play(_ index: Int, startAt: Double) {
        guard sourceIndex < sources.count else { return }
        didAutoSwitch = false
        selectedEpisode = index
        episodeCollection?.reloadData()
        setStatus("正在挑选可用线路…")

        // 点到哪一集，就把这一集的缓存先排上队（跟下面并行试线路同时跑）
        for s in sources where s.episodes.indices.contains(index) {
            let t = s.episodes[index].url
            if Src24.shared.tokenLike(t) {
                Src24.shared.prewarm(tokens: [t])
            }
        }

        // 并行试几条线路的「这一集」：谁先解析出可播地址就用谁。
        // 缓存线路单集没命中时要等很久，所以先看别的线路能不能顶上。
        let order = (0..<sources.count).map { (sourceIndex + $0) % sources.count }
        let tries = Array(order.prefix(5))
        var pending = tries.count
        var settled = false
        let fallbackSource = sourceIndex

        for idx in tries {
            resolveEpisode(from: idx, index: index) { [weak self] url in
                guard let self = self, !settled else { return }
                if url != nil {
                    settled = true
                    if idx != self.sourceIndex {
                        self.sourceIndex = idx
                        self.styleSources()
                        self.selectedEpisode = index
                        self.reloadEpisodes()
                    }
                    self.startPlay(index: index, startAt: startAt)
                    return
                }
                pending -= 1
                guard pending == 0 else { return }
                settled = true
                // 全都不行：回到原来那条线路，走它自己的慢路径（缓存线路会继续排队等）
                if self.sourceIndex != fallbackSource {
                    self.sourceIndex = fallbackSource
                    self.styleSources()
                    self.reloadEpisodes()
                }
                self.flashTip("其他线路这条都不通，正在等缓存线路…")
                self.startPlay(index: index, startAt: startAt)
            }
        }
    }

    /// 解析某条线路的第 index 集，能播就回地址（7 秒内没结果算这条不通）
    private func resolveEpisode(from srcIndex: Int, index: Int,
                                completion: @escaping (URL?) -> Void) {
        guard srcIndex >= 0, srcIndex < sources.count else { completion(nil); return }
        let src = sources[srcIndex]
        guard !src.episodes.isEmpty else { completion(nil); return }
        let ep = min(max(0, index), src.episodes.count - 1)
        let raw = src.episodes[ep].url
        guard !raw.isEmpty else { completion(nil); return }

        var finished = false
        let finish: (URL?) -> Void = { u in
            guard !finished else { return }
            finished = true
            DispatchQueue.main.async { completion(u) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 11) { finish(nil) }
        PlayResolver.shared.resolve(playerId: src.playerId, epUrl: raw) { url, _ in
            guard let url = url else { finish(nil); return }
            PlayResolver.shared.probe(url: url) { ok in
                finish(ok ? url : nil)
            }
        }
    }

    /// 真正把播放器拉起来（线路已确定）
    private func startPlay(index: Int, startAt: Double) {
        guard sourceIndex < sources.count else { return }
        let src = sources[sourceIndex]
        guard !src.episodes.isEmpty else { return }
        let epIndex = min(max(0, index), src.episodes.count - 1)

        selectedEpisode = epIndex
        episodeCollection?.reloadData()
        setStatus("正在解析线路…")

        let session = PlaySession(vodId: vodId,
                                  vodName: fallbackName,
                                  pic: currentPic,
                                  playerId: src.playerId,
                                  sourceIndex: sourceIndex,
                                  episodes: src.episodes,
                                  index: epIndex)
        playInline(session, startAt: startAt)
    }

    /// 从 start 开始轮着试，挑一条「能解析、且地址探测可达」的线路
    private func pickPlayableSource(from start: Int, completion: @escaping (Int?) -> Void) {
        guard !sources.isEmpty else { completion(nil); return }
        // 结果一律回主线程，后续会直接改界面
        let done: (Int?) -> Void = { idx in
            DispatchQueue.main.async { completion(idx) }
        }
        let order = (0..<sources.count).map { (start + $0) % sources.count }
        var i = 0
        func next() {
            guard i < order.count else { done(nil); return }
            let idx = order[i]
            i += 1
            let src = sources[idx]
            guard let ep = src.episodes.first?.url else { next(); return }
            let raw = ep.trimmingCharacters(in: .whitespacesAndNewlines)
            PlayResolver.shared.usable(playerId: src.playerId, epUrl: raw) { ok in
                guard ok else { next(); return }
                if PlayResolver.isDirect(raw), let u = URL(string: raw) {
                    PlayResolver.shared.probe(url: u) { good in
                        if good { done(idx) } else { next() }
                    }
                } else {
                    done(idx)
                }
            }
        }
        next()
    }

    /// 当前线路播不了：按「同一集」去换别的线路
    private func switchToNextSource() {
        guard !didAutoSwitch, sources.count > 1 else { return }
        didAutoSwitch = true
        let cur = min(max(0, sourceIndex), sources.count - 1)
        let ep = max(0, selectedEpisode)
        setStatus("这条线路播不了，自动换一条…")
        let order = (1..<sources.count).map { (cur + $0) % sources.count }
        var pending = order.count
        var settled = false
        for idx in order {
            resolveEpisode(from: idx, index: ep) { [weak self] url in
                guard let self = self, !settled else { return }
                if url != nil {
                    settled = true
                    self.sourceIndex = idx
                    self.styleSources()
                    self.reloadEpisodes()
                    let e = min(max(0, ep), max(0, self.sources[idx].episodes.count - 1))
                    self.startPlay(index: e, startAt: 0)
                    return
                }
                pending -= 1
                if pending == 0 {
                    settled = true
                    self.setStatus("")
                }
            }
        }
    }

    // MARK: - 内嵌播放（不再单独开一个页面）

    private func playInline(_ session: PlaySession, startAt: Double) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Log.write("audio session err: \(error.localizedDescription)")
        }

        if let old = inlinePlayer {
            detachInline(old)
            old.view.removeFromSuperview()
            if old.parent === self { old.removeFromParent() }
            inlinePlayer = nil
        }

        let p = PlayerViewController(session: session, startAt: startAt)
        p.mode = .inline
        p.onRequestClose = { [weak self] (player: PlayerViewController) -> Void in
            guard let self = self else { return }
            self.closePlayer(player)
        }
        p.onToggleFullscreen = { [weak self] (player: PlayerViewController) -> Void in
            guard let self = self else { return }
            self.toggleFullscreen(player)
        }
        p.onPlaybackFailed = { [weak self] (_: PlayerViewController) -> Void in
            guard let self = self else { return }
            self.switchToNextSource()
        }
        // 播放器里切集：详情页的选集高亮跟着走
        p.onEpisodeChanged = { [weak self] (idx: Int) -> Void in
            guard let self = self else { return }
            self.selectedEpisode = idx
            self.episodeCollection?.reloadData()
        }
        // 横屏片不再自动全屏，等用户自己点
        p.onReadyOrientation = nil
        inlinePlayer = p
        attachInline(p)
        showPlayerBox(true)

        // 进场：视频框先略小，画面淡入放大，海报同时淡出，别硬切
        let full = playerBoxHeight
        if let c = playerHeightC {
            c.constant = floor(full * 0.86)
            view.layoutIfNeeded()
            c.constant = full
        }
        p.view.alpha = 0
        p.view.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        heroImage.alpha = 1
        heroImage.isHidden = false
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.88,
                       initialSpringVelocity: 0.25, options: [.curveEaseOut]) {
            self.view.layoutIfNeeded()
            p.view.alpha = 1
            p.view.transform = .identity
            self.heroImage.alpha = 0
        } completion: { _ in
            self.heroImage.isHidden = true
            self.heroImage.alpha = 1
        }
    }

    private func attachInline(_ p: PlayerViewController) {
        p.mode = .inline
        p.isTransitioning = true
        p.view.removeFromSuperview()
        if p.parent == nil {
            addChild(p)
        }
        playerBox.addSubview(p.view)
        p.view.frame = playerBox.bounds
        p.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.deactivate(playerCons)
        playerCons = [
            p.view.topAnchor.constraint(equalTo: playerBox.topAnchor),
            p.view.leadingAnchor.constraint(equalTo: playerBox.leadingAnchor),
            p.view.trailingAnchor.constraint(equalTo: playerBox.trailingAnchor),
            p.view.bottomAnchor.constraint(equalTo: playerBox.bottomAnchor)
        ]
        NSLayoutConstraint.activate(playerCons)
        heroImage.isHidden = true
        playerBox.bringSubviewToFront(p.view)
        p.view.isHidden = false
        p.didMove(toParent: self)
        setStatus("播放器已启动")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.setStatus("")
        }
        p.applyMode()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { p.isTransitioning = false }
    }

    private func detachInline(_ p: PlayerViewController, restoreHero: Bool = true) {
        p.isTransitioning = true
        heroImage.isHidden = !restoreHero
        // 关键：把贴在播放器容器上的约束一起解掉，否则重新呈现时视图会被拉回左上角
        NSLayoutConstraint.deactivate(playerCons)
        playerCons = []
        p.view.removeFromSuperview()
        if p.parent === self {
            p.willMove(toParent: nil)
            p.removeFromParent()
        }
    }

    /// 视频区高度：宽度 16:9，但不超过屏高（横过来时不能顶出去）
    private var playerBoxHeight: CGFloat {
        let byWidth = floor(view.bounds.width * 9 / 16)
        let cap = floor(view.bounds.height * 0.9)
        return min(byWidth, cap)
    }

    private func showPlayerBox(_ show: Bool) {
        playerVisible = show
        playerBox.isHidden = false
        let h = playerBoxHeight
        guard let c = playerHeightC, abs(c.constant - h) > 0.5 else { return }
        c.constant = h
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    /// 内嵌 ↔ 全屏

    /// 内嵌 ↔ 全屏（独立横屏容器，带常驻关闭按钮）
    private func toggleFullscreen(_ p: PlayerViewController) {
        if let host = p.parent as? PlayerFullscreenController {
            host.requestClose()
            return
        }
        // 记下内嵌视频当前的屏幕矩形，放大动画从这块区域长到全屏
        let window = view.window
        let startRect = p.view.convert(p.view.bounds, to: window)
        inlineRectPortrait = startRect
        detachInline(p, restoreHero: false)
        p.mode = .fullscreen
        let host = PlayerFullscreenController(player: p)
        host.startFrame = startRect
        host.onClose = { [weak self, weak host] player in
            guard let self = self, let host = host else { return }
            self.exitFullscreen(host: host, player: player)
        }
        present(host, animated: false) {
            host.zoomIn()
        }
    }

    /// 退全屏：先转回竖屏，转完再把视频收缩回内嵌框（中间不跳帧）
    private func exitFullscreen(host: PlayerFullscreenController, player: PlayerViewController) {
        playerVisible = true
        playerBox.isHidden = false

        // 先把详情页摆成最终样子（视频框高度、封面收起），收缩时下面就是它
        prepareInlineSlot()

        // 下滑出去的，画面已经淡没了，直接交接
        if host.closedByDrag {
            AppOrientation.lock(.portrait)
            handOff(host: host, player: player)
            return
        }

        host.onRotatedToPortrait = { [weak self, weak host] in
            guard let self = self, let host = host else { return }
            let target = self.inlineRectPortrait.width > 1
                ? self.inlineRectPortrait
                : self.view.convert(self.playerBox.bounds, from: self.playerBox)
            host.animateShrink(to: target) { [weak self, weak host] in
                guard let self = self, let host = host else { return }
                self.handOff(host: host, player: player)
            }
        }
        // 立刻请求转回竖屏，转场一结束就收缩
        host.prepareExit()
    }

    /// 退出前先把详情页的视频框按竖屏摆好，收缩落地时不会跳一下
    private func prepareInlineSlot() {
        playerVisible = true
        playerBox.isHidden = false
        // 别让封面在交接前冒出来
        heroImage.isHidden = true
        let w = min(view.bounds.width, view.bounds.height)
        let hgt = max(view.bounds.width, view.bounds.height)
        if let c = playerHeightC {
            let target = min(floor(w * 9 / 16), floor(hgt * 0.9))
            if abs(c.constant - target) > 0.5 {
                c.constant = target
                view.layoutIfNeeded()
            }
        }
    }

    /// 把播放器交还内嵌框并关掉全屏容器
    private func handOff(host: PlayerFullscreenController, player: PlayerViewController) {
        _ = host.releasePlayer()
        prepareInlineSlot()
        attachInline(player)
        host.dismiss(animated: false, completion: nil)
    }

    /// 收起播放器
    private func closePlayer(_ p: PlayerViewController) {
        if let host = p.parent as? PlayerFullscreenController {
            host.requestClose()
            return
        }
        if p.presentingViewController != nil {
            p.isTransitioning = true
            p.dismiss(animated: true) { [weak self] in
                guard let self = self else { return }
                self.detachInline(p)
                if self.inlinePlayer === p { self.inlinePlayer = nil }
                self.showPlayerBox(false)
            }
            return
        }
        detachInline(p)
        if inlinePlayer === p { inlinePlayer = nil }
        showPlayerBox(false)
    }
}

// MARK: - 选集

extension DetailViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        guard sourceIndex < sources.count else { return 0 }
        return sources[sourceIndex].episodes.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EpisodeCell.reuseID, for: indexPath) as! EpisodeCell
        var name = "第\(indexPath.item + 1)集"
        if sourceIndex < sources.count, indexPath.item < sources[sourceIndex].episodes.count {
            let n = sources[sourceIndex].episodes[indexPath.item].name
            if !n.isEmpty { name = n }
        }
        cell.bind(name, selected: indexPath.item == selectedEpisode)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = collectionView.bounds.width
        let itemW = floor((w - 24) / 4)
        return CGSize(width: itemW, height: 40)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        play(indexPath.item, startAt: 0)
    }
}
