import UIKit

/// 分类页：顶部一级分类 + 该分类下的二级筛选（类型/地区/年份/语言）+ 海报列表
final class MainViewController: UIViewController {

    private let brandLabel = UILabel()
    private let hintLabel = UILabel()
    private let catBar = ChipBar()
    private let filterStack = UIStackView()
    private var collectionView: UICollectionView!
    private let flow = UICollectionViewFlowLayout()

    private var categories: [Category] = []
    private var typeIndex = 0
    private var picked: [String: String] = [:]
    private var items: [VodItem] = []
    private var page = 1
    private var loading = false
    private var hasMore = true
    private var token = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        loadTypes()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    // MARK: - 界面

    private func buildUI() {
        brandLabel.text = "牛牛视频"
        brandLabel.font = Theme.font(19, .bold)
        brandLabel.textColor = Theme.txt
        brandLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(brandLabel)

        hintLabel.text = "加载中…"
        hintLabel.font = Theme.font(11)
        hintLabel.textColor = Theme.dim
        hintLabel.textAlignment = .right
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        catBar.onSelect = { [weak self] idx in
            self?.selectType(idx)
        }
        view.addSubview(catBar)

        filterStack.axis = .vertical
        filterStack.spacing = 0
        filterStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(filterStack)

        flow.minimumInteritemSpacing = 10
        flow.minimumLineSpacing = 12
        flow.sectionInset = UIEdgeInsets(top: 8, left: 12, bottom: 24, right: 12)

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: flow)
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        let rc = UIRefreshControl()
        rc.tintColor = Theme.dim
        rc.addTarget(self, action: #selector(onRefresh), for: .valueChanged)
        collectionView.refreshControl = rc

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            brandLabel.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 14),
            brandLabel.topAnchor.constraint(equalTo: g.topAnchor, constant: 6),

            hintLabel.centerYAnchor.constraint(equalTo: brandLabel.centerYAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -14),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: brandLabel.trailingAnchor, constant: 8),

            catBar.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            catBar.topAnchor.constraint(equalTo: brandLabel.bottomAnchor, constant: 6),

            filterStack.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            filterStack.topAnchor.constraint(equalTo: catBar.bottomAnchor),

            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: filterStack.bottomAnchor, constant: 2),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    // MARK: - 分类

    private func loadTypes() {
        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            guard let arr = obj?["data"] as? [[String: Any]], !arr.isEmpty else {
                self.hintLabel.text = "网络异常"
                return
            }
            self.categories = arr.map { t in
                var ext: [String: String] = [:]
                if let e = t["type_extend"] as? [String: Any] {
                    for (k, v) in e { ext[k] = API.text(v) }
                }
                return Category(id: API.text(t["type_id"]), name: API.text(t["type_name"]), ext: ext)
            }
            self.catBar.setItems(self.categories.map { $0.name }, selected: 0)
            self.hintLabel.text = ""

            var start = 0
            for (i, c) in self.categories.enumerated() where c.name.contains("吃瓜") {
                start = i
                break
            }
            self.selectType(start)
        }
    }

    private func selectType(_ index: Int) {
        guard index >= 0, index < categories.count else { return }
        typeIndex = index
        catBar.select(index)
        rebuildFilters()
        resetAndLoad()
    }

    /// 二级层级：/types 里 type_extend 的 class / area / year / lang
    private func rebuildFilters() {
        for v in filterStack.arrangedSubviews {
            filterStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        picked.removeAll()
        guard typeIndex < categories.count else { return }

        let ext = categories[typeIndex].ext
        let dims: [(String, String)] = [("class", "类型"), ("area", "地区"), ("year", "年份"), ("lang", "语言")]
        for (key, title) in dims {
            let raw = ext[key] ?? ""
            let values = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if values.isEmpty { continue }
            filterStack.addArrangedSubview(makeFilterRow(title: title, key: key, values: values))
        }
    }

    private func makeFilterRow(title: String, key: String, values: [String]) -> UIView {
        let box = UIView()

        let lab = UILabel()
        lab.text = title
        lab.font = Theme.font(12)
        lab.textColor = Theme.dim
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        let bar = ChipBar()
        box.addSubview(bar)
        bar.setItems(["全部"] + values, selected: 0)
        bar.onSelect = { [weak self] idx in
            guard let self = self else { return }
            self.picked[key] = idx == 0 ? "" : values[idx - 1]
            self.resetAndLoad()
        }

        NSLayoutConstraint.activate([
            lab.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            lab.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            lab.widthAnchor.constraint(equalToConstant: 30),

            bar.leadingAnchor.constraint(equalTo: lab.trailingAnchor, constant: 2),
            bar.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            bar.topAnchor.constraint(equalTo: box.topAnchor),
            bar.bottomAnchor.constraint(equalTo: box.bottomAnchor)
        ])
        return box
    }

    // MARK: - 列表

    private func listPath(page: Int) -> String {
        let tid = typeIndex < categories.count ? categories[typeIndex].id : ""
        let area = Query.encode(picked["area"] ?? "")
        let cls = Query.encode(picked["class"] ?? "")
        let year = Query.encode(picked["year"] ?? "")
        let lang = Query.encode(picked["lang"] ?? "")
        return "/list?area=\(area)&class=\(cls)&year=\(year)&lang=\(lang)&page=\(page)&type_id=\(Query.encode(tid))"
    }

    private func resetAndLoad() {
        token += 1
        loading = false
        hasMore = true
        page = 1
        items.removeAll()
        collectionView.reloadData()
        loadPage()
    }

    @objc private func onRefresh() {
        resetAndLoad()
    }

    private func loadPage() {
        guard !loading, hasMore, typeIndex < categories.count else { return }
        loading = true
        token += 1
        let my = token
        let current = page
        hintLabel.text = ""

        API.shared.get(listPath(page: current)) { [weak self] obj in
            guard let self = self else { return }
            guard my == self.token else { return }
            self.loading = false
            self.collectionView.refreshControl?.endRefreshing()

            guard let obj = obj, let arr = obj["data"] as? [[String: Any]] else {
                self.hintLabel.text = "加载失败"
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
                self.items.append(contentsOf: list)
            }
            self.hasMore = list.count >= 12
            self.page = current + 1
            self.collectionView.reloadData()
        }
    }
}

// MARK: - 列表数据源

extension MainViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: GridCell.reuseID, for: indexPath) as! GridCell
        cell.bind(items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = view.bounds.width
        let itemW = floor((w - 24 - 20) / 3)
        return CGSize(width: itemW, height: itemW * 1.5 + 42)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard indexPath.item < items.count else { return }
        let vc = DetailViewController(vodId: items[indexPath.item].id)
        navigationController?.pushViewController(vc, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        guard scrollView.contentSize.height > 0 else { return }
        let edge = scrollView.contentOffset.y + scrollView.bounds.height
        if edge > scrollView.contentSize.height - 600 {
            loadPage()
        }
    }
}
