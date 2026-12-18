import UIKit

enum Theme {
    static let bg = UIColor(red: 0.024, green: 0.024, blue: 0.039, alpha: 1)
    static let bgTop = UIColor(red: 0.055, green: 0.043, blue: 0.094, alpha: 1)
    static let surface = UIColor(red: 0.071, green: 0.071, blue: 0.098, alpha: 1)
    static let card = UIColor(red: 0.090, green: 0.090, blue: 0.125, alpha: 1)
    static let line = UIColor(white: 1, alpha: 0.10)
    static let txt = UIColor(white: 1, alpha: 0.97)
    static let dim = UIColor(red: 0.616, green: 0.616, blue: 0.678, alpha: 1)
    static let faint = UIColor(red: 0.416, green: 0.416, blue: 0.478, alpha: 1)
    static let body = UIColor(white: 0.80, alpha: 1)
    static let accent = UIColor(red: 1.0, green: 0.176, blue: 0.333, alpha: 1)
    static let accent2 = UIColor(red: 0.588, green: 0.353, blue: 1.0, alpha: 1)
    static let accentDeep = UIColor(red: 0.80, green: 0.09, blue: 0.28, alpha: 1)
    static let gold = UIColor(red: 1.0, green: 0.780, blue: 0.322, alpha: 1)
    static let silver = UIColor(red: 0.78, green: 0.80, blue: 0.86, alpha: 1)
    static let bronze = UIColor(red: 0.85, green: 0.55, blue: 0.32, alpha: 1)
    static let mint = UIColor(red: 0.20, green: 0.84, blue: 0.72, alpha: 1)
    /// 首页品牌绿（分类选中、筛选选中、悬浮按钮）
    static let green = UIColor(red: 0.35, green: 0.91, blue: 0.24, alpha: 1)

    static let brandColors: [UIColor] = [UIColor(red: 1.0, green: 0.176, blue: 0.333, alpha: 1),
                                         UIColor(red: 0.588, green: 0.353, blue: 1.0, alpha: 1)]

    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: weight)
    }

    /// 数字/评分用等宽数字，排版更稳
    static func numFont(_ size: CGFloat, _ weight: UIFont.Weight = .medium) -> UIFont {
        return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func glow(_ view: UIView, color: UIColor, radius: CGFloat = 10, opacity: Float = 0.45) {
        view.layer.shadowColor = color.cgColor
        view.layer.shadowOpacity = opacity
        view.layer.shadowRadius = radius
        view.layer.shadowOffset = CGSize(width: 0, height: 4)
    }

    static func duration(_ sec: Double) -> String {
        guard sec.isFinite, sec > 0 else { return "00:00" }
        let total = Int(sec.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func relative(_ ts: Double) -> String {
        let now = Date().timeIntervalSince1970
        let diff = max(0, now - ts)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
        if diff < 86400 { return "\(Int(diff / 3600)) 小时前" }
        if diff < 86400 * 7 { return "\(Int(diff / 86400)) 天前" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
}

/// 渐变视图（CAGradientLayer 随视图尺寸自动铺满）
final class GradientView: UIView {
    override class var layerClass: AnyClass { return CAGradientLayer.self }

    var gradient: CAGradientLayer { return layer as! CAGradientLayer }

    init(colors: [UIColor],
         locations: [NSNumber]? = nil,
         start: CGPoint = CGPoint(x: 0.5, y: 0),
         end: CGPoint = CGPoint(x: 0.5, y: 1)) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        gradient.colors = colors.map { $0.cgColor }
        if let loc = locations { gradient.locations = loc }
        gradient.startPoint = start
        gradient.endPoint = end
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 深色底 + 柔和彩色光斑（液态玻璃的“环境光”底座）
final class AuroraBackground: UIView {
    private let base = GradientView(colors: [UIColor(red: 0.070, green: 0.055, blue: 0.115, alpha: 1),
                                             UIColor(red: 0.024, green: 0.024, blue: 0.039, alpha: 1)],
                                    locations: [0.0, 0.72])
    private let blobA = CAGradientLayer()
    private let blobB = CAGradientLayer()
    private let blobC = CAGradientLayer()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = Theme.bg
        addSubview(base)
        base.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            base.topAnchor.constraint(equalTo: topAnchor),
            base.leadingAnchor.constraint(equalTo: leadingAnchor),
            base.trailingAnchor.constraint(equalTo: trailingAnchor),
            base.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        AuroraBackground.setup(blobA, color: Theme.accent, alpha: 0.30)
        AuroraBackground.setup(blobB, color: Theme.accent2, alpha: 0.26)
        AuroraBackground.setup(blobC, color: Theme.mint, alpha: 0.10)
        layer.addSublayer(blobA)
        layer.addSublayer(blobB)
        layer.addSublayer(blobC)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func setup(_ l: CAGradientLayer, color: UIColor, alpha: CGFloat) {
        l.type = .radial
        l.colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor]
        l.locations = [0.0, 1.0]
        l.startPoint = CGPoint(x: 0.5, y: 0.5)
        l.endPoint = CGPoint(x: 1.0, y: 1.0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }
        let s = max(w, h)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blobA.frame = CGRect(x: -w * 0.30, y: -h * 0.10, width: s * 0.85, height: s * 0.62)
        blobB.frame = CGRect(x: w * 0.42, y: h * 0.06, width: s * 0.75, height: s * 0.55)
        blobC.frame = CGRect(x: -w * 0.10, y: h * 0.55, width: s * 0.70, height: s * 0.50)
        CATransaction.commit()
    }
}
