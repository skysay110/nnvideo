import UIKit

/// 我的下载：离线缓存的视频列表，点开直接本地播放
final class DownloadsViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let header = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let clearButton = GlassIconButton(icon: "trash", size: 38)
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private let emptyIcon = UIImageView()

    private var items: [DownloadTask] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        DownloadManager.shared.onChange = { [weak self] in
            self?.reload()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(onScrollTop),
                                               name: .nnScrollToTop, object: nil)
    }

    deinit {
        DownloadManager.shared.onChange = nil
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    @objc private func onScrollTop() {
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: true)
    }

    private func buildUI() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        titleLabel.text = "我的下载"
        titleLabel.font = Theme.font(23, .heavy)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        subtitleLabel.text = "缓存好的片子，没网也能看"
        subtitleLabel.font = Theme.font(11)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.45)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(subtitleLabel)

        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.addTarget(self, action: #selector(clearTap), for: .touchUpInside)
        header.addSubview(clearButton)

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.rowHeight = 82
        table.showsVerticalScrollIndicator = false
        table.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 110, right: 0)
        table.dataSource = self
        table.delegate = self
        table.register(DownloadCell.self, forCellReuseIdentifier: DownloadCell.reuseID)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)

        emptyIcon.image = UIImage(systemName: "arrow.down.circle")
        emptyIcon.tintColor = UIColor(white: 1, alpha: 0.18)
        emptyIcon.contentMode = .scaleAspectFit
        emptyIcon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyIcon)

        emptyLabel.text = "还没有缓存内容\n在详情页点「下载」就能存到这儿"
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
        items = DownloadManager.shared.tasks
        table.reloadData()
        let isEmpty = items.isEmpty
        emptyLabel.isHidden = !isEmpty
        emptyIcon.isHidden = !isEmpty
        table.isHidden = isEmpty
        subtitleLabel.text = isEmpty ? "缓存好的片子，没网也能看" : "\(items.count) 个缓存 · 没网也能看"
    }

    @objc private func clearTap() {
        guard !items.isEmpty else { return }
        let alert = UIAlertController(title: "清空所有缓存？", message: "已经缓存的视频文件会被删除", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "全部删除", style: .destructive) { _ in
            DownloadManager.shared.removeAll()
        })
        present(alert, animated: true, completion: nil)
    }
}

extension DownloadsViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: DownloadCell.reuseID, for: indexPath) as! DownloadCell
        cell.bind(items[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let t = items[indexPath.row]
        guard t.state == .done else {
            let alert = UIAlertController(title: t.state == .failed ? "这条没下成" : "还在缓存",
                                          message: t.state == .failed ? (t.note.isEmpty ? "换个线路再试" : t.note)
                                                                      : "进度 \(Int(t.progress * 100))%",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true, completion: nil)
            return
        }
        // 优先播本地文件（mp4 / HLS 的本地列表），没有本地再回落到远端地址
        var src = t.fileURL.absoluteString
        var isLocal = FileManager.default.fileExists(atPath: t.fileURL.path)
        if !isLocal, !t.localPath.isEmpty, FileManager.default.fileExists(atPath: t.localPath) {
            src = URL(fileURLWithPath: t.localPath).absoluteString
            isLocal = true
        }
        if !isLocal {
            guard !t.playURL.isEmpty else { return }
            src = t.playURL
        }
        let episode = Episode(name: t.title, url: src)
        let session = PlaySession(vodId: t.vodId, vodName: t.vodName,
                                  pic: "", playerId: "local",
                                  sourceIndex: 0, episodes: [episode], index: 0)
        PlayerHost.shared.play(session: session)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
        -> UISwipeActionsConfiguration? {
        let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            guard let self = self, indexPath.row < self.items.count else {
                done(false)
                return
            }
            DownloadManager.shared.remove(id: self.items[indexPath.row].id)
            done(true)
        }
        action.backgroundColor = Theme.accent
        return UISwipeActionsConfiguration(actions: [action])
    }
}

/// 下载列表的一行：标题 + 状态/进度
final class DownloadCell: UITableViewCell {

    static let reuseID = "DownloadCell"

    private let box = UIView()
    private let icon = UIImageView()
    private let title = UILabel()
    private let sub = UILabel()
    private let bar = UIView()
    private let barFill = UIView()
    private var barWidth: NSLayoutConstraint?
    private var key = ""

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.backgroundColor = .clear

        box.backgroundColor = UIColor(white: 1, alpha: 0.06)
        box.layer.cornerRadius = 14
        box.layer.cornerCurve = .continuous
        box.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(box)

        icon.image = UIImage(systemName: "play.rectangle.fill")
        icon.tintColor = Theme.green
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(icon)

        title.font = Theme.font(14.5, .semibold)
        title.textColor = .white
        title.numberOfLines = 2
        title.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(title)

        sub.font = Theme.font(11.5)
        sub.textColor = UIColor(white: 1, alpha: 0.5)
        sub.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(sub)

        bar.backgroundColor = UIColor(white: 1, alpha: 0.12)
        bar.layer.cornerRadius = 1.5
        bar.clipsToBounds = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(bar)

        barFill.backgroundColor = Theme.green
        barFill.layer.cornerRadius = 1.5
        barFill.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(barFill)

        barWidth = barFill.widthAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            box.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            box.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            box.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5),

            icon.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 26),

            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            title.topAnchor.constraint(equalTo: box.topAnchor, constant: 16),

            sub.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            sub.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),

            bar.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            bar.topAnchor.constraint(equalTo: sub.bottomAnchor, constant: 7),
            bar.heightAnchor.constraint(equalToConstant: 3),

            barFill.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: bar.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            barWidth!
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        barWidth?.constant = bar.bounds.width * CGFloat(currentProgress)
    }

    private var currentProgress: Double = 0

    func bind(_ t: DownloadTask) {
        title.text = t.title
        currentProgress = t.state == .done ? 1 : t.progress
        switch t.state {
        case .done:
            sub.text = "已完成 · \(DownloadManager.sizeText(t.byteSize))"
            bar.isHidden = true
            icon.image = UIImage(systemName: "play.rectangle.fill")
            icon.tintColor = Theme.green
        case .running:
            sub.text = "缓存中 \(Int(t.progress * 100))%"
            bar.isHidden = false
            icon.image = UIImage(systemName: "arrow.down.circle")
            icon.tintColor = UIColor(white: 1, alpha: 0.7)
        case .waiting:
            sub.text = "排队中"
            bar.isHidden = false
            icon.image = UIImage(systemName: "clock")
            icon.tintColor = UIColor(white: 1, alpha: 0.5)
        case .failed:
            sub.text = t.note.isEmpty ? "缓存失败，换个线路再试" : t.note
            bar.isHidden = true
            icon.image = UIImage(systemName: "exclamationmark.triangle")
            icon.tintColor = Theme.accent
        }
        setNeedsLayout()
    }
}
