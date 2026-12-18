import UIKit

/// 首页：液态玻璃头部 + 主分类胶囊 + 每个分类一个独立分页（各自保留滚动位置）
final class MainViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let header = UIView()
    private let brand = UIView()
    private let hintLabel = UILabel()
    private let refreshButton = GlassIconButton(icon: "arrow.clockwise", size: 34)
    private let catBar = ChipBar(style: .strong)
    private let pager = UIScrollView()

    private var categories: [Category] = []
    private var pages: [Int: CategoryPageView] = [:]
    private var typeIndex = 0
    private var lastWidth: CGFloat = 0
    private var programmatic = false
    private let spinner = UIActivityIndicatorView(style: .medium)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        loadTypes()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                               name: .nnScrollToTop, object: nil)
    }

    @objc private func onScrollTop() {
        pages[typeIndex]?.scrollToTop()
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

    // MARK: - 骨架

    private func buildUI() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let mark = UILabel()
        mark.text = "牛牛"
        mark.font = Theme.font(23, .heavy)
        mark.textColor = .white
        mark.translatesAutoresizingMaskIntoConstraints = false
        brand.addSubview(mark)

        let mark2 = UILabel()
        mark2.text = "视频"
        mark2.font = Theme.font(23, .heavy)
        mark2.textColor = Theme.accent
        mark2.translatesAutoresizingMaskIntoConstraints = false
        brand.addSubview(mark2)

        brand.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(brand)

        mark.leadingAnchor.constraint(equalTo: brand.leadingAnchor).isActive = true
        mark.topAnchor.constraint(equalTo: brand.topAnchor).isActive = true
        mark.bottomAnchor.constraint(equalTo: brand.bottomAnchor).isActive = true

        mark2.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 1).isActive = true
        mark2.topAnchor.constraint(equalTo: brand.topAnchor).isActive = true
        mark2.bottomAnchor.constraint(equalTo: brand.bottomAnchor).isActive = true
        mark2.trailingAnchor.constraint(equalTo: brand.trailingAnchor).isActive = true

        hintLabel.text = "正在加载频道…"
        hintLabel.font = Theme.font(11)
        hintLabel.textColor = UIColor(white: 1, alpha: 0.45)
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(hintLabel)

        refreshButton.addTarget(self, action: #selector(onRefreshTap), for: .touchUpInside)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(refreshButton)

        catBar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(catBar)
        catBar.onSelect = { [weak self] idx in
            self?.selectType(idx)
        }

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

        spinner.color = UIColor(white: 1, alpha: 0.6)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            aurora.topAnchor.constraint(equalTo: view.topAnchor),
            aurora.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            aurora.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            aurora.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            brand.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            brand.topAnchor.constraint(equalTo: header.topAnchor, constant: 6),
            brand.heightAnchor.constraint(equalToConstant: 30),

            hintLabel.leadingAnchor.constraint(equalTo: brand.leadingAnchor, constant: 1),
            hintLabel.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 1),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: refreshButton.leadingAnchor, constant: -8),

            refreshButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            refreshButton.centerYAnchor.constraint(equalTo: brand.centerYAnchor),

            catBar.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 8),
            catBar.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            catBar.heightAnchor.constraint(equalToConstant: 38),

            header.bottomAnchor.constraint(equalTo: catBar.bottomAnchor),

            pager.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 2),
            pager.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 36)
        ])
    }

    // MARK: - 分类

    private func loadTypes() {
        spinner.startAnimating()
        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            let arr = obj?["data"] as? [[String: Any]] ?? []
            guard !arr.isEmpty else {
                self.hintLabel.text = "网络异常，点右上角重试"
                return
            }
            self.categories = arr.map { t in
                var ext: [String: String] = [:]
                if let e = t["type_extend"] as? [String: Any] {
                    for (k, v) in e { ext[k] = API.text(v) }
                } else if let s = t["type_extend"] as? String, let d = s.data(using: .utf8),
                          let e = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                    for (k, v) in e { ext[k] = API.text(v) }
                }
                return Category(id: API.text(t["type_id"]),
                                name: API.text(t["type_name"]),
                                ext: ext)
            }
            self.catBar.setItems(self.categories.map { $0.name }, selected: 0)
            let glassTag = GlassRuntime.usesSystemGlass ? "系统液态玻璃" : "兼容玻璃"
            self.hintLabel.text = "共 \(self.categories.count) 个频道 · 左右滑动 · \(glassTag)"

            var start = 0
            for (i, c) in self.categories.enumerated() where c.name.contains("吃瓜") {
                start = i
                break
            }
            self.typeIndex = start
            self.catBar.select(start)
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
            self.pager.setContentOffset(CGPoint(x: CGFloat(start) * self.pager.bounds.width, y: 0), animated: false)
            self.ensurePage(start)?.start()
        }
    }

    private func layoutPages(width: CGFloat) {
        guard width > 1 else { return }
        pager.contentSize = CGSize(width: width * CGFloat(max(1, categories.count)), height: pager.bounds.height)
        for (i, page) in pages {
            page.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: pager.bounds.height)
        }
    }

    @discardableResult
    private func ensurePage(_ index: Int) -> CategoryPageView? {
        guard index >= 0, index < categories.count else { return nil }
        if let p = pages[index] { return p }
        let page = CategoryPageView(category: categories[index])
        page.onOpenVod = { [weak self] item in
            guard let self = self else { return }
            let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
            self.navigationController?.pushViewController(vc, animated: true)
        }
        page.onStats = { [weak self] count in
            guard let self = self, index == self.typeIndex else { return }
            let name = index < self.categories.count ? self.categories[index].name : ""
            self.hintLabel.text = "\(name) · 已加载 \(count) 部 · 左右滑动切换"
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

    private func selectType(_ index: Int) {
        guard index >= 0, index < categories.count else { return }
        typeIndex = index
        catBar.select(index)
        ensurePage(index)?.start()
        let w = pager.bounds.width
        guard w > 1 else { return }
        programmatic = true
        pager.setContentOffset(CGPoint(x: CGFloat(index) * w, y: 0), animated: true)
        let name = categories[index].name
        hintLabel.text = "\(name) · 左右滑动切换分类"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.programmatic = false
        }
    }

    @objc private func onRefreshTap() {
        if categories.isEmpty {
            loadTypes()
            return
        }
        ensurePage(typeIndex)?.refresh()
    }
}

// MARK: - 分页

extension MainViewController: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        let w = pager.bounds.width
        guard w > 1, !categories.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        if idx >= 0, idx < categories.count {
            _ = ensurePage(idx)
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

    private func syncFromPager() {
        let w = pager.bounds.width
        guard w > 1, !categories.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        guard idx >= 0, idx < categories.count else { return }
        if idx != typeIndex {
            typeIndex = idx
            catBar.select(idx)
            ensurePage(idx)?.start()
        }
        let name = categories[idx].name
        hintLabel.text = "\(name) · 左右滑动切换分类"
    }
}
