import UIKit

/// 胶囊选择条的两种视觉：主分类（品牌渐变填充 + 光晕）/ 次级筛选（玻璃描边）
enum ChipStyle {
    case strong
    case soft
}

/// 横向滚动的玻璃胶囊选择条（主分类、筛选条件、播放源共用）
final class ChipBar: UIView {

    var onSelect: ((Int) -> Void)?

    private(set) var selectedIndex = 0
    private let style: ChipStyle
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var chips: [ChipPill] = []
    private let fixedHeight: CGFloat

    var barHeight: CGFloat {
        return fixedHeight
    }

    init(style: ChipStyle = .strong) {
        self.style = style
        self.fixedHeight = style == .strong ? 38 : 34
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
        ])

        let hc = heightAnchor.constraint(equalToConstant: fixedHeight)
        hc.priority = UILayoutPriority(750)
        hc.isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: fixedHeight)
    }

    func setItems(_ items: [String], selected: Int = 0) {
        for chip in chips {
            stack.removeArrangedSubview(chip)
            chip.removeFromSuperview()
        }
        chips.removeAll()

        for (i, title) in items.enumerated() {
            let pill = ChipPill(title: title, soft: style == .soft)
            pill.tag = i
            pill.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
            stack.addArrangedSubview(pill)
            chips.append(pill)
        }
        selectedIndex = min(max(0, selected), max(0, items.count - 1))
        for (i, chip) in chips.enumerated() {
            chip.setOn(i == selectedIndex)
        }
    }

    func select(_ index: Int) {
        guard index >= 0, index < chips.count else { return }
        selectedIndex = index
        for (i, chip) in chips.enumerated() {
            chip.setOn(i == index)
        }
        let chip = chips[index]
        let rect = chip.convert(chip.bounds, to: scroll).insetBy(dx: -24, dy: 0)
        scroll.scrollRectToVisible(rect, animated: true)
    }

    @objc private func tap(_ sender: ChipPill) {
        guard sender.tag != selectedIndex else { return }
        select(sender.tag)
        onSelect?(sender.tag)
    }
}

private final class ChipPill: UIControl {

    private let grad = CAGradientLayer()
    private let shine = CAGradientLayer()
    private let label = UILabel()
    private let soft: Bool

    /// 按下时像系统液态玻璃那样轻微鼓起来，松手回弹
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            if isHighlighted {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            UIView.animate(withDuration: isHighlighted ? 0.16 : 0.38,
                           delay: 0,
                           usingSpringWithDamping: isHighlighted ? 0.7 : 0.5,
                           initialSpringVelocity: isHighlighted ? 0.4 : 0.9,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted
                    ? CGAffineTransform(scaleX: 1.07, y: 1.07)
                    : .identity
            }
        }
    }

    init(title: String, soft: Bool) {
        self.soft = soft
        super.init(frame: .zero)
        layer.cornerCurve = .continuous
        grad.cornerCurve = .continuous
        shine.cornerCurve = .continuous
        shine.colors = [UIColor(white: 1, alpha: 0.20).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        shine.startPoint = CGPoint(x: 0.5, y: 0)
        shine.endPoint = CGPoint(x: 0.5, y: 1)
        layer.addSublayer(grad)
        layer.addSublayer(shine)

        label.text = title
        label.font = Theme.font(soft ? 12 : 13, soft ? .medium : .semibold)
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        let inset: CGFloat = soft ? 13 : 16
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: soft ? 30 : 34),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset)
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
        setOn(false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let r = bounds.height / 2
        grad.frame = bounds
        grad.cornerRadius = r
        shine.frame = bounds
        shine.cornerRadius = r
        layer.cornerRadius = r
        CATransaction.commit()
        // 文字永远在最上层
        bringSubviewToFront(label)
    }

    func setOn(_ value: Bool) {
        if value {
            if soft {
                grad.colors = [UIColor(red: 1.0, green: 0.22, blue: 0.42, alpha: 0.34).cgColor,
                               UIColor(red: 0.62, green: 0.35, blue: 1.0, alpha: 0.28).cgColor]
                layer.borderWidth = 0.8
                layer.borderColor = UIColor(red: 1.0, green: 0.45, blue: 0.60, alpha: 0.72).cgColor
                label.textColor = .white
                label.font = Theme.font(12, .semibold)
                layer.shadowOpacity = 0
            } else {
                grad.colors = [UIColor(red: 1.0, green: 0.26, blue: 0.42, alpha: 1).cgColor,
                               UIColor(red: 0.86, green: 0.16, blue: 0.52, alpha: 1).cgColor]
                layer.borderWidth = 0.8
                layer.borderColor = UIColor(white: 1, alpha: 0.28).cgColor
                label.textColor = .white
                label.font = Theme.font(13, .bold)
                layer.shadowColor = UIColor(red: 1.0, green: 0.20, blue: 0.45, alpha: 1).cgColor
                layer.shadowOpacity = 0.38
                layer.shadowRadius = 10
                layer.shadowOffset = CGSize(width: 0, height: 4)
            }
            isAccessibilityElement = true
            accessibilityTraits = [.button, .selected]
        } else {
            grad.colors = [UIColor(white: 1, alpha: soft ? 0.075 : 0.085).cgColor,
                           UIColor(white: 1, alpha: soft ? 0.045 : 0.055).cgColor]
            layer.borderWidth = 0.6
            layer.borderColor = UIColor(white: 1, alpha: soft ? 0.10 : 0.12).cgColor
            label.textColor = soft ? Theme.dim : UIColor(white: 1, alpha: 0.84)
            label.font = Theme.font(soft ? 12 : 13, soft ? .medium : .semibold)
            layer.shadowOpacity = 0
            accessibilityTraits = .button
        }
        alpha = 1
    }
}
