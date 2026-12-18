import UIKit

/// 滚动位置记忆（每个分类 × 每组筛选条件一个位置，持久化）
enum ScrollMemory {
    private static let key = "nn.scroll.memory.v1"

    static func value(_ k: String) -> Double {
        let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Double]
        return dict?[k] ?? 0
    }

    static func set(_ k: String, _ v: Double) {
        var dict = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        dict[k] = v
        UserDefaults.standard.set(dict, forKey: key)
    }
}

/// 可点击的文字标签（筛选条件用）
final class TapLabel: UILabel {

    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(fire)))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 字号不变，只扩大可点范围
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -6, dy: -11).contains(point)
    }

    @objc private func fire() {
        onTap?()
    }
}

/// 一个分类 = 一个独立页面：自己的筛选条件、列表数据、滚动位置
final class CategoryPageView: UIView, HomePageView {

    var onOpenVod: ((VodItem) -> Void)?
    var onStats: ((Int) -> Void)?

    let category: Category

    private let filterScroll = UIScrollView()
    private let filterStack = UIStackView()
    private var filterHeight: NSLayoutConstraint?
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var picked: [String: String] = [:]
    private var items: [VodItem] = []
    private var page = 1
    private var loading = false
    private var hasMore = true
    private var token = 0
    private var started = false
    private var restoring = false
    private var lastSaveAt: Double = 0

    init(category: Category) {
        self.category = category
        super.init(frame: .zero)
        backgroundColor = .clear
        buildUI()
        rebuildFilters()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 骨架

    private func buildUI() {
        clipsToBounds = true
        filterScroll.showsVerticalScrollIndicator = false
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(filterScroll)

        filterStack.axis = .vertical
        filterStack.spacing = 0
        filterStack.translatesAutoresizingMaskIntoConstraints = false
        filterScroll.addSubview(filterStack)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 12, left: 14, bottom: 110, right: 14)

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = false
        collectionView.alwaysBounceVertical = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)
        // 筛选行必须压在列表之上，否则点不动（列表全屏铺满会吃掉手势）
        bringSubviewToFront(filterScroll)

