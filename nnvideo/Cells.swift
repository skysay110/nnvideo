import UIKit

/// 网格卡片：封面（2:3，玻璃描边 + 底部渐变）+ 评分角标 + 名次角标 + 名称
final class GridCell: UICollectionViewCell {
    static let reuseID = "GridCell"

    private let thumb = UIImageView()
    private let frameBox = UIView()
    private let fade = GradientView(colors: [UIColor(white: 0, alpha: 0), UIColor(white: 0, alpha: 0.86)])
    private let remarks = UILabel()
    private let scoreTag = UILabel()
    private let rankTag = UILabel()
    private let nameLabel = UILabel()
    private let debugTag = UILabel()
    private var currentKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = .clear

        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.surface
        thumb.layer.cornerRadius = 14
        thumb.layer.cornerCurve = .continuous
        thumb.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumb)

        frameBox.backgroundColor = .clear
        frameBox.layer.cornerRadius = 14
        frameBox.layer.cornerCurve = .continuous
        frameBox.layer.borderWidth = 0.8
        frameBox.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        frameBox.isUserInteractionEnabled = false
        frameBox.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(frameBox)

        fade.layer.cornerRadius = 14
        fade.layer.cornerCurve = .continuous
        fade.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        fade.clipsToBounds = true
        fade.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(fade)

        remarks.font = Theme.font(9.5, .medium)
        remarks.textColor = UIColor(white: 1, alpha: 0.94)
        remarks.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(remarks)

        scoreTag.font = Theme.numFont(9.5, .bold)
        scoreTag.textColor = Theme.gold
        scoreTag.textAlignment = .center
        scoreTag.backgroundColor = UIColor(white: 0, alpha: 0.58)
        scoreTag.layer.cornerRadius = 6
        scoreTag.layer.cornerCurve = .continuous
        scoreTag.layer.borderWidth = 0.5
        scoreTag.layer.borderColor = Theme.gold.withAlphaComponent(0.35).cgColor
        scoreTag.clipsToBounds = true
        scoreTag.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scoreTag)

        rankTag.font = Theme.numFont(10, .heavy)
        rankTag.textColor = .black
        rankTag.textAlignment = .center
        rankTag.backgroundColor = Theme.gold
        rankTag.layer.cornerRadius = 7
        rankTag.layer.cornerCurve = .continuous
        rankTag.clipsToBounds = true
        rankTag.isHidden = true
        rankTag.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rankTag)

        nameLabel.font = Theme.font(12.5, .medium)
        nameLabel.textColor = Theme.txt
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        // 调试用：封面加载失败时在图上标出域名/原因，便于定位（正常加载时不可见）
        debugTag.font = Theme.font(8.5)
        debugTag.textColor = UIColor(white: 1, alpha: 0.55)
        debugTag.textAlignment = .center
        debugTag.numberOfLines = 3
        debugTag.isHidden = true
        debugTag.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(debugTag)

        NSLayoutConstraint.activate([
            thumb.topAnchor.constraint(equalTo: contentView.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            thumb.heightAnchor.constraint(equalTo: thumb.widthAnchor, multiplier: 1.5),

            frameBox.topAnchor.constraint(equalTo: thumb.topAnchor),
            frameBox.leadingAnchor.constraint(equalTo: thumb.leadingAnchor),
            frameBox.trailingAnchor.constraint(equalTo: thumb.trailingAnchor),
            frameBox.bottomAnchor.constraint(equalTo: thumb.bottomAnchor),

            fade.leadingAnchor.constraint(equalTo: thumb.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: thumb.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: thumb.bottomAnchor),
            fade.heightAnchor.constraint(equalTo: thumb.heightAnchor, multiplier: 0.34),

            remarks.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 7),
            remarks.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -6),
            remarks.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -6),

            scoreTag.topAnchor.constraint(equalTo: thumb.topAnchor, constant: 6),
            scoreTag.trailingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: -6),
            scoreTag.widthAnchor.constraint(equalToConstant: 30),
            scoreTag.heightAnchor.constraint(equalToConstant: 16),

            rankTag.leadingAnchor.constraint(equalTo: thumb.leadingAnchor, constant: 6),
            rankTag.topAnchor.constraint(equalTo: thumb.topAnchor, constant: 6),
            rankTag.widthAnchor.constraint(equalToConstant: 22),
            rankTag.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 7),
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2),

            debugTag.leadingAnchor.constraint(equalTo: thumb.leadingAnchor, constant: 4),
            debugTag.trailingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: -4),
            debugTag.centerYAnchor.constraint(equalTo: thumb.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumb.image = nil
        currentKey = ""
    }

    func bind(_ item: VodItem, rank: Int = 0) {
        nameLabel.text = item.name

        let r = item.remarks
        remarks.text = r.isEmpty ? nil : r
        remarks.isHidden = r.isEmpty

        let s = item.score
        let hasScore = !s.isEmpty && s != "0" && s != "0.0"
        scoreTag.text = hasScore ? s : nil
        scoreTag.isHidden = !hasScore

        if rank > 0 {
            rankTag.isHidden = false
            rankTag.text = "\(rank)"
            if rank == 1 {
                rankTag.backgroundColor = Theme.gold
                rankTag.textColor = .black
            } else if rank == 2 {
                rankTag.backgroundColor = Theme.silver
                rankTag.textColor = .black
            } else if rank == 3 {
                rankTag.backgroundColor = Theme.bronze
                rankTag.textColor = .black
            } else {
                rankTag.backgroundColor = UIColor(white: 0, alpha: 0.58)
                rankTag.textColor = UIColor(white: 1, alpha: 0.86)
            }
        } else {
            rankTag.isHidden = true
        }

        currentKey = item.pic
        debugTag.isHidden = true
        if let cached = ImageStore.shared.cached(item.pic) {
            thumb.image = cached
            return
        }
        thumb.image = nil
        ImageStore.shared.image(for: item.pic) { [weak self] img in
            guard let self = self else { return }
            guard self.currentKey == item.pic else { return }
            self.thumb.image = img
            if img == nil {
                let why = PosterLoader.shared.diagnosis(for: item.pic) ?? "?"
                self.debugTag.text = why
                self.debugTag.isHidden = false
            } else {
                self.debugTag.isHidden = true
            }
        }
    }
}

