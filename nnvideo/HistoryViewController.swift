import UIKit

/// 观看历史：继续观看入口 + 进度 + 左滑删除
final class HistoryViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let header = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let clearButton = GlassButton(title: "清空", icon: "trash")
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private let emptyIcon = UIImageView()

    private var records: [WatchRecord] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                               name: .nnScrollToTop, object: nil)
    }

    @objc private func onScrollTop() {
        let top = -table.adjustedContentInset.top
        table.setContentOffset(CGPoint(x: 0, y: top), animated: true)
    }

    @objc private func onPullRefresh() {
        reload()
        table.refreshControl?.endRefreshing()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    private func buildUI() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        titleLabel.text = "历史"
        titleLabel.font = Theme.font(23, .heavy)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        subtitleLabel.text = "接着上次的地方继续看"
        subtitleLabel.font = Theme.font(11)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.45)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(subtitleLabel)

        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.addTarget(self, action: #selector(clearTap), for: .touchUpInside)
        header.addSubview(clearButton)

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.rowHeight = 100
        table.showsVerticalScrollIndicator = false
        table.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 110, right: 0)
        table.dataSource = self
        table.delegate = self
        table.register(HistoryCell.self, forCellReuseIdentifier: HistoryCell.reuseID)

        let rc = UIRefreshControl()
        rc.tintColor = UIColor(white: 1, alpha: 0.5)
        rc.addTarget(self, action: #selector(onPullRefresh), for: .valueChanged)
        table.refreshControl = rc
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)

        emptyIcon.image = UIImage(systemName: "clock.arrow.circlepath")
        emptyIcon.tintColor = UIColor(white: 1, alpha: 0.18)
        emptyIcon.contentMode = .scaleAspectFit
        emptyIcon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyIcon)

        emptyLabel.text = "还没有观看记录\n看过的内容会自动出现在这里"
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = Theme.font(12.5)
        emptyLabel.textColor = Theme.faint
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            aurora.topAnchor.constraint(equalTo: view.topAnchor),
            aurora.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            aurora.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            aurora.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.bottomAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 10),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 6),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor, constant: 1),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            clearButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            clearButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 82),
            clearButton.heightAnchor.constraint(equalToConstant: 40),

            table.topAnchor.constraint(equalTo: header.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyIcon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyIcon.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            emptyIcon.widthAnchor.constraint(equalToConstant: 56),
            emptyIcon.heightAnchor.constraint(equalToConstant: 56),

            emptyLabel.topAnchor.constraint(equalTo: emptyIcon.bottomAnchor, constant: 14),
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])
    }

    private func reload() {
        records = HistoryStore.shared.all
        table.reloadData()
        let isEmpty = records.isEmpty
        emptyLabel.isHidden = !isEmpty
        emptyIcon.isHidden = !isEmpty
        table.isHidden = isEmpty
        subtitleLabel.text = isEmpty ? "接着上次的地方继续看" : "\(records.count) 部内容 · 接着上次的地方继续看"
    }

    @objc private func clearTap() {
        guard !records.isEmpty else { return }
        let alert = UIAlertController(title: "清空观看历史？", message: "所有进度记忆会被清除", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { [weak self] _ in
            HistoryStore.shared.clear()
            self?.reload()
        })
        present(alert, animated: true, completion: nil)
    }
}

extension HistoryViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return records.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: HistoryCell.reuseID, for: indexPath) as! HistoryCell
        cell.bind(records[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let r = records[indexPath.row]
        let vc = DetailViewController(vodId: r.vodId, fallbackName: r.vodName, fallbackPic: r.pic)
        navigationController?.pushViewController(vc, animated: true)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
        -> UISwipeActionsConfiguration? {
        let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            guard let self = self, indexPath.row < self.records.count else {
                done(false)
                return
            }
            HistoryStore.shared.remove(self.records[indexPath.row].vodId)
            self.reload()
            done(true)
        }
        action.backgroundColor = Theme.accent
        return UISwipeActionsConfiguration(actions: [action])
    }
}