        let rc = UIRefreshControl()
        rc.tintColor = UIColor(white: 1, alpha: 0.5)
        rc.addTarget(self, action: #selector(onPullRefresh), for: .valueChanged)
        collectionView.refreshControl = rc

        emptyLabel.text = ""
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = Theme.font(12.5)
        emptyLabel.textColor = Theme.faint
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        spinner.color = UIColor(white: 1, alpha: 0.6)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        filterHeight = filterScroll.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            filterScroll.topAnchor.constraint(equalTo: topAnchor),
            filterScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            filterScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            filterHeight!,

            filterStack.topAnchor.constraint(equalTo: filterScroll.topAnchor),
            filterStack.leadingAnchor.constraint(equalTo: filterScroll.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: filterScroll.trailingAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterScroll.bottomAnchor),
            filterStack.widthAnchor.constraint(equalTo: filterScroll.widthAnchor),

            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40),
            emptyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40),

            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.topAnchor.constraint(equalTo: collectionView.topAnchor, constant: 36)
        ])
    }

    /// 再点一次当前 Tab：回到列表顶部
    func scrollToTop() {
        let top = -collectionView.adjustedContentInset.top
        collectionView.setContentOffset(CGPoint(x: 0, y: top), animated: true)
    }

    // MARK: - 筛选

    private func rebuildFilters() {
        for v in filterStack.arrangedSubviews {
            filterStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        var rows = 0
        // 排序行（无标题）：最新 / 最热
        filterStack.addArrangedSubview(makeFilterRow(title: nil, key: "order",
                                                    values: ["最新", "最热"],
                                                    mapping: ["最新": "", "最热": "hot"]))
        rows += 1

        let ext = category.ext
        let dims: [(String, String)] = [("class", "类型"), ("area", "地区"), ("year", "年份"), ("lang", "语言")]
        for (key, title) in dims {
            let raw = ext[key] ?? ""
            let values = raw.split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if values.isEmpty { continue }
            filterStack.addArrangedSubview(makeFilterRow(title: title, key: key, values: values, mapping: nil))
            rows += 1
        }
        filterHeight?.constant = CGFloat(rows) * 40
        collectionView.contentInset.top = CGFloat(rows) * 40
        bringSubviewToFront(filterScroll)
        applyFilterOffset()
    }

    private func makeFilterRow(title: String?, key: String, values: [String],
                               mapping: [String: String]?) -> UIView {
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(scroll)

        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 19
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)

        if let title = title {
            let pickedNow = !((picked[key] ?? "").isEmpty)
            let lab = TapLabel()
            lab.text = pickedNow ? title + " ✕" : title
            lab.font = Theme.font(13.5, .bold)
            lab.textColor = Theme.green
            lab.accessibilityLabel = "取消" + title
            // 点行首的「类型 / 地区 / 年份 / 语言」= 取消这一项筛选
            lab.onTap = { [weak self] in
                guard let self = self else { return }
                guard !((self.picked[key] ?? "").isEmpty) else { return }
                self.picked[key] = ""
                self.rebuildFilters()
                self.resetAndLoad(keepOffset: true)
            }
            row.addArrangedSubview(lab)
            row.setCustomSpacing(15, after: lab)
        }

        let current = picked[key] ?? ""
        for v in values {
            let actual = mapping?[v] ?? v
            let on = (actual == current)
            let lab = TapLabel()
            lab.text = v
            lab.font = Theme.font(on ? 15.5 : 15, on ? .semibold : .regular)
            lab.textColor = on ? Theme.green : UIColor(white: 1, alpha: 0.82)
            lab.onTap = { [weak self] in
                guard let self = self else { return }
                let cur = self.picked[key] ?? ""
                self.picked[key] = (cur == actual) ? "" : actual
                self.rebuildFilters()
                self.resetAndLoad(keepOffset: true)
            }
            row.addArrangedSubview(lab)
        }

        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 40),

            scroll.topAnchor.constraint(equalTo: box.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: box.bottomAnchor),

            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            row.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor)
        ])
        return box
    }

    /// 筛选行跟随列表滚动：滑上去就收起，回到顶部就露出来
    private func applyFilterOffset() {
        let h = filterHeight?.constant ?? 0
        guard h > 0 else { return }
        let raw = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        let off = max(0, min(raw, h))
        filterScroll.transform = CGAffineTransform(translationX: 0, y: -off)
    }

    // MARK: - 列表

    private var memoryKey: String {
        var sig = category.id
        for k in ["order", "class", "area", "year", "lang"] {
            sig += "|" + (picked[k] ?? "")
        }
        return sig
    }

    func start() {
        guard !started else { return }
        started = true
        resetAndLoad()
    }

    func refresh() {
        if !started {
            start()
        } else {
            resetAndLoad()
        }
    }

    private func listPath(page: Int) -> String {
        let area = Query.encode(picked["area"] ?? "")
        let cls = Query.encode(picked["class"] ?? "")
        let year = Query.encode(picked["year"] ?? "")
        let lang = Query.encode(picked["lang"] ?? "")
        let order = (picked["order"] ?? "") == "hot" ? "&order=hot" : ""
        return "/list?area=\(area)&class=\(cls)&year=\(year)&lang=\(lang)&page=\(page)&type_id=\(Query.encode(category.id))\(order)"
    }

    private func resetAndLoad(keepOffset: Bool = false) {
        token += 1
        loading = false
        hasMore = true
        page = 1
        items.removeAll()
        if keepOffset {
            // 只刷新数据，别把页面挪位置（筛选行要保持原样）
            let y = collectionView.contentOffset.y
            collectionView.reloadData()
            collectionView.layoutIfNeeded()
            collectionView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            applyFilterOffset()
            spinner.startAnimating()
            loadPage()
            return
        }
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        applyFilterOffset()
        emptyLabel.isHidden = true
        collectionView.reloadData()
        spinner.startAnimating()
        loadPage()
    }

    @objc private func onPullRefresh() {
        resetAndLoad()
    }

    private func loadPage() {
        guard !loading, hasMore else { return }
        loading = true
        token += 1
        let my = token
        let current = page

        API.shared.get(listPath(page: current)) { [weak self] obj in
            guard let self = self, my == self.token else { return }
            self.loading = false
            self.spinner.stopAnimating()
            self.collectionView.refreshControl?.endRefreshing()

            guard let obj = obj, let arr = obj["data"] as? [[String: Any]] else {
                if self.items.isEmpty {
                    self.emptyLabel.text = "加载失败\n下拉或切换分类重试"
                    self.emptyLabel.isHidden = false
                }
                return
            }
            let list = arr.map { v in
                VodItem(id: API.text(v["vod_id"]),
                        name: API.text(v["vod_name"]),
                        pic: API.text(v["vod_pic"]),
                        remarks: API.text(v["vod_remarks"]),
                        score: API.text(v["vod_douban_score"]))
            }
            if current == 1 {
                self.items = list
            } else {
                let exist = Set(self.items.map { $0.id })
                self.items += list.filter { !exist.contains($0.id) }
            }
            self.page = current + 1
            self.hasMore = list.count >= 12
            self.collectionView.reloadData()
            self.onStats?(self.items.count)
            if self.items.isEmpty {
                self.emptyLabel.text = "这个分类下暂时没有内容"
                self.emptyLabel.isHidden = false
            }
            if current == 1 {
                self.restoreScroll()
            }
        }
    }

    // MARK: - 滚动位置

    private func restoreScroll() {
        let target = ScrollMemory.value(memoryKey)
        guard target > 2 else { return }
        collectionView.layoutIfNeeded()
        let maxY = max(0, collectionView.contentSize.height - collectionView.bounds.height)
            + collectionView.contentInset.bottom
        guard maxY > 2 else { return }
        restoring = true
        collectionView.setContentOffset(CGPoint(x: 0, y: min(CGFloat(target), maxY)), animated: false)
        restoring = false
    }

    func saveScrollNow() {
        guard !restoring else { return }
        ScrollMemory.set(memoryKey, Double(collectionView.contentOffset.y))
    }

    private func saveScrollThrottled() {
        guard !restoring else { return }
        let now = Date().timeIntervalSince1970
        guard now - lastSaveAt > 0.8 else { return }
        lastSaveAt = now
        ScrollMemory.set(memoryKey, Double(collectionView.contentOffset.y))
    }
}

extension CategoryPageView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: GridCell.reuseID, for: indexPath) as! GridCell
        cell.bind(items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = collectionView.bounds.width
        let itemW = floor((w - 28 - 24) / 3)
        return CGSize(width: itemW, height: floor(itemW * 1.5) + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onOpenVod?(items[indexPath.item])
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView == collectionView else { return }
        applyFilterOffset()
        saveScrollThrottled()
        let total = scrollView.contentSize.height
        if total > 0 && scrollView.contentOffset.y + scrollView.bounds.height > total - 700 {
            loadPage()
        }
    }
}
