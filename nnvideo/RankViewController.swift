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
/// 每个榜是独立的横向分页，和首页一样：跟手滑、切回来不重新请求
final class RankViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let catBar = TextTabBar()
    private let note = UILabel()
    private let modeBox = UIView()
    private let verticalTag = UILabel()
    private let horizontalTag = UILabel()
    /// 竖图/横图 那个会滑过去的绿块
    private let modePill = UIView()
    private var modePillLeading: NSLayoutConstraint?
    private let pager = UIScrollView()

    private var plan: [(String, String)] = [("电影榜", "1"), ("热剧榜", "2"), ("综艺榜", "3"),
                                            ("动漫榜", "4"), ("短剧榜", "5")]
    private var pages: [Int: RankPage] = [:]
    private var typeIndex = 0
    private var landscape = false
    private var lastWidth: CGFloat = 0
    private var programmatic = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        build()
        loadTypes()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                              name: .nnScrollToTop, object: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = pager.bounds.width
        guard w > 1 else { return }
        layoutPages(width: w)
        if abs(w - lastWidth) > 0.5 {
            lastWidth = w
            pager.setContentOffset(CGPoint(x: CGFloat(typeIndex) * w, y: 0), animated: false)
        }
    }

    @objc private func onScrollTop() {
        pages[typeIndex]?.scrollToTop()
    }

    private func build() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        catBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catBar)
        catBar.setItems(plan.map { $0.0 }, selected: 0)
        catBar.onSelect = { [weak self] idx in
            self?.selectTab(idx)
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

        modePill.backgroundColor = Theme.green
        modePill.layer.cornerRadius = 14
        modePill.layer.cornerCurve = .continuous
        modePill.translatesAutoresizingMaskIntoConstraints = false
        modeBox.addSubview(modePill)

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

        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.showsVerticalScrollIndicator = false
        pager.alwaysBounceHorizontal = true
        pager.alwaysBounceVertical = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.clipsToBounds = true
        pager.delegate = self
        pager.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pager)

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

            modePill.centerYAnchor.constraint(equalTo: modeBox.centerYAnchor),
            modePill.widthAnchor.constraint(equalToConstant: 50),
            modePill.heightAnchor.constraint(equalToConstant: 28),

            verticalTag.leadingAnchor.constraint(equalTo: modeBox.leadingAnchor, constant: 3),
            verticalTag.centerYAnchor.constraint(equalTo: modeBox.centerYAnchor),
            verticalTag.widthAnchor.constraint(equalToConstant: 50),
            verticalTag.heightAnchor.constraint(equalToConstant: 28),

            horizontalTag.trailingAnchor.constraint(equalTo: modeBox.trailingAnchor, constant: -3),
            horizontalTag.centerYAnchor.constraint(equalTo: modeBox.centerYAnchor),
            horizontalTag.widthAnchor.constraint(equalToConstant: 50),
            horizontalTag.heightAnchor.constraint(equalToConstant: 28),

            note.trailingAnchor.constraint(lessThanOrEqualTo: modeBox.leadingAnchor, constant: -8),

            pager.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
            pager.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        modePillLeading = modePill.leadingAnchor.constraint(equalTo: modeBox.leadingAnchor,
                                                            constant: landscape ? 55 : 3)
        modePillLeading?.isActive = true

        _ = ensurePage(0)
        pages[0]?.start()
    }

    // MARK: - 分页

    private func layoutPages(width: CGFloat) {
        guard width > 1 else { return }
        pager.contentSize = CGSize(width: width * CGFloat(max(1, plan.count)), height: pager.bounds.height)
        for (i, page) in pages {
            page.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: pager.bounds.height)
        }
    }

    @discardableResult
    private func ensurePage(_ index: Int) -> RankPage? {
        guard index >= 0, index < plan.count else { return nil }
        if let p = pages[index] { return p }

        let page = RankPage(typeId: plan[index].1)
        page.isLandscape = landscape
        page.onOpen = { [weak self] item in
            guard let self = self else { return }
            let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
            self.navigationController?.pushViewController(vc, animated: true)
        }
        page.translatesAutoresizingMaskIntoConstraints = true
        page.frame = CGRect(x: CGFloat(index) * pager.bounds.width, y: 0,
                            width: pager.bounds.width, height: pager.bounds.height)
        page.autoresizingMask = []
        pager.addSubview(page)
        pages[index] = page
        layoutPages(width: pager.bounds.width)
        return page
    }

    private func selectTab(_ index: Int) {
        guard index >= 0, index < plan.count else { return }
        typeIndex = index
        catBar.select(index)
        ensurePage(index)?.start()
        let w = pager.bounds.width
        guard w > 1 else { return }
        programmatic = true
        pager.setContentOffset(CGPoint(x: CGFloat(index) * w, y: 0), animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.programmatic = false
            self?.syncFromPager()
        }
    }

    private func syncFromPager() {
        let w = pager.bounds.width
        guard w > 1, !plan.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        guard idx >= 0, idx < plan.count else { return }
        if idx != typeIndex {
            typeIndex = idx
            ensurePage(idx)?.start()
        }
        catBar.select(idx)
    }

    // MARK: - 竖图 / 横图

    private func paintMode(animated: Bool = false) {
        let apply = {
            self.modePillLeading?.constant = self.landscape ? 55 : 3
            for (tag, on) in [(self.verticalTag, !self.landscape), (self.horizontalTag, self.landscape)] {
                tag.textColor = on ? .black : UIColor(white: 1, alpha: 0.6)
                tag.font = Theme.font(13, on ? .bold : .semibold)
            }
            self.modeBox.layoutIfNeeded()
        }
        if animated {
            UIView.animate(withDuration: 0.26, delay: 0, usingSpringWithDamping: 0.9,
                           initialSpringVelocity: 0.4, options: [.curveEaseOut], animations: apply)
        } else {
            apply()
        }
    }

    @objc private func modeTap(_ g: UITapGestureRecognizer) {
        let want = (g.view === horizontalTag)
        guard want != landscape else { return }
        landscape = want
        paintMode(animated: true)
        // 列表跟着淡入淡出换比例，不硬切
        UIView.animate(withDuration: 0.12) {
            for (_, page) in self.pages { page.alpha = 0.55 }
        } completion: { _ in
            for (_, page) in self.pages { page.isLandscape = want }
            UIView.animate(withDuration: 0.26, delay: 0.02, options: [.curveEaseOut]) {
                for (_, page) in self.pages { page.alpha = 1 }
            }
        }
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
            for (_, page) in self.pages { page.removeFromSuperview() }
            self.pages.removeAll()
            self.typeIndex = 0
            self.catBar.setItems(list.map { $0.0 }, selected: 0)
            self.pager.setContentOffset(.zero, animated: false)
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
            self.ensurePage(0)?.start()
        }
    }
}

