import UIKit

/// 榜单条目：列表接口里的原始字段（排名、标签、简介、演员）
struct RankItem {
    var id: String
    var name: String
    var pic: String
    var remarks: String
    var score: String
    var year: String
    var area: String
    var kind: String
    var blurb: String
    var actor: String
}

/// 榜单页：电影榜 / 热剧榜 / 综艺榜 / 动漫榜 / 短剧榜，按站内热度排序
final class RankViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let catBar = TextTabBar()
    private let note = UILabel()
    private let modeBox = UIView()
    private let verticalTag = UILabel()
    private let horizontalTag = UILabel()
    private let table = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var plan: [(String, String)] = [("电影榜", "1"), ("热剧榜", "2"), ("综艺榜", "3"),
                                            ("动漫榜", "4"), ("短剧榜", "5")]
    private var typeIndex = 0
    private var landscape = false
    private var items: [RankItem] = []
    private var page = 1
    private var loading = false
    private var hasMore = true
    private var token = 0
    private var started = false

    /// 每个榜各自记住已加载的内容和滚动位置，切回来直接还原，不再重新请求
    private struct TabState {
        var items: [RankItem] = []
        var page = 1
        var hasMore = true
        var loaded = false
        var offset: CGFloat = 0
    }
    private var states: [String: TabState] = [:]

    private var currentKey: String {
        guard !plan.isEmpty else { return "1" }
        return plan[min(typeIndex, plan.count - 1)].1
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        build()
        loadTypes()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                              name: .nnScrollToTop, object: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    @objc private func onScrollTop() {
        table.setContentOffset(CGPoint(x: 0, y: 0), animated: true)
    }

    private func build() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        catBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catBar)
        catBar.setItems(plan.map { $0.0 }, selected: 0)
        catBar.onSelect = { [weak self] idx in
            guard let self = self, idx >= 0, idx < self.plan.count else { return }
            if idx != self.typeIndex {
                self.saveTab(self.currentKey)
                self.typeIndex = idx
            }
            self.showTab()
        }

        note.text = "根据当前热度整理 不定时更新"
        note.font = Theme.font(13.5, .semibold)
        note.textColor = .white
        note.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(note)

        modeBox.backgroundColor = UIColor(white: 1, alpha: 0.10)
        modeBox.layer.cornerRadius = 17
        modeBox.layer.cornerCurve = .continuous
        modeBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeBox)

        for (tag, title) in [(verticalTag, "竖图"), (horizontalTag, "横图")] {
            tag.text = title
            tag.textAlignment = .center
            tag.font = Theme.font(13, .semibold)
            tag.isUserInteractionEnabled = true
            tag.layer.cornerRadius = 14
            tag.layer.cornerCurve = .continuous
            tag.clipsToBounds = true
            tag.translatesAutoresizingMaskIntoConstraints = false
            modeBox.addSubview(tag)
            tag.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(modeTap(_:))))
        }
        paintMode()

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 128, right: 0)
        table.dataSource = self
        table.delegate = self
        table.rowHeight = RankCardCell.rowHeight(landscape: false)
        table.estimatedRowHeight = 196
        table.register(RankCardCell.self, forCellReuseIdentifier: RankCardCell.reuseID)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)

        // 左右滑动切榜，和首页一样
        for dir in [UISwipeGestureRecognizer.Direction.left, .right] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(swipeTab(_:)))
            g.direction = dir
            table.addGestureRecognizer(g)
        }

        spinner.color = UIColor(white: 1, alpha: 0.6)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            aurora.topAnchor.constraint(equalTo: view.topAnchor),
            aurora.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            aurora.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            aurora.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            catBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            catBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            catBar.heightAnchor.constraint(equalToConstant: 46),

            note.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            note.topAnchor.constraint(equalTo: catBar.bottomAnchor, constant: 16),

            modeBox.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            modeBox.centerYAnchor.constraint(equalTo: note.centerYAnchor),
            modeBox.widthAnchor.constraint(equalToConstant: 108),
            modeBox.heightAnchor.constraint(equalToConstant: 34),

            verticalTag.leadingAnchor.constraint(equalTo: modeBox.leadingAnchor, constant: 3),
            verticalTag.centerYAnchor.constraint(equalTo: modeBox.centerYAnchor),
            verticalTag.widthAnchor.constraint(equalToConstant: 50),
            verticalTag.heightAnchor.constraint(equalToConstant: 28),

            horizontalTag.trailingAnchor.constraint(equalTo: modeBox.trailingAnchor, constant: -3),
            horizontalTag.centerYAnchor.constraint(equalTo: modeBox.centerYAnchor),
            horizontalTag.widthAnchor.constraint(equalToConstant: 50),
            horizontalTag.heightAnchor.constraint(equalToConstant: 28),

            note.trailingAnchor.constraint(lessThanOrEqualTo: modeBox.leadingAnchor, constant: -8),

            table.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: table.topAnchor, constant: 40)
        ])

        showTab()
    }

    @objc private func swipeTab(_ g: UISwipeGestureRecognizer) {
        let step = g.direction == .left ? 1 : -1
        let next = typeIndex + step
        guard next >= 0, next < plan.count else { return }
        saveTab(currentKey)
        typeIndex = next
        catBar.select(next)
        showTab()
        // 轻微滑入，提示已经切榜
        table.transform = CGAffineTransform(translationX: CGFloat(step) * 46, y: 0)
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.table.transform = .identity
        }
    }

    private func paintMode() {
        for (tag, on) in [(verticalTag, !landscape), (horizontalTag, landscape)] {
            tag.textColor = on ? .black : UIColor(white: 1, alpha: 0.6)
            tag.backgroundColor = on ? Theme.green : .clear
            tag.font = Theme.font(13, on ? .bold : .semibold)
        }
    }

    @objc private func modeTap(_ g: UITapGestureRecognizer) {
        let want = (g.view === horizontalTag)
        guard want != landscape else { return }
        landscape = want
        paintMode()
        table.rowHeight = RankCardCell.rowHeight(landscape: want)
        table.reloadData()
    }

    /// 榜单分类跟着 /types 走，和首页分类条保持一致
    private func loadTypes() {
        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            let arr = obj?["data"] as? [[String: Any]] ?? []
            let list = arr.compactMap { t -> (String, String)? in
                let tid = API.text(t["type_id"])
                let name = API.text(t["type_name"])
                guard !tid.isEmpty, !name.isEmpty else { return nil }
                return (name + "榜", tid)
            }
            guard list.count > 1 else { return }
            self.plan = list
            self.states.removeAll()
            self.typeIndex = min(self.typeIndex, list.count - 1)
            self.catBar.setItems(list.map { $0.0 }, selected: self.typeIndex)
            self.showTab()
        }
    }

    /// 记下当前榜的内容和位置
    private func saveTab(_ key: String) {
        states[key] = TabState(items: items, page: page, hasMore: hasMore,
                               loaded: started, offset: table.contentOffset.y)
    }

    /// 切到当前 tab：有缓存就还原，没有才请求
    private func showTab() {
        let key = currentKey
        if let st = states[key], st.loaded {
            token += 1
            loading = false
            items = st.items
            page = st.page
            hasMore = st.hasMore
            started = true
            spinner.stopAnimating()
            table.reloadData()
            table.layoutIfNeeded()
            let minY = -table.adjustedContentInset.top
            let maxY = max(minY, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom)
            table.setContentOffset(CGPoint(x: 0, y: min(max(st.offset, minY), maxY)), animated: false)
            return
        }
        token += 1
        page = 1
        loading = false
        hasMore = true
        items.removeAll()
        table.reloadData()
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
        loadPage()
    }

    private func loadPage() {
        guard !loading, hasMore else { return }
        loading = true
        token += 1
        let my = token
        let current = page
        let tid = plan[min(typeIndex, plan.count - 1)].1
        spinner.startAnimating()
        let path = "/rank?order=day&type_id=\(Query.encode(tid))&page=\(current)"
        API.shared.get(path) { [weak self] obj in
            guard let self = self, my == self.token else { return }
            self.loading = false
            self.spinner.stopAnimating()
            guard let obj = obj, let arr = obj["data"] as? [[String: Any]] else { return }
            let list = arr.map { v -> RankItem in
                var blurb = API.text(v["vod_blurb"])
                if blurb.isEmpty {
                    blurb = API.text(v["vod_content"])
                        .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                }
                return RankItem(id: API.text(v["vod_id"]),
                                name: API.text(v["vod_name"]),
                                pic: API.text(v["vod_pic"]),
                                remarks: API.text(v["vod_remarks"]),
                                score: API.text(v["vod_douban_score"]),
                                year: API.text(v["vod_year"]),
                                area: API.text(v["vod_area"]),
                                kind: API.text(v["vod_class"]),
                                blurb: blurb.trimmingCharacters(in: .whitespacesAndNewlines),
                                actor: API.text(v["vod_actor"]))
            }
            if current == 1 {
                self.items = list
            } else {
                let exist = Set(self.items.map { $0.id })
                self.items += list.filter { !exist.contains($0.id) }
            }
            self.page = current + 1
            self.hasMore = list.count >= 15
            self.started = true
            self.table.reloadData()
            // 请求回来立刻写进缓存，切走再切回来直接还原，不再重新拉
            self.saveTab(tid)
        }
    }
}

