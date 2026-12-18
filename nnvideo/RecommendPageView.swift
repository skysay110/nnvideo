import UIKit

/// 推荐页：按「最新电视剧 / 最新电影 / 最新动漫 / 最新综艺」分块，每块两行三列 + 查看更多
final class RecommendPageView: UIView, HomePageView {

    var onOpenVod: ((VodItem) -> Void)?
    var onSeeMore: ((String) -> Void)?

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var grids: [RecommendGrid] = []
    private var started = false

    private let plan: [(String, String)] = [("最新电视剧", "2"),
                                            ("最新电影", "1"),
                                            ("最新动漫", "4"),
                                            ("最新综艺", "3")]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInset.bottom = 120
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])

        for (title, tid) in plan {
            let grid = RecommendGrid(title: title, typeId: tid)
            grid.onOpen = { [weak self] item in self?.onOpenVod?(item) }
            grid.onMore = { [weak self] in self?.onSeeMore?(tid) }
            stack.addArrangedSubview(grid)
            grids.append(grid)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func start() {
        guard !started else { return }
        started = true
        grids.forEach { $0.load() }
    }

    func refresh() {
        grids.forEach { $0.load() }
    }

    func scrollToTop() {
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
    }
}

/// 一个推荐区块
final class RecommendGrid: UIView {

    var onOpen: ((VodItem) -> Void)?
    var onMore: (() -> Void)?

    private let title: String
    private let typeId: String
    private let header = UIView()
    private var collection: UICollectionView!
    private var heightC: NSLayoutConstraint?
    private var items: [VodItem] = []

    init(title: String, typeId: String) {
        self.title = title
        self.typeId = typeId
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func build() {
        let lab = UILabel()
        lab.text = title
        lab.font = Theme.font(17, .bold)
        lab.textColor = .white
        lab.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(lab)

        let more = UIButton(type: .system)
        more.setTitle("查看更多", for: .normal)
        more.setTitleColor(UIColor(white: 1, alpha: 0.5), for: .normal)
        more.titleLabel?.font = Theme.font(12)
        more.addTarget(self, action: #selector(moreTap), for: .touchUpInside)
        more.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(more)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = UIColor(white: 1, alpha: 0.35)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(chevron)

        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 8, left: 14, bottom: 6, right: 14)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.isScrollEnabled = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collection.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collection)

        heightC = collection.heightAnchor.constraint(equalToConstant: 200)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 26),

            lab.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            lab.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            chevron.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 11),

            more.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -2),
            more.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            collection.topAnchor.constraint(equalTo: header.bottomAnchor),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightC!
        ])
    }

    func load() {
        API.shared.get("/list?area=&class=&year=&lang=&page=1&type_id=\(Query.encode(typeId))") { [weak self] obj in
            guard let self = self else { return }
            let arr = obj?["data"] as? [[String: Any]] ?? []
            let list = arr.prefix(6).map { v in
                VodItem(id: API.text(v["vod_id"]),
                        name: API.text(v["vod_name"]),
                        pic: API.text(v["vod_pic"]),
                        remarks: API.text(v["vod_remarks"]),
                        score: API.text(v["vod_douban_score"]))
            }
            self.items = Array(list)
            self.collection.reloadData()
            self.collection.layoutIfNeeded()
            self.updateHeight()
        }
    }

    /// 按当前实际宽度算两行/一行的高度（旋转、分屏、字号变化后会自动重算）
    private func updateHeight() {
        let w = collection.bounds.width > 1 ? collection.bounds.width : bounds.width
        guard w > 1 else { return }
        let iw = floor((w - 28 - 20) / 3)
        let rh = floor(iw * 1.5) + 46
        let rows: CGFloat = items.count > 3 ? 2 : 1
        let target = rh * rows + 14
        if let c = heightC, abs(c.constant - target) > 0.5 { c.constant = target }
    }

    private var lastLayoutWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        guard w > 1 else { return }
        if abs(w - lastLayoutWidth) > 0.5 {
            lastLayoutWidth = w
            collection.collectionViewLayout.invalidateLayout()
            collection.layoutIfNeeded()
            updateHeight()
        }
    }

    @objc private func moreTap() {
        onMore?()
    }
}

extension RecommendGrid: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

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
        let itemW = floor((w - 28 - 20) / 3)
        return CGSize(width: itemW, height: floor(itemW * 1.5) + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onOpen?(items[indexPath.item])
    }
}
