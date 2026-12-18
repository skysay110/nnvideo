import UIKit

/// 文字分类条：选中项绿色加粗 + 底部短下划线（参考安卓版首页样式）
final class TextTabBar: UIView {

    var onSelect: ((Int) -> Void)?
    private(set) var selectedIndex = 0

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var labels: [UILabel] = []
    private let underline = UIView()
    private var underlineCenter: NSLayoutConstraint?
    private var underlineWidth: NSLayoutConstraint?

    var barHeight: CGFloat = 48

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .horizontal
        stack.spacing = 24
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        underline.backgroundColor = Theme.green
        underline.layer.cornerRadius = 1.5
        underline.layer.cornerCurve = .continuous
        underline.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(underline)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: scroll.frameLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.frameLayoutGuide.bottomAnchor),

            underline.heightAnchor.constraint(equalToConstant: 3),
            underline.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: -5)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: barHeight)
    }

    func setItems(_ items: [String], selected: Int) {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        labels.removeAll()

        for (i, title) in items.enumerated() {
            let lab = UILabel()
            lab.text = title
            lab.isUserInteractionEnabled = true
            lab.tag = i
            lab.translatesAutoresizingMaskIntoConstraints = false
            lab.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapLabel(_:))))
            stack.addArrangedSubview(lab)
            labels.append(lab)
        }
        selectedIndex = min(max(0, selected), max(0, items.count - 1))
        paint(animated: false)
    }

    func select(_ index: Int, animated: Bool = true) {
        guard index >= 0, index < labels.count else { return }
        selectedIndex = index
        paint(animated: animated)
    }

    @objc private func tapLabel(_ g: UITapGestureRecognizer) {
        guard let idx = g.view?.tag, idx != selectedIndex else {
            if let idx = g.view?.tag { onSelect?(idx) }
            return
        }
        selectedIndex = idx
        paint(animated: true)
        onSelect?(idx)
    }

    private func paint(animated: Bool) {
        for (i, lab) in labels.enumerated() {
            let on = (i == selectedIndex)
            lab.textColor = on ? Theme.green : UIColor(white: 1, alpha: 0.66)
            lab.font = Theme.font(on ? 17.5 : 16, on ? .bold : .medium)
        }
        guard selectedIndex < labels.count else { return }
        let target = labels[selectedIndex]

        underlineCenter?.isActive = false
        underlineWidth?.isActive = false
        underlineCenter = underline.centerXAnchor.constraint(equalTo: target.centerXAnchor)
        underlineWidth = underline.widthAnchor.constraint(equalToConstant: 22)
        underlineCenter?.isActive = true
        underlineWidth?.isActive = true

        func apply(_ retry: Bool) {
            self.layoutIfNeeded()
            self.scroll.layoutIfNeeded()
            let r = target.convert(target.bounds, to: self.scroll)
            let visW = self.scroll.bounds.width
            guard visW > 1 else { return }
            let contentW = self.scroll.contentSize.width
            // 内容宽度还没算出来时滚动会失效，下一帧再试一次
            if contentW < 1, retry {
                DispatchQueue.main.async { apply(false) }
                return
            }
            let maxX = max(0, contentW - visW)
            // 让选中的分类正好落在中间；最前和最后贴边就行
            let x = min(max(0, r.midX - visW / 2), maxX)
            guard abs(x - self.scroll.contentOffset.x) > 0.5 else { return }
            if animated {
                UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                    self.scroll.contentOffset = CGPoint(x: x, y: 0)
                }
            } else {
                self.scroll.setContentOffset(CGPoint(x: x, y: 0), animated: false)
            }
        }
        if animated {
            UIView.animate(withDuration: 0.26, delay: 0, usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
                self.layoutIfNeeded()
            }
        }
        apply(true)
    }
}

/// 顶部搜索胶囊（点击进入搜索页）
final class SearchPill: UIControl {

    let field = UILabel()

    init(placeholder: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = UIColor(white: 1, alpha: 0.10)
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.8
        layer.borderColor = UIColor(white: 1, alpha: 0.06).cgColor

        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        icon.tintColor = UIColor(white: 1, alpha: 0.55)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)

        field.text = placeholder
        field.font = Theme.font(14)
        field.textColor = UIColor(white: 1, alpha: 0.42)
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 17),
            icon.heightAnchor.constraint(equalToConstant: 17),

            field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 搜索页：/list?...&wd=关键词（不传 type_id 即全站搜索），三列海报结果
final class SearchViewController: UIViewController {

