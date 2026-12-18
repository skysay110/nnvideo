import UIKit

/// 胶囊选择条的两种视觉：主分类（品牌色）/ 次级筛选（浅色）
enum ChipStyle {
    case strong
    case soft
}

/// 系统分段控件（UISegmentedControl）横向容器
/// iOS 26 上自带液态玻璃分段样式，选中块由系统绘制和动画
final class ChipBar: UIView {

    var onSelect: ((Int) -> Void)?
    private(set) var selectedIndex = 0

    private let style: ChipStyle
    private let scroll = UIScrollView()
    private let seg = UISegmentedControl()
    private let fixedHeight: CGFloat

    var barHeight: CGFloat { return fixedHeight }

    init(style: ChipStyle = .strong) {
        self.style = style
        self.fixedHeight = style == .strong ? 40 : 36
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        seg.selectedSegmentTintColor = style == .strong
            ? Theme.accent
            : UIColor(white: 1, alpha: 0.18)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(white: 1, alpha: 0.72),
                                    .font: Theme.font(style == .strong ? 13 : 12, .medium)],
                                   for: .normal)
        seg.setTitleTextAttributes([.foregroundColor: UIColor.white,
                                    .font: Theme.font(style == .strong ? 13 : 12, .semibold)],
                                   for: .selected)
        seg.apportionsSegmentWidthsByContent = true
        seg.addTarget(self, action: #selector(changed), for: .valueChanged)
        seg.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(seg)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            seg.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            seg.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            seg.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
            seg.heightAnchor.constraint(equalToConstant: style == .strong ? 34 : 30)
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
        seg.removeAllSegments()
        for (i, title) in items.enumerated() {
            seg.insertSegment(withTitle: title, at: i, animated: false)
        }
        let idx = min(max(0, selected), max(0, items.count - 1))
        seg.selectedSegmentIndex = items.isEmpty ? UISegmentedControl.noSegment : idx
        selectedIndex = idx
    }

    func select(_ index: Int) {
        guard index >= 0, index < seg.numberOfSegments else { return }
        seg.selectedSegmentIndex = index
        selectedIndex = index
    }

    @objc private func changed() {
        let idx = seg.selectedSegmentIndex
        guard idx != UISegmentedControl.noSegment else { return }
        selectedIndex = idx
        onSelect?(idx)
    }
}
