import UIKit

/// 列表卡片：封面（2:3，底部渐变 + 更新备注）+ 评分角标 + 名称
final class GridCell: UICollectionViewCell {
    static let reuseID = "GridCell"

    private let thumb = UIImageView()
    private let fade = GradientView(colors: [UIColor(white: 0, alpha: 0), UIColor(white: 0, alpha: 0.85)])
    private let remarks = UILabel()
    private let scoreTag = UILabel()
    private let nameLabel = UILabel()
    private var currentKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = Theme.card
        contentView.layer.cornerRadius = 12
        contentView.layer.borderWidth = 0.5
        contentView.layer.borderColor = Theme.line.cgColor
        contentView.clipsToBounds = true

        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.surface
        thumb.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumb)

        fade.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(fade)

        remarks.font = Theme.font(10, .medium)
        remarks.textColor = UIColor(white: 1, alpha: 0.92)
        remarks.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(remarks)

        scoreTag.font = Theme.numFont(10, .semibold)
        scoreTag.textColor = Theme.gold
        scoreTag.textAlignment = .center
        scoreTag.backgroundColor = UIColor(white: 0, alpha: 0.55)
        scoreTag.layer.cornerRadius = 5
        scoreTag.clipsToBounds = true
        scoreTag.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scoreTag)

        nameLabel.font = Theme.font(12.5)
        nameLabel.textColor = Theme.txt
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        NSLayoutConstraint.activate([
            thumb.topAnchor.constraint(equalTo: contentView.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            thumb.heightAnchor.constraint(equalTo: thumb.widthAnchor, multiplier: 1.5),

            fade.leadingAnchor.constraint(equalTo: thumb.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: thumb.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: thumb.bottomAnchor),
            fade.heightAnchor.constraint(equalTo: thumb.heightAnchor, multiplier: 0.3),

            remarks.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 7),
            remarks.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -7),
            remarks.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -6),

            scoreTag.topAnchor.constraint(equalTo: thumb.topAnchor, constant: 6),
            scoreTag.trailingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: -6),
            scoreTag.widthAnchor.constraint(equalToConstant: 30),
            scoreTag.heightAnchor.constraint(equalToConstant: 16),

            nameLabel.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 7),
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 7),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -7)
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

    func bind(_ item: VodItem) {
        nameLabel.text = item.name

        let r = item.remarks
        remarks.text = r.isEmpty ? nil : r
        remarks.isHidden = r.isEmpty

        let s = item.score
        let hasScore = !s.isEmpty && s != "0" && s != "0.0"
        scoreTag.text = hasScore ? s : nil
        scoreTag.isHidden = !hasScore

        currentKey = item.pic
        if let cached = ImageStore.shared.cached(item.pic) {
            thumb.image = cached
            return
        }
        thumb.image = nil
        ImageStore.shared.image(for: item.pic) { [weak self] img in
            guard let self = self else { return }
            guard self.currentKey == item.pic else { return }
            self.thumb.image = img
        }
    }
}

/// 详情页的选集按钮
final class EpisodeCell: UICollectionViewCell {
    static let reuseID = "EpisodeCell"

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 9
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = Theme.line.cgColor
        contentView.backgroundColor = UIColor(white: 1, alpha: 0.05)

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
        contentView.backgroundColor = selected ? Theme.accent : UIColor(white: 1, alpha: 0.05)
        contentView.layer.borderColor = selected ? Theme.accent.cgColor : Theme.line.cgColor
    }
}