/// 详情页的选集按钮
final class EpisodeCell: UICollectionViewCell {
    static let reuseID = "EpisodeCell"

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10
        contentView.layer.cornerCurve = .continuous
        contentView.layer.borderWidth = 0.8
        contentView.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
        contentView.backgroundColor = UIColor(white: 1, alpha: 0.055)

        label.font = Theme.font(12)
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 3),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -3),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ name: String, selected: Bool) {
        label.text = name
        label.textColor = selected ? .white : Theme.txt
        label.font = Theme.font(12, selected ? .semibold : .regular)
        if selected {
            contentView.backgroundColor = Theme.accent
            contentView.layer.borderColor = UIColor(white: 1, alpha: 0.30).cgColor
        } else {
            contentView.backgroundColor = UIColor(white: 1, alpha: 0.055)
            contentView.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
        }
    }
}

/// 播放器里的选集列表行
final class EpisodeRowCell: UITableViewCell {
    static let reuseID = "EpisodeRowCell"

    private let nameLabel = UILabel()
    private let stateLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        nameLabel.font = Theme.font(14)
        nameLabel.textColor = Theme.txt
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        stateLabel.font = Theme.font(11)
        stateLabel.textColor = Theme.accent
        stateLabel.textAlignment = .right
        stateLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stateLabel)

        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            nameLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: stateLabel.leadingAnchor, constant: -8),

            stateLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            stateLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ name: String, current: Bool) {
        nameLabel.text = name
        setCurrent(current)
    }

    /// 只改「是否正在播放」的状态，不动标题
    func setCurrent(_ current: Bool) {
        nameLabel.textColor = current ? Theme.accent : Theme.txt
        nameLabel.font = Theme.font(14, current ? .semibold : .regular)
        stateLabel.text = current ? "正在播放" : ""
    }
}

