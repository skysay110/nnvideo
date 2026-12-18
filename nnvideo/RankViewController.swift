import UIKit

/// 榜单：热播榜（站内热度排序）/ 评分榜（按评分排序），按分类切换
final class RankViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let header = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let modeBar = ChipBar(style: .strong)
    private let catBar = ChipBar(style: .soft)
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var categories: [Category] = []
    private var catIndex = 0
    private var mode = 0
    private var items: [VodItem] = []
    private var token = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        loadTypes()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                               name: .nnScrollToTop, object: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    @objc private func onScrollTop() {
        let top = -collectionView.adjustedContentInset.top
        collectionView.setContentOffset(CGPoint(x: 0, y: top), animated: true)
    }

    @objc private func onPullRefresh() {
        fetch()
    }

    private func buildUI() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        titleLabel.text = "榜单"
        titleLabel.font = Theme.font(23, .heavy)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        subtitleLabel.text = "站内热度与口碑排行"
        subtitleLabel.font = Theme.font(11)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.45)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(subtitleLabel)

        modeBar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(modeBar)
        modeBar.setItems(["热播榜", "评分榜"], selected: 0)
        modeBar.onSelect = { [weak self] idx in
            self?.mode = idx
            self?.fetch()
        }

        catBar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(catBar)
        catBar.onSelect = { [weak self] idx in
            self?.catIndex = idx
            self?.fetch()
        }

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 18
        layout.sectionInset = UIEdgeInsets(top: 14, left: 14, bottom: 110, right: 14)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        let rc = UIRefreshControl()
        rc.tintColor = UIColor(white: 1, alpha: 0.5)
        rc.addTarget(self, action: #selector(onPullRefresh), for: .valueChanged)
        collectionView.refreshControl = rc

        emptyLabel.text = "这里还没有上榜内容"
        emptyLabel.font = Theme.font(12.5)
        emptyLabel.textColor = Theme.faint
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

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

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 6),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor, constant: 1),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -16),

            modeBar.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 12),
            modeBar.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            modeBar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            modeBar.heightAnchor.constraint(equalToConstant: 38),

            catBar.topAnchor.constraint(equalTo: modeBar.bottomAnchor, constant: 4),
            catBar.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            catBar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            catBar.heightAnchor.constraint(equalToConstant: 34),

            header.bottomAnchor.constraint(equalTo: catBar.bottomAnchor),

            collectionView.topAnchor.constraint(equalTo: header.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 50)
        ])
    }

    // MARK: - 数据

    private func loadTypes() {
        spinner.startAnimating()
        API.shared.get("/types") { [weak self] obj in
            guard let self = self else { return }
            let arr = obj?["data"] as? [[String: Any]] ?? []
            guard !arr.isEmpty else {
                self.spinner.stopAnimating()
                self.emptyLabel.text = "网络异常，稍后再试"
                self.emptyLabel.isHidden = false
                return
            }
            self.categories = arr.map { t in
                var ext: [String: String] = [:]
                if let e = t["type_extend"] as? [String: Any] {
                    for (k, v) in e { ext[k] = API.text(v) }
                }
                return Category(id: API.text(t["type_id"]),
                                name: API.text(t["type_name"]),
                                ext: ext)
            }
            self.catBar.setItems(self.categories.map { $0.name }, selected: self.catIndex)
            self.fetch()
        }
    }

    private func fetch() {
        guard catIndex < categories.count else { return }
        token += 1
        let my = token
        let tid = Query.encode(categories[catIndex].id)
        let extra = mode == 0 ? "&order=hot" : ""

        spinner.startAnimating()
        emptyLabel.isHidden = true
        items.removeAll()
        collectionView.reloadData()

        var collected: [VodItem] = []
        var finished = 0

        for p in 1...2 {
            let path = "/list?area=&class=&year=&lang=&page=\(p)&type_id=\(tid)" + extra
            API.shared.get(path) { [weak self] obj in
                guard let self = self, my == self.token else { return }
                finished += 1
                if let arr = obj?["data"] as? [[String: Any]] {
                    collected += arr.map { v in
                        VodItem(id: API.text(v["vod_id"]),
                                name: API.text(v["vod_name"]),
                                pic: API.text(v["vod_pic"]),
                                remarks: API.text(v["vod_remarks"]),
                                score: API.text(v["vod_douban_score"]))
                    }
                }
                if finished == 2 {
                    self.apply(collected)
                }
            }
        }
    }

    private func apply(_ list: [VodItem]) {
        spinner.stopAnimating()
        collectionView.refreshControl?.endRefreshing()
        var out = list
        if mode == 1 {
            out.sort { (Double($0.score) ?? -1) > (Double($1.score) ?? -1) }
        }
        var seen = Set<String>()
        out = out.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        items = Array(out.prefix(30))
        collectionView.reloadData()
        emptyLabel.isHidden = !items.isEmpty
        let name = catIndex < categories.count ? categories[catIndex].name : ""
        subtitleLabel.text = (mode == 0 ? "按站内热度排序" : "按评分排序") + " · \(name) · \(items.count) 部"
    }
}

extension RankViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: GridCell.reuseID, for: indexPath) as! GridCell
        cell.bind(items[indexPath.item], rank: indexPath.item + 1)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = collectionView.bounds.width
        let itemW = floor((w - 28 - 24) / 3)
        return CGSize(width: itemW, height: floor(itemW * 1.5) + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let item = items[indexPath.item]
        let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
        navigationController?.pushViewController(vc, animated: true)
    }
}
