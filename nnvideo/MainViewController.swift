import UIKit

/// 首页每个分页的统一接口（推荐页 / 分类页）
protocol HomePageView: AnyObject {
    func start()
    func refresh()
    func scrollToTop()
}

/// 首页：搜索胶囊 + 文字分类条 + 每个分类一个独立分页（各自保留滚动位置）
final class MainViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let header = UIView()
    private let search = SearchPill(placeholder: "可以搜索导演/演员/搜字母搜索")
    private let historyButton = UIButton(type: .system)
    private let refreshButton = UIButton(type: .system)
    private let catBar = TextTabBar()
    private let pager = UIScrollView()
    private let fab = UIButton(type: .system)

    private var categories: [Category] = []
    private var tabs: [String] = ["推荐"]
    private var pages: [Int: UIView] = [:]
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
        (pages[typeIndex] as? HomePageView)?.scrollToTop()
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

        search.addTarget(self, action: #selector(openSearch), for: .touchUpInside)
        header.addSubview(search)

        styleCircle(historyButton, icon: "clock")
        historyButton.addTarget(self, action: #selector(openHistory), for: .touchUpInside)
        header.addSubview(historyButton)

        styleCircle(refreshButton, icon: "arrow.clockwise")
        refreshButton.addTarget(self, action: #selector(onRefreshTap), for: .touchUpInside)
        header.addSubview(refreshButton)

        header.addSubview(catBar)
        catBar.onSelect = { [weak self] idx in
            self?.selectTab(idx)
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

        fab.backgroundColor = Theme.green
        fab.setImage(UIImage(systemName: "paperplane.fill"), for: .normal)
        fab.tintColor = .black
        fab.layer.cornerRadius = 26
        fab.layer.cornerCurve = .continuous
        fab.layer.shadowColor = Theme.green.cgColor
        fab.layer.shadowOpacity = 0.5
        fab.layer.shadowRadius = 12
        fab.layer.shadowOffset = CGSize(width: 0, height: 4)
        fab.addTarget(self, action: #selector(onFabTap), for: .touchUpInside)
        fab.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(fab)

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

            search.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            search.topAnchor.constraint(equalTo: header.topAnchor, constant: 6),

            refreshButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            refreshButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),

            historyButton.trailingAnchor.constraint(equalTo: refreshButton.leadingAnchor, constant: -10),
            historyButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),

            search.trailingAnchor.constraint(equalTo: historyButton.leadingAnchor, constant: -10),

            catBar.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 6),
            catBar.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            catBar.heightAnchor.constraint(equalToConstant: 48),

            header.bottomAnchor.constraint(equalTo: catBar.bottomAnchor),

            pager.topAnchor.constraint(equalTo: header.bottomAnchor),
            pager.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            fab.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            fab.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            fab.widthAnchor.constraint(equalToConstant: 52),
            fab.heightAnchor.constraint(equalToConstant: 52),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 36)
        ])
    }

    private func styleCircle(_ b: UIButton, icon: String) {
        b.setImage(UIImage(systemName: icon), for: .normal)
        b.tintColor = UIColor(white: 1, alpha: 0.86)
        b.backgroundColor = UIColor(white: 1, alpha: 0.10)
        b.layer.cornerRadius = 22
        b.layer.cornerCurve = .continuous
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 44).isActive = true
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    // MARK: - 分类

    private func loadTypes() {
        spinner.startAnimating()
        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            let arr = obj?["data"] as? [[String: Any]] ?? []
            guard !arr.isEmpty else {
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
            self.tabs = ["推荐"] + self.categories.map { $0.name }
            self.catBar.setItems(self.tabs, selected: 0)
            self.typeIndex = 0
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
            self.pager.setContentOffset(.zero, animated: false)
            (self.ensurePage(0) as? HomePageView)?.start()
        }
    }

    private func layoutPages(width: CGFloat) {
        guard width > 1 else { return }
        pager.contentSize = CGSize(width: width * CGFloat(max(1, tabs.count)), height: pager.bounds.height)
        for (i, page) in pages {
            page.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: pager.bounds.height)
        }
    }

    private func ensurePage(_ index: Int) -> UIView? {
        guard index >= 0, index < tabs.count else { return nil }
        if let p = pages[index] { return p }

        let page: UIView & HomePageView
        if index == 0 {
            let rec = RecommendPageView()
            rec.onOpenVod = { [weak self] item in
                self?.openDetail(item)
            }
            rec.onSeeMore = { [weak self] typeId in
                guard let self = self else { return }
                if let i = self.categories.firstIndex(where: { $0.id == typeId }) {
                    self.selectTab(i + 1)
                }
            }
            page = rec
        } else {
            let cat = CategoryPageView(category: categories[index - 1])
            cat.onOpenVod = { [weak self] item in
                self?.openDetail(item)
            }
            page = cat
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

    private func openDetail(_ item: VodItem) {
        let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
        navigationController?.pushViewController(vc, animated: true)
    }

    private func selectTab(_ index: Int) {
        guard index >= 0, index < tabs.count else { return }
        typeIndex = index
        catBar.select(index)
        (ensurePage(index) as? HomePageView)?.start()
        let w = pager.bounds.width
        guard w > 1 else { return }
        programmatic = true
        pager.setContentOffset(CGPoint(x: CGFloat(index) * w, y: 0), animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.programmatic = false
        }
    }

    @objc private func openSearch() {
        let vc = SearchViewController()
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func openHistory() {
        let vc = HistoryViewController()
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func onFabTap() {
        (pages[typeIndex] as? HomePageView)?.scrollToTop()
    }

    @objc private func onRefreshTap() {
        if categories.isEmpty {
            loadTypes()
            return
        }
        (pages[typeIndex] as? HomePageView)?.refresh()
    }
}

// MARK: - 分页

extension MainViewController: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        let w = pager.bounds.width
        guard w > 1, !tabs.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        if idx >= 0, idx < tabs.count {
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
        guard w > 1, !tabs.isEmpty else { return }
        let idx = Int(round(pager.contentOffset.x / w))
        guard idx >= 0, idx < tabs.count else { return }
        if idx != typeIndex {
            typeIndex = idx
            catBar.select(idx)
            (pages[idx] as? HomePageView)?.start()
        }
    }
}