/// 历史记录行：玻璃卡片 + 封面 + 进度
final class HistoryCell: UITableViewCell {
    static let reuseID = "HistoryCell"

    private let card = GlassView(tone: .regular, radius: 18)
    private let thumb = UIImageView()
    private let nameLabel = UILabel()
    private let metaLabel = UILabel()
    private let timeLabel = UILabel()
    private let track = UIView()
    private let fill = UIView()
    private let playIcon = UIImageView()
    private var currentKey = ""
    private var fillWidth: NSLayoutConstraint?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.backgroundColor = .clear

        card.isUserInteractionEnabled = false
        contentView.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false

        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.surface
        thumb.layer.cornerRadius = 10
        thumb.layer.cornerCurve = .continuous
        thumb.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumb)

        nameLabel.font = Theme.font(14, .semibold)
        nameLabel.textColor = Theme.txt
        nameLabel.numberOfLines = 1
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        metaLabel.font = Theme.font(11.5)
        metaLabel.textColor = Theme.dim
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(metaLabel)

        timeLabel.font = Theme.font(10.5)
        timeLabel.textColor = Theme.faint
        timeLabel.textAlignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(timeLabel)

        track.backgroundColor = UIColor(white: 1, alpha: 0.10)
        track.layer.cornerRadius = 1.5
        track.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(track)

        fill.backgroundColor = Theme.accent
        fill.layer.cornerRadius = 1.5
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        playIcon.image = UIImage(systemName: "play.circle.fill")
        playIcon.tintColor = UIColor(white: 1, alpha: 0.72)
        playIcon.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(playIcon)

        fillWidth = fill.widthAnchor.constraint(equalToConstant: 0)
        fillWidth?.isActive = true

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),

            thumb.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            thumb.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            thumb.widthAnchor.constraint(equalToConstant: 50),
            thumb.heightAnchor.constraint(equalToConstant: 70),

            nameLabel.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: 11),
            nameLabel.topAnchor.constraint(equalTo: thumb.topAnchor, constant: 4),
            nameLabel.trailingAnchor.constraint(equalTo: timeLabel.leadingAnchor, constant: -8),

            timeLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            timeLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            timeLabel.widthAnchor.constraint(equalToConstant: 62),

            metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            metaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 5),
            metaLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),

            track.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            track.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -40),
            track.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -4),
            track.heightAnchor.constraint(equalToConstant: 3),

            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),

            playIcon.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -13),
            playIcon.bottomAnchor.constraint(equalTo: track.bottomAnchor, constant: 2),
            playIcon.widthAnchor.constraint(equalToConstant: 20),
            playIcon.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumb.image = nil
        currentKey = ""
    }

    func bind(_ record: WatchRecord) {
        nameLabel.text = record.vodName
        let ep = record.episodeName.isEmpty ? "第 \(record.index + 1) 集" : record.episodeName
        var bits = [ep]
        if record.duration > 0 {
            bits.append("\(Theme.duration(record.position)) / \(Theme.duration(record.duration))")
        }
        if record.position > 0 && record.duration > 0 {
            let pct = min(1.0, record.position / record.duration)
            bits.append("\(Int(pct * 100))%")
        }
        metaLabel.text = bits.joined(separator: " · ")
        timeLabel.text = Theme.relative(record.updatedAt)

        track.layoutIfNeeded()
        let ratio: CGFloat = record.duration > 0 ? CGFloat(min(1.0, max(0.0, record.position / record.duration))) : 0
        fillWidth?.constant = max(2, track.bounds.width * ratio)

        currentKey = record.pic
        if let cached = ImageStore.shared.cached(record.pic) {
            thumb.image = cached
            return
        }
        thumb.image = nil
        ImageStore.shared.image(for: record.pic) { [weak self] img in
            guard let self = self else { return }
            guard self.currentKey == record.pic else { return }
            self.thumb.image = img
        }
    }
}