    private let bar = UIView()
    private let textField = UITextField()
    private let cancel = UIButton(type: .system)
    private var collection: UICollectionView!
    private let empty = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var items: [VodItem] = []
    private var keyword = ""
    private var page = 1
    private var loading = false
    private var hasMore = true
    private var token = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        hidesBottomBarWhenPushed = true
        build()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textField.becomeFirstResponder()
    }

    private func build() {
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = .clear
        view.addSubview(bar)

        let pill = UIView()
        pill.backgroundColor = UIColor(white: 1, alpha: 0.10)
        pill.layer.cornerRadius = 20
        pill.layer.cornerCurve = .continuous
        pill.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(pill)

        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        icon.tintColor = UIColor(white: 1, alpha: 0.55)
        icon.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(icon)

        textField.attributedPlaceholder = NSAttributedString(
            string: "搜索不到试试少打两个字",
            attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.38),
                         .font: Theme.font(14)])
        textField.textColor = .white
        textField.font = Theme.font(14)
        textField.returnKeyType = .search
        textField.clearButtonMode = .whileEditing
        textField.delegate = self
        textField.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(textField)

        cancel.setTitle("取消", for: .normal)
        cancel.setTitleColor(UIColor(white: 1, alpha: 0.7), for: .normal)
        cancel.titleLabel?.font = Theme.font(14)
        cancel.addTarget(self, action: #selector(closeTap), for: .touchUpInside)
        cancel.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(cancel)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 12, left: 14, bottom: 40, right: 14)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsVerticalScrollIndicator = false
        collection.alwaysBounceVertical = true
        collection.dataSource = self
        collection.delegate = self
        collection.register(GridCell.self, forCellWithReuseIdentifier: GridCell.reuseID)
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)

        empty.text = "输入关键词搜索全网内容"
        empty.font = Theme.font(13)
        empty.textColor = Theme.faint
        empty.textAlignment = .center
        empty.numberOfLines = 0
        empty.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(empty)

        spinner.color = UIColor(white: 1, alpha: 0.6)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 56),

            pill.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16),
            pill.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 40),
            pill.trailingAnchor.constraint(equalTo: cancel.leadingAnchor, constant: -10),

            icon.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            textField.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
            textField.centerYAnchor.constraint(equalTo: pill.centerYAnchor),

            cancel.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            cancel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            collection.topAnchor.constraint(equalTo: bar.bottomAnchor),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -60),
            empty.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            empty.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: collection.topAnchor, constant: 40)
        ])
    }

    @objc private func closeTap() {
        if let nav = navigationController, nav.viewControllers.first !== self {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true, completion: nil)
        }
    }

    private func search(_ kw: String) {
        keyword = kw.trimmingCharacters(in: .whitespacesAndNewlines)
        token += 1
        items.removeAll()
        page = 1
        hasMore = true
        loading = false
        collection.reloadData()
        collection.setContentOffset(.zero, animated: false)
        guard !keyword.isEmpty else {
            empty.text = "输入关键词搜索全网内容"
            empty.isHidden = false
            return
        }
        empty.text = "搜索中…"
        empty.isHidden = false
        loadPage()
    }

    private func loadPage() {
        guard !loading, hasMore else { return }
        loading = true
        token += 1
        let my = token
        let current = page
        spinner.startAnimating()
        let path = "/list?area=&class=&year=&lang=&page=\(current)&wd=\(Query.encode(keyword))"
        API.shared.get(path) { [weak self] obj in
            guard let self = self, my == self.token else { return }
            self.loading = false
            self.spinner.stopAnimating()
            guard let obj = obj, let arr = obj["data"] as? [[String: Any]] else {
                if self.items.isEmpty {
                    self.empty.text = "搜索失败，请重试"
                    self.empty.isHidden = false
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
            self.items += list
            self.page = current + 1
            self.hasMore = list.count >= 12
            self.collection.reloadData()
            if self.items.isEmpty {
                self.empty.text = "没有找到「\(self.keyword)」相关内容"
                self.empty.isHidden = false
            } else {
                self.empty.isHidden = true
            }
        }
    }
}

extension SearchViewController: UITextFieldDelegate {

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        search(textField.text ?? "")
        return true
    }
}

extension SearchViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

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
        let item = items[indexPath.item]
        let vc = DetailViewController(vodId: item.id, fallbackName: item.name, fallbackPic: item.pic)
        navigationController?.pushViewController(vc, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collection else { return }
        let total = scrollView.contentSize.height
        if total > 0 && scrollView.contentOffset.y + scrollView.bounds.height > total - 600 {
            loadPage()
        }
    }
}
