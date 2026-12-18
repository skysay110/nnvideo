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
    private var selectedEpisode = -1
    private var episodeCollection: UICollectionView?
    private var episodeHeight: NSLayoutConstraint?
    private var descLabel: UILabel?
    private var descMore: UIButton?
    private var descOpen = false
    private var sourceBar: ChipBar?
    private var playButton: PrimaryButton?
    private var continueButton: GlassButton?
    private var detailData: [String: Any]?

    // MARK: 内嵌播放器

    private let playerBox = UIView()
    private var inlinePlayer: PlayerViewController?
    private var playerHeightC: NSLayoutConstraint?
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
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        hero.translatesAutoresizingMaskIntoConstraints = false
        hero.clipsToBounds = true
        scroll.addSubview(hero)
        hero.addSubview(heroImage)
        hero.addSubview(heroBlur)
        hero.addSubview(heroFade)

        heroImage.contentMode = .scaleAspectFill
        heroImage.clipsToBounds = true
        heroImage.backgroundColor = Theme.surface
        heroImage.translatesAutoresizingMaskIntoConstraints = false

        heroBlur.translatesAutoresizingMaskIntoConstraints = false
        heroFade.translatesAutoresizingMaskIntoConstraints = false

        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = 12
        poster.layer.cornerCurve = .continuous
        poster.layer.borderWidth = 1
        poster.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        poster.backgroundColor = Theme.surface
        poster.translatesAutoresizingMaskIntoConstraints = false
        hero.addSubview(poster)

        nameLabel.text = fallbackName
        nameLabel.font = Theme.font(19, .heavy)
        nameLabel.textColor = Theme.txt
        nameLabel.numberOfLines = 2
        nameLabel.layer.shadowColor = UIColor.black.cgColor
        nameLabel.layer.shadowOpacity = 0.55
        nameLabel.layer.shadowRadius = 5
        nameLabel.layer.shadowOffset = CGSize(width: 0, height: 1)

        metaLabel.font = Theme.font(11.5)
        metaLabel.textColor = UIColor(white: 0.84, alpha: 1)
        metaLabel.numberOfLines = 2

        scoreLabel.font = Theme.numFont(12, .semibold)
        scoreLabel.textColor = Theme.gold

        textBox.axis = .vertical
        textBox.spacing = 5
        textBox.alignment = .leading
        textBox.translatesAutoresizingMaskIntoConstraints = false
        textBox.addArrangedSubview(nameLabel)
        textBox.addArrangedSubview(metaLabel)
        textBox.addArrangedSubview(scoreLabel)
        hero.addSubview(textBox)

        view.addSubview(backButton)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)

        topFade.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topFade)

        playerBox.backgroundColor = .black
        playerBox.clipsToBounds = true
        playerBox.isHidden = true
        playerBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(playerBox)

        let ph = playerBox.heightAnchor.constraint(equalToConstant: 0)
        playerHeightC = ph
        NSLayoutConstraint.activate([
            playerBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            playerBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ph
        ])
        view.bringSubviewToFront(playerBox)
        view.bringSubviewToFront(backButton)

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
            heroImage.topAnchor.constraint(equalTo: hero.topAnchor),
            heroImage.leadingAnchor.constraint(equalTo: hero.leadingAnchor),
            heroImage.trailingAnchor.constraint(equalTo: hero.trailingAnchor),
            heroImage.bottomAnchor.constraint(equalTo: hero.bottomAnchor),

            heroBlur.topAnchor.constraint(equalTo: hero.topAnchor),
            heroBlur.leadingAnchor.constraint(equalTo: hero.leadingAnchor),
            heroBlur.trailingAnchor.constraint(equalTo: hero.trailingAnchor),
            heroBlur.bottomAnchor.constraint(equalTo: hero.bottomAnchor),

            heroFade.topAnchor.constraint(equalTo: hero.topAnchor),
            heroFade.leadingAnchor.constraint(equalTo: hero.leadingAnchor),
            heroFade.trailingAnchor.constraint(equalTo: hero.trailingAnchor),
            heroFade.bottomAnchor.constraint(equalTo: hero.bottomAnchor),

            poster.leadingAnchor.constraint(equalTo: hero.leadingAnchor, constant: 18),
            poster.bottomAnchor.constraint(equalTo: hero.bottomAnchor, constant: -18),
            poster.widthAnchor.constraint(equalToConstant: 100),
            poster.heightAnchor.constraint(equalToConstant: 150),

            textBox.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 14),
            textBox.trailingAnchor.constraint(equalTo: hero.trailingAnchor, constant: -16),
            textBox.bottomAnchor.constraint(equalTo: poster.bottomAnchor, constant: -2),

            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: hero.bottomAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -50),

            hero.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            hero.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            hero.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            hero.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            hero.heightAnchor.constraint(equalToConstant: 250),

            topFade.topAnchor.constraint(equalTo: view.topAnchor),
            topFade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topFade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topFade.heightAnchor.constraint(equalToConstant: 120),

            backButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),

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
                self?.poster.image = img
            }
        }

        let loading = UILabel()
        loading.text = "加载中…"
        loading.font = Theme.font(12.5)
        loading.textColor = Theme.faint
        loading.textAlignment = .center
        stack.addArrangedSubview(loading)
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
        if pid == "madou" { return "牛牛视频" }
        if pid == "nnzy10" { return "瓜田" }
        return pid.isEmpty ? "线路" : pid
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
        selectedEpisode = -1

        let name = API.text(d["vod_name"])
        fallbackName = name.isEmpty ? fallbackName : name
        nameLabel.text = fallbackName

        let pic = API.text(d["vod_pic"])
        currentPic = pic.isEmpty ? fallbackPic : pic
        if !pic.isEmpty {
            ImageStore.shared.image(for: pic) { [weak self] img in
                self?.heroImage.image = img
                self?.poster.image = img
            }
        }

        var bits: [String] = []
        for k in ["vod_year", "vod_area", "vod_remarks", "vod_lang"] where !API.text(d[k]).isEmpty {
            bits.append(API.text(d[k]))
        }
        let total = API.text(d["vod_total"])
        if !total.isEmpty { bits.append("共 \(total) 集") }
        metaLabel.text = bits.joined(separator: " · ")

        let score = API.text(d["vod_douban_score"])
        if !score.isEmpty && score != "0" && score != "0.0" {
            scoreLabel.text = "★ " + score
            scoreLabel.isHidden = false
        } else {
            scoreLabel.isHidden = true
        }

        sources = DetailViewController.parseSources(d)
        sourceIndex = 0

        // 继续观看：读取本地历史
        if let rec = HistoryStore.shared.record(vodId) {
            if let idx = sources.firstIndex(where: { $0.playerId == rec.playerId }) {
                sourceIndex = idx
            }
            if rec.position > 5 {
                let btn = GlassButton(title: "继续观看 \(Theme.duration(rec.position))", icon: "play.circle")
                btn.addTarget(self, action: #selector(tapContinue), for: .touchUpInside)
                btn.heightAnchor.constraint(equalToConstant: 46).isActive = true
                stack.addArrangedSubview(btn)
                continueButton = btn
                selectedEpisode = rec.index
            }
        }

        // 立即播放
        let play = PrimaryButton(title: "立即播放", icon: "play.fill")
        play.heightAnchor.constraint(equalToConstant: 52).isActive = true
        play.addTarget(self, action: #selector(tapPlay), for: .touchUpInside)
        stack.addArrangedSubview(play)
        playButton = play

        // 简介
        let content = API.text(d["vod_content"])
        if !content.isEmpty {
            let card = GlassView(tone: .regular, radius: 20)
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
            lab.numberOfLines = 4
            lab.lineBreakMode = .byTruncatingTail
            box.addArrangedSubview(lab)
            descLabel = lab

            let more = UIButton(type: .system)
            more.setTitle("展开全部", for: .normal)
            more.titleLabel?.font = Theme.font(12, .semibold)
            more.setTitleColor(Theme.accent, for: .normal)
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

        if sources.isEmpty {
            stack.addArrangedSubview(sectionTitle("播放列表"))
            let e = UILabel()
            e.text = "该内容暂无可用播放源"
            e.font = Theme.font(12.5)
            e.textColor = Theme.faint
            stack.addArrangedSubview(e)
            play.isEnabled = false
            play.alpha = 0.45
            return
        }

        if sources.count > 1 {
            let box = UIStackView()
            box.axis = .vertical
            box.spacing = 8
            box.addArrangedSubview(sectionTitle("播放源"))
            let bar = ChipBar(style: .soft)
            bar.setItems(sources.map { DetailViewController.sourceLabel($0.playerId) }, selected: sourceIndex)
            bar.onSelect = { [weak self] idx in
                guard let self = self else { return }
                self.sourceIndex = max(0, min(idx, self.sources.count - 1))
                self.selectedEpisode = -1
                self.reloadEpisodes()
            }
            box.addArrangedSubview(bar)
            sourceBar = bar
            stack.addArrangedSubview(box)
        }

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
        reloadEpisodes()
        scheduleAutoPlay()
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
        let src = sources[sourceIndex]
        guard index >= 0, index < src.episodes.count else { return }

        selectedEpisode = index
        episodeCollection?.reloadData()

        let session = PlaySession(vodId: vodId,
                                  vodName: fallbackName,
                                  pic: currentPic,
                                  playerId: src.playerId,
                                  sourceIndex: sourceIndex,
                                  episodes: src.episodes,
                                  index: index)
        playInline(session, startAt: startAt)
    }

    // MARK: - 内嵌播放（不再单独开一个页面）

    private func playInline(_ session: PlaySession, startAt: Double) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Log.write("audio session err: \(error.localizedDescription)")
        }

        if let p = inlinePlayer {
            p.load(session: session, startAt: startAt)
            if p.parent == nil { attachInline(p) }
            showPlayerBox(true)
            return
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
        inlinePlayer = p
        attachInline(p)
        showPlayerBox(true)
    }

    private func attachInline(_ p: PlayerViewController) {
        p.mode = .inline
        p.isTransitioning = true
        p.view.removeFromSuperview()
        if p.parent == nil {
            addChild(p)
        }
        playerBox.addSubview(p.view)
        p.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.deactivate(playerCons)
        playerCons = [
            p.view.topAnchor.constraint(equalTo: playerBox.topAnchor),
            p.view.leadingAnchor.constraint(equalTo: playerBox.leadingAnchor),
            p.view.trailingAnchor.constraint(equalTo: playerBox.trailingAnchor),
            p.view.bottomAnchor.constraint(equalTo: playerBox.bottomAnchor)
        ]
        NSLayoutConstraint.activate(playerCons)
        p.didMove(toParent: self)
        p.applyMode()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { p.isTransitioning = false }
    }

    private func detachInline(_ p: PlayerViewController) {
        p.isTransitioning = true
        // 关键：把贴在播放器容器上的约束一起解掉，否则重新呈现时视图会被拉回左上角
        NSLayoutConstraint.deactivate(playerCons)
        playerCons = []
        p.view.removeFromSuperview()
        if p.parent === self {
            p.willMove(toParent: nil)
            p.removeFromParent()
        }
    }

    private func showPlayerBox(_ show: Bool) {
        guard playerVisible != show else { return }
        playerVisible = show
        let h = floor(UIScreen.main.bounds.width * 9 / 16)
        view.layoutIfNeeded()
        let safeTop = view.safeAreaInsets.top > 1 ? view.safeAreaInsets.top : 47
        let inset = show ? (safeTop + h) : 0
        playerBox.isHidden = !show
        playerHeightC?.constant = show ? h : 0
        scroll.contentInset.top = inset
        scroll.scrollIndicatorInsets.top = inset
        backButton.isHidden = show
        topFade.isHidden = show
        UIView.animate(withDuration: 0.28) { self.view.layoutIfNeeded() }
        if show {
            scroll.setContentOffset(CGPoint(x: 0, y: -inset), animated: true)
        } else {
            scroll.setContentOffset(.zero, animated: true)
        }
    }

    /// 内嵌 ↔ 全屏
    private func toggleFullscreen(_ p: PlayerViewController) {
        if p.presentingViewController != nil {
            p.isTransitioning = true
            p.dismiss(animated: true) { [weak self] in
                guard let self = self else { return }
                self.attachInline(p)
                self.showPlayerBox(true)
            }
            return
        }
        detachInline(p)
        p.mode = .fullscreen
        p.applyMode()
        p.modalPresentationStyle = .fullScreen
        p.modalTransitionStyle = .crossDissolve
        present(p, animated: true) {
            p.isTransitioning = false
            p.applyMode()
        }
    }

    /// 收起播放器
    private func closePlayer(_ p: PlayerViewController) {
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