// MARK: - 分页手势

extension RankViewController: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, !programmatic else { return }
        let w = pager.bounds.width
        guard w > 1, !plan.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        if idx >= 0, idx < plan.count {
            ensurePage(idx)?.start()
            if catBar.selectedIndex != idx {
                typeIndex = idx
                catBar.select(idx, animated: false)
            }
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        syncFromPager()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        programmatic = false
        syncFromPager()
    }
}

// MARK: - 单个榜的分页内容

/// 一个榜 = 一个表格，自己的数据、页码、滚动位置都自己留着
final class RankPage: UIView, UITableViewDataSource, UITableViewDelegate {

    private let table = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let typeId: String
    private var items: [RankItem] = []
    private var page = 1
    private var loading = false
    private var hasMore = true
    private var token = 0
    private var loaded = false

    var onOpen: ((RankItem) -> Void)?

    init(typeId: String) {
        self.typeId = typeId
        super.init(frame: .zero)
        backgroundColor = .clear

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
        addSubview(table)

        spinner.color = UIColor(white: 1, alpha: 0.6)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: topAnchor),
            table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor),
            table.bottomAnchor.constraint(equalTo: bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.topAnchor.constraint(equalTo: topAnchor, constant: 46)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isLandscape = false {
        didSet {
            guard isLandscape != oldValue else { return }
            table.rowHeight = RankCardCell.rowHeight(landscape: isLandscape)
            table.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
            UIView.transition(with: table, duration: 0.26,
                              options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.table.reloadData()
            }
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9,
                           initialSpringVelocity: 0.2, options: [.curveEaseOut]) {
                self.table.transform = .identity
            }
        }
    }

    /// 第一次露出时才请求，来回切不会重拉
    func start() {
        guard !loaded, !loading else { return }
        loadPage()
    }

    func scrollToTop() {
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: true)
    }

    private func loadPage() {
        guard !loading, hasMore else { return }
        loading = true
        token += 1
        let my = token
        let current = page
        spinner.startAnimating()
        let path = "/rank?order=day&type_id=\(Query.encode(typeId))&page=\(current)"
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
            self.loaded = true
            self.table.reloadData()
        }
    }

    // MARK: 表格

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RankCardCell.reuseID, for: indexPath) as! RankCardCell
        cell.bind(items[indexPath.row], rank: indexPath.row + 1, landscape: isLandscape)
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return RankCardCell.rowHeight(landscape: isLandscape)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onOpen?(items[indexPath.row])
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
