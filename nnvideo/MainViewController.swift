import UIKit

/// 首页：一级分类 + 二级筛选（类型/地区/年份/语言）+ 海报墙
final class MainViewController: UIViewController {

    // 顶部
    private let headerGrad = GradientView(colors: [Theme.bgTop, Theme.bg])
    private let brandLabel = UILabel()
    private let hintLabel = UILabel()
    private let refreshButton = UIButton(type: .system)
    private let catBar = ChipBar(style: .strong)

    // 筛选
    private let filterBox = UIView()
    private let filterStack = UIStackView()

    // 列表
    private var collectionView: UICollectionView!
    private let flow = UICollectionViewFlowLayout()
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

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

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    // MARK: - 界面

    private func buildUI() {
        headerGrad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerGrad)

        let brand = NSMutableAttributedString(
            string: "牛牛",
            attributes: [.font: Theme.font(23, .heavy), .foregroundColor: Theme.txt])
        brand.append(NSAttributedString(
            string: "视频",
            attributes: [.font: Theme.font(23, .heavy), .foregroundColor: Theme.accent]))
        brandLabel.attributedText = brand
        brandLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(brandLabel)

        hintLabel.text = "正在加载…"
        hintLabel.font = Theme.font(10.5)
        hintLabel.textColor = Theme.faint
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        refreshButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        refreshButton.tintColor = Theme.dim
        refreshButton.backgroundColor = UIColor(white: 1, alpha: 0.06)
        refreshButton.layer.cornerRadius = 15
        refreshButton.layer.borderWidth = 0.5
        refreshButton.layer.borderColor = Theme.line.cgColor
        refreshButton.addTarget(self, action: #selector(onRefreshTap), for: .touchUpInside)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(refreshButton)

        catBar.onSelect = { [weak self] idx in
            self?.selectType(idx)
        }
        view.addSubview(catBar)

        filterBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(filterBox)

        filterStack.axis = .vertical
        filterStack.spacing = 2
        filterStack.translatesAutoresizingMaskIntoConstraints = false
        filterBox.addSubview(filterStack)

        flow.minimumInteritemSpacing = 12
        flow.minimumLineSpacing = 16
        flow.sectionInset = UIEdgeInsets(top: 10, left: 14, bottom: 40, right: 14)

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: flow)
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        let rc = UIRefreshControl()
        rc.tintColor = Theme.dim
        rc.addTarget(self, action: #selector(onRefresh), for: .valueChanged)
        collectionView.refreshControl = rc

        emptyLabel.font = Theme.font(12.5)
        emptyLabel.textColor = Theme.faint
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        spinner.color = Theme.dim
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            headerGrad.topAnchor.constraint(equalTo: view.topAnchor),
            headerGrad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerGrad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerGrad.bottomAnchor.constraint(equalTo: g.topAnchor, constant: 120),

            brandLabel.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            brandLabel.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),

            hintLabel.leadingAnchor.constraint(equalTo: brandLabel.leadingAnchor),
            hintLabel.topAnchor.constraint(equalTo: brandLabel.bottomAnchor, constant: 1),

            refreshButton.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            refreshButton.centerYAnchor.constraint(equalTo: brandLabel.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 30),
            refreshButton.heightAnchor.constraint(equalToConstant: 30),

            catBar.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            catBar.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 8),

            filterBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterBox.topAnchor.constraint(equalTo: catBar.bottomAnchor, constant: 2),

            filterStack.leadingAnchor.constraint(equalTo: filterBox.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: filterBox.trailingAnchor),
            filterStack.topAnchor.constraint(equalTo: filterBox.topAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterBox.bottomAnchor),

            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: filterBox.bottomAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: collectionView.topAnchor, constant: 80),
            emptyLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -80),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: collectionView.centerYAnchor)
        ])
    }

    // MARK: - 分类

    private func loadTypes() {
        if items.isEmpty { spinner.startAnimating() }
        hintLabel.text = "正在加载…"

        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            guard let arr = obj?["data"] as? [[String: Any]], !arr.isEmpty else {
                self.hintLabel.text = "网络异常，点右上角刷新"
                self.emptyLabel.text = "网络异常\n请检查网络后点击右上角刷新"
                self.emptyLabel.isHidden = false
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
            self.hintLabel.text = "共 \(self.categories.count) 个频道"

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
        lab.font = Theme.font(11.5)
        lab.textColor = Theme.faint
        lab.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lab)

        let bar = ChipBar(style: .soft)
        box.addSubview(bar)
        bar.setItems(["全部"] + values, selected: 0)
        bar.onSelect = { [weak self] idx in
            guard let self = self else { return }
            self.picked[key] = idx == 0 ? "" : values[idx - 1]
            self.resetAndLoad()
        }

        NSLayoutConstraint.activate([
            lab.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            lab.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            lab.widthAnchor.constraint(equalToConstant: 28),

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
        emptyLabel.isHidden = true
        collectionView.reloadData()
        spinner.startAnimating()
        loadPage()
    }

    @objc private func onRefresh() {
        resetAndLoad()
    }

    @objc private func onRefreshTap() {
        if categories.isEmpty {
            loadTypes()
        } else {
            resetAndLoad()
        }
    }

    private func loadPage() {
        guard !loading, hasMore, typeIndex < categories.count else { return }
        loading = true
        token += 1
        let my = token
        let current = page

        API.shared.get(listPath(page: current)) { [weak self] obj in
            guard let self = self else { return }
            guard my == self.token else { return }
            self.loading = false
            self.spinner.stopAnimating()
            self.collectionView.refreshControl?.endRefreshing()

            guard let obj = obj, let arr = obj["data"] as? [[String: Any]] else {
                if self.items.isEmpty {
                    self.emptyLabel.text = "加载失败\n下拉或点击右上角重试"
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
                self.items.append(contentsOf: list)
            }
            self.hasMore = list.count >= 12
            self.page = current + 1

            if self.items.isEmpty {
                self.emptyLabel.text = "这里暂时没有内容"
                self.emptyLabel.isHidden = false
            } else {
                self.emptyLabel.isHidden = true
            }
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
        let itemW = floor((w - 28 - 24) / 3)
        return CGSize(width: itemW, height: itemW * 1.5 + 44)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard indexPath.item < items.count else { return }
        let vc = DetailViewController(vodId: items[indexPath.item].id, fallbackName: items[indexPath.item].name, fallbackPic: items[indexPath.item].pic)
        navigationController?.pushViewController(vc, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        guard scrollView.contentSize.height > 0 else { return }
        let edge = scrollView.contentOffset.y + scrollView.bounds.height
        if edge > scrollView.contentSize.height - 700 {
            loadPage()
        }
    }
}