extension RankViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RankCardCell.reuseID, for: indexPath) as! RankCardCell
        cell.bind(items[indexPath.row], rank: indexPath.row + 1, landscape: landscape)
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return RankCardCell.rowHeight(landscape: landscape)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
        navigationController?.pushViewController(vc, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let total = scrollView.contentSize.height
        if total > 0 && scrollView.contentOffset.y + scrollView.bounds.height > total - 700 {
            loadPage()
        }
    }
}

/// 榜单卡片：排名角标 + 海报 + 标题 + 标签 + 简介 + 主演（固定高度，避免自适应错乱）
final class RankCardCell: UITableViewCell {

    static let reuseID = "RankCardCell"
    static func rowHeight(landscape: Bool) -> CGFloat { landscape ? 150 : 196 }

    private let card = UIView()
    private let thumb = UIImageView()
    private let fade = GradientView(colors: [UIColor(white: 0, alpha: 0), UIColor(white: 0, alpha: 0.85)])
    private let remark = UILabel()
    private let rankBox = UILabel()
    private let nameLabel = UILabel()
    private let flame = UIImageView()
    private let tagRow = UIStackView()
    private let desc = UILabel()
    private let actors = UILabel()
    private var thumbWidth: NSLayoutConstraint?
    private var thumbHeight: NSLayoutConstraint?
    private var currentKey = ""

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.backgroundColor = .clear
        contentView.clipsToBounds = true

