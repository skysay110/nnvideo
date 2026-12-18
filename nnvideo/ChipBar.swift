import UIKit

/// 胶囊选择条的两种视觉：主分类（实心高亮 + 光晕）/ 次级筛选（描边淡填充）
enum ChipStyle {
    case strong
    case soft
}

/// 横向滚动的胶囊选择条（主分类、筛选条件、播放源共用）
final class ChipBar: UIView {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var buttons: [UIButton] = []
    private var selectedIndex = 0

    private let style: ChipStyle
    var onSelect: ((Int) -> Void)?

    var barHeight: CGFloat {
        return style == .strong ? 34 : 30
    }

    init(style: ChipStyle = .strong) {
        self.style = style
        super.init(frame: .zero)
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
            heightAnchor.constraint(equalToConstant: barHeight),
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

        let capH: CGFloat = style == .strong ? 34 : 30
        for (i, t) in titles.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Theme.font(style == .strong ? 13.5 : 12.5)
            b.layer.cornerRadius = capH / 2
            b.layer.borderWidth = 1
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: style == .strong ? 15 : 12,
                                               bottom: 0, right: style == .strong ? 15 : 12)
            b.heightAnchor.constraint(equalToConstant: capH).isActive = true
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
        let rect = b.convert(b.bounds, to: scroll).insetBy(dx: -60, dy: 0)
        scroll.scrollRectToVisible(rect, animated: true)
    }

    private func styleAll() {
        for (i, b) in buttons.enumerated() {
            let on = (i == selectedIndex)
            if style == .strong {
                b.backgroundColor = on ? Theme.accent : UIColor(white: 1, alpha: 0.06)
                b.layer.borderColor = (on ? Theme.accent : Theme.line).cgColor
                b.setTitleColor(on ? .white : Theme.dim, for: .normal)
                b.titleLabel?.font = Theme.font(13.5, on ? .semibold : .regular)
                if on {
                    Theme.glow(b, color: Theme.accent, radius: 8, opacity: 0.5)
                } else {
                    b.layer.shadowOpacity = 0
                }
            } else {
                b.backgroundColor = on ? Theme.accent.withAlphaComponent(0.16) : UIColor(white: 1, alpha: 0.04)
                b.layer.borderColor = (on ? Theme.accent.withAlphaComponent(0.75) : Theme.line).cgColor
                b.setTitleColor(on ? Theme.accent : Theme.dim, for: .normal)
                b.titleLabel?.font = Theme.font(12.5, on ? .semibold : .regular)
                b.layer.shadowOpacity = 0
            }
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        guard sender.tag != selectedIndex else { return }
        selectedIndex = sender.tag
        styleAll()
        onSelect?(sender.tag)
    }
}
