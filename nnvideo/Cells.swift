import UIKit

/// 列表卡片：封面（2:3）+ 更新备注 + 名称
final class GridCell: UICollectionViewCell {
    static let reuseID = "GridCell"

    private let thumb = UIImageView()
    private let remarks = UILabel()
    private let nameLabel = UILabel()
    private var currentKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = Theme.card
        contentView.layer.cornerRadius = 10
        contentView.clipsToBounds = true

        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.line
        thumb.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumb)

        nameLabel.font = Theme.font(12.5)
        nameLabel.textColor = Theme.txt
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        remarks.font = Theme.font(10, .medium)
        remarks.textColor = .white
        remarks.backgroundColor = UIColor(white: 0, alpha: 0.62)
        remarks.layer.cornerRadius = 4
        remarks.clipsToBounds = true
        remarks.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(remarks)

        NSLayoutConstraint.activate([
            thumb.topAnchor.constraint(equalTo: contentView.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            thumb.heightAnchor.constraint(equalTo: thumb.widthAnchor, multiplier: 1.5),

            nameLabel.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 6),
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 7),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -7),

            remarks.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            remarks.bottomAnchor.constraint(equalTo: thumb.bottomAnchor, constant: -6),
            remarks.heightAnchor.constraint(equalToConstant: 16),
            remarks.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, constant: -12)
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
        remarks.text = r.isEmpty ? nil : " \(r) "
        remarks.isHidden = r.isEmpty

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
        contentView.layer.cornerRadius = 8
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = Theme.line.cgColor
        contentView.backgroundColor = Theme.card

        label.font = Theme.font(12)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ name: String, selected: Bool) {
        label.text = name
        label.textColor = selected ? Theme.accent : Theme.txt
        contentView.layer.borderColor = (selected ? Theme.accent : Theme.line).cgColor
    }
}