        card.backgroundColor = UIColor(white: 1, alpha: 0.055)
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(white: 1, alpha: 0.05).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)

        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.surface
        thumb.layer.cornerRadius = 10
        thumb.layer.cornerCurve = .continuous
        thumb.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(thumb)

        fade.layer.cornerRadius = 10
        fade.layer.cornerCurve = .continuous
        fade.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        fade.clipsToBounds = true
        fade.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(fade)

        remark.font = Theme.font(10.5, .medium)
        remark.textColor = .white
        remark.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(remark)

        rankBox.font = Theme.numFont(12.5, .heavy)
        rankBox.textColor = .black
        rankBox.textAlignment = .center
        rankBox.layer.cornerRadius = 8
        rankBox.layer.cornerCurve = .continuous
        rankBox.clipsToBounds = true
        rankBox.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rankBox)

        nameLabel.font = Theme.font(16.5, .bold)
        nameLabel.textColor = .white
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        flame.image = UIImage(systemName: "flame.fill")
        flame.tintColor = Theme.green
        flame.contentMode = .scaleAspectFit
        flame.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(flame)

        tagRow.axis = .horizontal
        tagRow.spacing = 6
        tagRow.alignment = .center
        tagRow.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tagRow)

        desc.font = Theme.font(11.5)
        desc.textColor = UIColor(white: 1, alpha: 0.55)
        desc.numberOfLines = 3
        desc.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        desc.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(desc)

        actors.font = Theme.font(11)
        actors.textColor = UIColor(white: 1, alpha: 0.42)
        actors.numberOfLines = 1
        actors.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(actors)

        thumbWidth = thumb.widthAnchor.constraint(equalToConstant: 100)
        thumbHeight = thumb.heightAnchor.constraint(equalToConstant: 150)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),

            thumb.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            thumb.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            thumbWidth!, thumbHeight!,

            fade.leadingAnchor.constraint(equalTo: thumb.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: thumb.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: thumb.bottomAnchor),
            fade.heightAnchor.constraint(equalToConstant: 46),

            remark.leadingAnchor.constraint(equalTo: thumb.leadingAnchor, constant: 7),
            remark.trailingAnchor.constraint(lessThanOrEqualTo: thumb.trailingAnchor, constant: -5),
            remark.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -5),

            rankBox.leadingAnchor.constraint(equalTo: thumb.leadingAnchor),
            rankBox.topAnchor.constraint(equalTo: thumb.topAnchor),
            rankBox.widthAnchor.constraint(equalToConstant: 28),
            rankBox.heightAnchor.constraint(equalToConstant: 24),

            nameLabel.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: 12),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(equalTo: flame.leadingAnchor, constant: -8),

            flame.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            flame.centerYAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor, constant: -6),
            flame.widthAnchor.constraint(equalToConstant: 17),
            flame.heightAnchor.constraint(equalToConstant: 17),

            tagRow.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            tagRow.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 7),
            tagRow.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -12),
            tagRow.heightAnchor.constraint(equalToConstant: 20),

            desc.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            desc.topAnchor.constraint(equalTo: tagRow.bottomAnchor, constant: 6),
            desc.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),

            actors.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            actors.topAnchor.constraint(equalTo: desc.bottomAnchor, constant: 6),
            actors.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            actors.bottomAnchor.constraint(lessThanOrEqualTo: card.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ item: RankItem, rank: Int, landscape: Bool) {
        rankBox.text = "\(rank)"
        if rank == 1 {
            rankBox.backgroundColor = Theme.green
            rankBox.textColor = .black
        } else if rank <= 3 {
            rankBox.backgroundColor = Theme.gold
            rankBox.textColor = .black
        } else {
            rankBox.backgroundColor = UIColor(white: 1, alpha: 0.18)
            rankBox.textColor = .white
        }

        // 竖图 / 横图 两种海报比例
        if landscape {
            thumbWidth?.constant = 148
            thumbHeight?.constant = 84
            thumb.layer.cornerRadius = 8
            fade.layer.cornerRadius = 8
            desc.numberOfLines = 2
        } else {
            thumbWidth?.constant = 100
            thumbHeight?.constant = 150
            thumb.layer.cornerRadius = 10
            fade.layer.cornerRadius = 10
            desc.numberOfLines = 3
        }

        nameLabel.text = item.name
        remark.text = item.remarks
        remark.isHidden = item.remarks.isEmpty
        desc.text = item.blurb
        actors.text = item.actor.isEmpty ? "" : "主演：\(item.actor)"

        for v in tagRow.arrangedSubviews {
            tagRow.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        var tags: [(String, Bool)] = []
        if !item.year.isEmpty { tags.append((item.year, true)) }
        if !item.area.isEmpty { tags.append((item.area, false)) }
        for kind in item.kind.split(separator: "/").prefix(3) {
            let t = kind.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { tags.append((t, false)) }
        }
        for (text, hot) in tags.prefix(4) {
            let chip = UILabel()
            chip.text = "  \(text)  "
            chip.font = Theme.font(10.5, .medium)
            chip.textColor = hot ? .black : UIColor(white: 1, alpha: 0.78)
            chip.backgroundColor = hot ? Theme.green : UIColor(white: 1, alpha: 0.12)
            chip.layer.cornerRadius = 5
            chip.layer.cornerCurve = .continuous
            chip.clipsToBounds = true
            chip.translatesAutoresizingMaskIntoConstraints = false
            chip.heightAnchor.constraint(equalToConstant: 20).isActive = true
            chip.setContentHuggingPriority(.required, for: .horizontal)
            chip.setContentCompressionResistancePriority(.required, for: .horizontal)
            tagRow.addArrangedSubview(chip)
        }

        let key = item.pic
        guard key != currentKey else { return }
        currentKey = key
        if let cached = ImageStore.shared.cached(key) {
            thumb.image = cached
            return
        }
        thumb.image = nil
        ImageStore.shared.image(for: key) { [weak self] img in
            guard let self = self, self.currentKey == key else { return }
            self.thumb.image = img
        }
    }
}
