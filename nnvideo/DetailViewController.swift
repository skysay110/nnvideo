import UIKit

/// 详情页：封面/信息/简介/播放源/选集，点集数直接调系统播放器
final class DetailViewController: UIViewController {

    private let vodId: String
    private let topBar = UIView()
    private let titleLabel = UILabel()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let tipLabel = UILabel()

    private var vodName = ""
    private var sources: [PlaySource] = []
    private var sourceIndex = 0
    private var selectedEpisode = -1
    private var episodeCollection: UICollectionView?
    private var episodeHeight: NSLayoutConstraint?
    private var descLabel: UILabel?
    private var descMore: UIButton?
    private var descOpen = false

    init(vodId: String) {
        self.vodId = vodId
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildChrome()
        loadDetail()
    }

    // MARK: - 骨架

    private func buildChrome() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        let back = UIButton(type: .system)
        back.setTitle("‹", for: .normal)
        back.titleLabel?.font = Theme.font(26)
        back.setTitleColor(Theme.txt, for: .normal)
        back.addTarget(self, action: #selector(goBack), for: .touchUpInside)
        back.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(back)

        titleLabel.font = Theme.font(15, .semibold)
        titleLabel.textColor = Theme.txt
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(titleLabel)

        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        tipLabel.font = Theme.font(12.5)
        tipLabel.textColor = .white
        tipLabel.textAlignment = .center
        tipLabel.numberOfLines = 0
        tipLabel.backgroundColor = UIColor(white: 0, alpha: 0.85)
        tipLabel.layer.cornerRadius = 10
        tipLabel.clipsToBounds = true
        tipLabel.isHidden = true
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tipLabel)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: g.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 44),

            back.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 8),
            back.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            back.widthAnchor.constraint(equalToConstant: 34),

            titleLabel.leadingAnchor.constraint(equalTo: back.trailingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            scroll.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -40),

            tipLabel.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 14),
            tipLabel.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -14),
            tipLabel.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 6)
        ])
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    // MARK: - 数据

    private func loadDetail() {
        showTip("加载中…")
        API.shared.get("/detail?vod_id=\(Query.encode(vodId))") { [weak self] obj in
            guard let self = self else { return }
            self.hideTip()
            guard let d = obj?["data"] as? [String: Any] else {
                self.showTip("加载失败，下拉返回重试")
                return
            }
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
        selectedEpisode = -1

        vodName = API.text(d["vod_name"])
        titleLabel.text = vodName
        sources = DetailViewController.parseSources(d)
        sourceIndex = 0

        // 头部
        let head = UIView()

        let poster = UIImageView()
        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = 8
        poster.backgroundColor = Theme.line
        poster.translatesAutoresizingMaskIntoConstraints = false
        head.addSubview(poster)
        ImageStore.shared.image(for: API.text(d["vod_pic"])) { img in
            poster.image = img
        }

        let meta = UIStackView()
        meta.axis = .vertical
        meta.spacing = 5
        meta.translatesAutoresizingMaskIntoConstraints = false
        head.addSubview(meta)

        let name = UILabel()
        name.text = vodName
        name.font = Theme.font(16, .semibold)
        name.textColor = Theme.txt
        name.numberOfLines = 2
        meta.addArrangedSubview(name)

        var bits: [String] = []
        for k in ["vod_year", "vod_area", "vod_remarks"] where !API.text(d[k]).isEmpty {
            bits.append(API.text(d[k]))
        }
        let metaLabel = UILabel()
        metaLabel.text = bits.joined(separator: " · ")
        metaLabel.font = Theme.font(12)
        metaLabel.textColor = Theme.dim
        metaLabel.numberOfLines = 0
        meta.addArrangedSubview(metaLabel)

        let score = API.text(d["vod_douban_score"])
        if !score.isEmpty && score != "0" && score != "0.0" {
            let s = UILabel()
            s.text = "评分 " + score
            s.font = Theme.font(12.5, .semibold)
            s.textColor = Theme.gold
            meta.addArrangedSubview(s)
        }

        let total = API.text(d["vod_total"])
        if !total.isEmpty {
            let t = UILabel()
            t.text = "共 \(total) 集"
            t.font = Theme.font(12)
            t.textColor = Theme.dim
            meta.addArrangedSubview(t)
        }

        let actor = API.text(d["vod_actor"])
        if !actor.isEmpty {
            let a = UILabel()
            a.text = "主演：" + String(actor.prefix(60))
            a.font = Theme.font(11.5)
            a.textColor = Theme.dim
            a.numberOfLines = 2
            meta.addArrangedSubview(a)
        }

        NSLayoutConstraint.activate([
            poster.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            poster.topAnchor.constraint(equalTo: head.topAnchor),
            poster.bottomAnchor.constraint(equalTo: head.bottomAnchor),
            poster.widthAnchor.constraint(equalToConstant: 100),
            poster.heightAnchor.constraint(equalToConstant: 150),

            meta.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 12),
            meta.trailingAnchor.constraint(equalTo: head.trailingAnchor),
            meta.topAnchor.constraint(equalTo: head.topAnchor),
            meta.bottomAnchor.constraint(lessThanOrEqualTo: head.bottomAnchor)
        ])
        stack.addArrangedSubview(head)

        // 简介
        let content = API.text(d["vod_content"])
        if !content.isEmpty {
            let box = UIStackView()
            box.axis = .vertical
            box.spacing = 6
            box.addArrangedSubview(sectionTitle("简介"))

            let lab = UILabel()
            lab.text = content
            lab.font = Theme.font(12.5)
            lab.textColor = Theme.body
            lab.numberOfLines = 5
            box.addArrangedSubview(lab)
            descLabel = lab

            let more = UIButton(type: .system)
            more.setTitle("展开全部", for: .normal)
            more.titleLabel?.font = Theme.font(12.5)
            more.setTitleColor(Theme.accent, for: .normal)
            more.contentHorizontalAlignment = .left
            more.addTarget(self, action: #selector(toggleDesc), for: .touchUpInside)
            box.addArrangedSubview(more)
            descMore = more

            stack.addArrangedSubview(box)
        }

        // 播放源 + 选集
        stack.addArrangedSubview(sectionTitle("播放源"))
        if sources.isEmpty {
            let e = UILabel()
            e.text = "该内容暂无可用播放源"
            e.font = Theme.font(12.5)
            e.textColor = Theme.dim
            stack.addArrangedSubview(e)
            return
        }

        let bar = ChipBar()
        bar.setItems(sources.map { DetailViewController.sourceLabel($0.playerId) }, selected: 0)
        bar.onSelect = { [weak self] idx in
            guard let self = self else { return }
            self.sourceIndex = max(0, min(idx, self.sources.count - 1))
            self.selectedEpisode = -1
            self.reloadEpisodes()
        }
        stack.addArrangedSubview(bar)

        let cv = UICollectionView(frame: .zero, collectionViewLayout: episodeFlow())
        cv.backgroundColor = .clear
        cv.isScrollEnabled = false
        cv.dataSource = self
        cv.delegate = self
        cv.register(EpisodeCell.self, forCellWithReuseIdentifier: EpisodeCell.reuseID)
        cv.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(cv)
        episodeCollection = cv
        episodeHeight = cv.heightAnchor.constraint(equalToConstant: 40)
        episodeHeight?.isActive = true

        reloadEpisodes()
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
        bar.layer.cornerRadius = 1.5
        bar.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(bar)

        let lab = UILabel()
        lab.text = text
        lab.font = Theme.font(13.5, .semibold)
        lab.textColor = Theme.txt
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            bar.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            bar.widthAnchor.constraint(equalToConstant: 3),
            bar.heightAnchor.constraint(equalToConstant: 13),

            lab.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 6),
            lab.topAnchor.constraint(equalTo: box.topAnchor),
            lab.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            lab.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor)
        ])
        return box
    }

    @objc private func toggleDesc() {
        guard let lab = descLabel else { return }
        descOpen.toggle()
        lab.numberOfLines = descOpen ? 0 : 5
        descMore?.setTitle(descOpen ? "收起" : "展开全部", for: .normal)
    }

    // MARK: - 提示

    private func showTip(_ text: String) {
        tipLabel.text = "  \(text)  "
        tipLabel.isHidden = false
    }

    private func hideTip() {
        tipLabel.isHidden = true
    }

    private func flashTip(_ text: String) {
        showTip(text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            self?.hideTip()
        }
    }

    // MARK: - 播放

    private func play(_ index: Int) {
        guard sourceIndex < sources.count else { return }
        let src = sources[sourceIndex]
        guard index >= 0, index < src.episodes.count else { return }
        selectedEpisode = index
        episodeCollection?.reloadData()

        let ep = src.episodes[index]
        let title = vodName.isEmpty ? ep.name : vodName + " · " + ep.name
        showTip("正在解析播放地址…")

        PlayResolver.shared.resolve(playerId: src.playerId, epUrl: ep.url) { [weak self] url, via in
            guard let self = self else { return }
            guard let url = url else {
                self.flashTip("这个源暂时播不了（\(via)）")
                return
            }
            self.hideTip()
            Log.write("play via \(via)")
            PlayerHost.shared.play(url: url, title: title)
        }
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

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = collectionView.bounds.width
        let itemW = floor((w - 24) / 4)
        return CGSize(width: itemW, height: 40)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        play(indexPath.item)
    }
}
