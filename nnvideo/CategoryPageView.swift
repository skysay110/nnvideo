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

/// 一个分类 = 一个独立页面：自己的筛选条件、列表数据、滚动位置
final class CategoryPageView: UIView {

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
        filterScroll.showsVerticalScrollIndicator = false
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(filterScroll)

        filterStack.axis = .vertical
        filterStack.spacing = 4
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

            collectionView.topAnchor.constraint(equalTo: filterScroll.bottomAnchor),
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
        picked.removeAll()

        let ext = category.ext
        let dims: [(String, String)] = [("class", "类型"), ("area", "地区"), ("year", "年份"), ("lang", "语言")]
        var rows = 0
        for (key, title) in dims {
            let raw = ext[key] ?? ""
            let values = raw.split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if values.isEmpty { continue }
            filterStack.addArrangedSubview(makeFilterRow(title: title, key: key, values: values))
            rows += 1
        }
        let h = rows == 0 ? 0 : CGFloat(rows) * 34 + CGFloat(rows - 1) * 4 + 6
        filterHeight?.constant = h
    }

    private func makeFilterRow(title: String, key: String, values: [String]) -> UIView {
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false

        let lab = UILabel()
        lab.text = title
        lab.font = Theme.font(11)
        lab.textColor = UIColor(white: 1, alpha: 0.36)
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        var c = UIButton.Configuration.gray()
        c.title = "全部"
        c.image = UIImage(systemName: "chevron.down")
        c.imagePlacement = .trailing
        c.imagePadding = 5
        c.cornerStyle = .capsule
        c.baseForegroundColor = UIColor(white: 1, alpha: 0.86)
        c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        c.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold)

        let btn = UIButton(configuration: c)
        btn.showsMenuAsPrimaryAction = true
        btn.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(btn)
        refreshFilterMenu(key: key, values: values, button: btn)

        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 34),
            lab.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            lab.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            lab.widthAnchor.constraint(equalToConstant: 28),

            btn.leadingAnchor.constraint(equalTo: lab.trailingAnchor),
            btn.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -16),
            btn.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            btn.heightAnchor.constraint(equalToConstant: 30)
        ])
        return box
    }

    /// 系统下拉菜单：选中项打勾，标题跟着变
    private func refreshFilterMenu(key: String, values: [String], button: UIButton) {
        let current = picked[key] ?? ""

        func action(_ title: String, _ value: String) -> UIAction {
            UIAction(title: title, state: current == value ? .on : .off) { [weak self, weak button] _ in
                guard let self = self, let button = button else { return }
                self.picked[key] = value
                button.configuration?.title = value.isEmpty ? "全部" : title
                self.refreshFilterMenu(key: key, values: values, button: button)
                self.resetAndLoad()
            }
        }

        var children: [UIAction] = [action("全部", "")]
        for v in values { children.append(action(v, v)) }
        button.menu = UIMenu(children: children)
    }

    // MARK: - 列表

    private var memoryKey: String {
        var sig = category.id
        for k in ["class", "area", "year", "lang"] {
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
        return "/list?area=\(area)&class=\(cls)&year=\(year)&lang=\(lang)&page=\(page)&type_id=\(Query.encode(category.id))"
    }

    private func resetAndLoad() {
        token += 1
        loading = false
        hasMore = true
        page = 1
        items.removeAll()
        collectionView.setContentOffset(.zero, animated: false)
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
        saveScrollThrottled()
        let total = scrollView.contentSize.height
        if total > 0 && scrollView.contentOffset.y + scrollView.bounds.height > total - 700 {
            loadPage()
        }
    }
}
