import UIKit

/// 横向滚动的胶囊选择条（分类、筛选、播放源共用）
final class ChipBar: UIView {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var buttons: [UIButton] = []
    private var selectedIndex = 0

    var onSelect: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false

        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 38),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setItems(_ titles: [String], selected: Int) {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        buttons.removeAll()

        for (i, t) in titles.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Theme.font(13)
            b.layer.cornerRadius = 14
            b.layer.borderWidth = 1
            b.contentEdgeInsets = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            b.tag = i
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(b)
            buttons.append(b)
        }

        selectedIndex = max(0, min(selected, max(0, titles.count - 1)))
        styleAll()
    }

    func select(_ index: Int) {
        guard index >= 0, index < buttons.count else { return }
        selectedIndex = index
        styleAll()
        layoutIfNeeded()
        let b = buttons[index]
        let rect = b.convert(b.bounds, to: scroll).insetBy(dx: -40, dy: 0)
        scroll.scrollRectToVisible(rect, animated: true)
    }

    private func styleAll() {
        for (i, b) in buttons.enumerated() {
            let on = (i == selectedIndex)
            b.backgroundColor = on ? Theme.accent : Theme.card
            b.layer.borderColor = (on ? Theme.accent : Theme.line).cgColor
            b.setTitleColor(on ? UIColor.white : Theme.dim, for: .normal)
            b.titleLabel?.font = Theme.font(13, on ? .semibold : .regular)
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        selectedIndex = sender.tag
        styleAll()
        onSelect?(sender.tag)
    }
}
