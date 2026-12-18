import UIKit

enum Theme {
    static let bg = UIColor(red: 0.039, green: 0.039, blue: 0.055, alpha: 1)       // #0A0A0E
    static let bgTop = UIColor(red: 0.086, green: 0.063, blue: 0.110, alpha: 1)   // 顶部渐变
    static let surface = UIColor(red: 0.078, green: 0.078, blue: 0.106, alpha: 1)
    static let card = UIColor(red: 0.102, green: 0.102, blue: 0.133, alpha: 1)
    static let line = UIColor(white: 1, alpha: 0.08)
    static let txt = UIColor(white: 1, alpha: 0.96)
    static let dim = UIColor(red: 0.561, green: 0.561, blue: 0.612, alpha: 1)
    static let faint = UIColor(red: 0.400, green: 0.400, blue: 0.451, alpha: 1)
    static let accent = UIColor(red: 1.0, green: 0.216, blue: 0.373, alpha: 1)     // #FF375F
    static let accentDeep = UIColor(red: 0.851, green: 0.129, blue: 0.322, alpha: 1)
    static let gold = UIColor(red: 1.0, green: 0.769, blue: 0.302, alpha: 1)
    static let body = UIColor(white: 0.780, alpha: 1)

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
}

/// 渐变背景视图（CAGradientLayer 随视图尺寸自动铺满）
final class GradientView: UIView {
    override class var layerClass: AnyClass { return CAGradientLayer.self }

    var gradient: CAGradientLayer { return layer as! CAGradientLayer }

    init(colors: [UIColor],
         start: CGPoint = CGPoint(x: 0.5, y: 0),
         end: CGPoint = CGPoint(x: 0.5, y: 1)) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        gradient.colors = colors.map { $0.cgColor }
        gradient.startPoint = start
        gradient.endPoint = end
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
