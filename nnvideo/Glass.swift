import UIKit

/// 运行时记录：当前是否真的在用系统液态玻璃（用于界面自检显示）
enum GlassRuntime {
    static var usesSystemGlass = false
}

enum GlassTone {
    case regular
    case clear
    case dark

    var blurStyle: UIBlurEffect.Style {
        switch self {
        case .regular: return .systemUltraThinMaterialDark
        case .clear: return .systemThinMaterialDark
        case .dark: return .systemChromeMaterialDark
        }
    }

    var tintTop: CGFloat {
        switch self {
        case .regular: return 0.16
        case .clear: return 0.10
        case .dark: return 0.20
        }
    }

    var tintBottom: CGFloat {
        switch self {
        case .regular: return 0.05
        case .clear: return 0.02
        case .dark: return 0.10
        }
    }
}

/// 液态玻璃容器：模糊材质 + 顶部镜面高光 + 内描边 + 柔和外阴影
class GlassView: UIView {

    let content = UIView()

    private let clip = UIView()
    private let blur = UIVisualEffectView(effect: nil)
    private let tint = CAGradientLayer()
    private let sheen = CAGradientLayer()
    private let edge = CAShapeLayer()
    private let radius: CGFloat
    private let tone: GlassTone
    /// iOS 26+ 走系统官方液态玻璃（UIGlassEffect），老系统回落自绘仿制
    private(set) var usesSystemGlass = false

    init(tone: GlassTone = .regular, radius: CGFloat = 24) {
        self.tone = tone
        self.radius = radius
        super.init(frame: .zero)
        backgroundColor = .clear
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.42
        layer.shadowRadius = 22
        layer.shadowOffset = CGSize(width: 0, height: 12)

        clip.translatesAutoresizingMaskIntoConstraints = false
        clip.layer.cornerRadius = radius
        clip.layer.cornerCurve = .continuous
        clip.clipsToBounds = true
        clip.backgroundColor = UIColor(white: 1, alpha: 0.02)
        addSubview(clip)

        if #available(iOS 26.0, *) {
            var style: UIGlassEffect.Style = .regular
            if case .clear = tone { style = .clear }
            blur.effect = UIGlassEffect(style: style)
            blur.layer.cornerRadius = radius
            blur.layer.cornerCurve = .continuous
            blur.clipsToBounds = true
            usesSystemGlass = true
            GlassRuntime.usesSystemGlass = true
        } else {
            blur.effect = UIBlurEffect(style: tone.blurStyle)
        }
        blur.isUserInteractionEnabled = false
        blur.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(blur)

        tint.locations = [0.0, 1.0]
        tint.startPoint = CGPoint(x: 0.5, y: 0)
        tint.endPoint = CGPoint(x: 0.5, y: 1)
        clip.layer.addSublayer(tint)

        sheen.type = .radial
        sheen.locations = [0.0, 1.0]
        sheen.startPoint = CGPoint(x: 0.28, y: 0.0)
        sheen.endPoint = CGPoint(x: 0.95, y: 0.75)
        clip.layer.addSublayer(sheen)

        edge.fillColor = UIColor.clear.cgColor
        edge.strokeColor = UIColor(white: 1, alpha: 0.20).cgColor
        edge.lineWidth = 0.8
        clip.layer.addSublayer(edge)

        content.translatesAutoresizingMaskIntoConstraints = false
        content.backgroundColor = .clear
        clip.addSubview(content)

        NSLayoutConstraint.activate([
            clip.topAnchor.constraint(equalTo: topAnchor),
            clip.leadingAnchor.constraint(equalTo: leadingAnchor),
            clip.trailingAnchor.constraint(equalTo: trailingAnchor),
            clip.bottomAnchor.constraint(equalTo: bottomAnchor),

            blur.topAnchor.constraint(equalTo: clip.topAnchor),
            blur.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: clip.bottomAnchor),

            content.topAnchor.constraint(equalTo: clip.topAnchor),
            content.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: clip.bottomAnchor)
        ])

        applyTone()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func applyTone() {
        if usesSystemGlass {
            // 系统液态玻璃：不要在自己身上再压底色/高光/描边，否则会盖掉系统的折射和边缘光
            clip.backgroundColor = .clear
            tint.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor]
            sheen.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor]
            edge.isHidden = true
            layer.shadowOpacity = 0.26
            layer.shadowRadius = 16
            layer.shadowOffset = CGSize(width: 0, height: 8)
            return
        }
        tint.colors = [UIColor(white: 1, alpha: tone.tintTop).cgColor,
                       UIColor(white: 1, alpha: tone.tintBottom).cgColor]
        sheen.colors = [UIColor(white: 1, alpha: 0.13).cgColor,
                        UIColor(white: 1, alpha: 0.0).cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        tint.frame = clip.bounds
        sheen.frame = clip.bounds
        let line = max(0.6, 1.0 / UIScreen.main.scale)
        let path = UIBezierPath(roundedRect: clip.bounds.insetBy(dx: line / 2, dy: line / 2),
                                cornerRadius: max(0, radius - line / 2))
        edge.frame = clip.bounds
        edge.path = path.cgPath
        edge.lineWidth = line
        CATransaction.commit()
    }
}

/// 玻璃胶囊按钮（图标 + 文字），按下有缩放反馈
final class GlassButton: UIButton {
    private let glass: GlassView

    init(title: String, icon: String, tone: GlassTone = .regular) {
        self.glass = GlassView(tone: tone, radius: 20)
        super.init(frame: .zero)
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        glass.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setTitle("  " + title, for: .normal)
        setTitleColor(Theme.txt, for: .normal)
        titleLabel?.font = Theme.font(13, .semibold)
        if !icon.isEmpty {
            setImage(UIImage(systemName: icon), for: .normal)
            tintColor = Theme.txt
        }
        addTarget(self, action: #selector(pressIn), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressOut), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func pressIn() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 1.05, y: 1.05)
        }
    }

    @objc private func pressOut() {
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }
}

/// 主行动按钮：品牌渐变填充 + 光晕
final class PrimaryButton: UIButton {
    private let grad = CAGradientLayer()
    private let shine = CAGradientLayer()

    init(title: String, icon: String) {
        super.init(frame: .zero)
        grad.colors = [UIColor(red: 1.0, green: 0.24, blue: 0.40, alpha: 1).cgColor,
                       UIColor(red: 0.87, green: 0.16, blue: 0.52, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0.5)
        grad.endPoint = CGPoint(x: 1, y: 0.5)
        grad.cornerRadius = 26
        grad.cornerCurve = .continuous
        layer.insertSublayer(grad, at: 0)

        shine.colors = [UIColor(white: 1, alpha: 0.30).cgColor,
                        UIColor(white: 1, alpha: 0.0).cgColor]
        shine.startPoint = CGPoint(x: 0.5, y: 0)
        shine.endPoint = CGPoint(x: 0.5, y: 1)
        shine.cornerRadius = 26
        shine.cornerCurve = .continuous
        layer.insertSublayer(shine, at: 1)

        setTitle("  " + title, for: .normal)
        setTitleColor(.white, for: .normal)
        titleLabel?.font = Theme.font(15.5, .bold)
        if !icon.isEmpty {
            setImage(UIImage(systemName: icon), for: .normal)
            tintColor = .white
        }
        Theme.glow(self, color: UIColor(red: 1.0, green: 0.20, blue: 0.45, alpha: 1), radius: 16, opacity: 0.42)
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        addTarget(self, action: #selector(pressIn), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressOut), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grad.frame = bounds
        shine.frame = bounds
        CATransaction.commit()
    }

    @objc private func pressIn() {
        UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        }
    }

    @objc private func pressOut() {
        UIView.animate(withDuration: 0.30, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }
}

/// 圆形玻璃图标按钮
final class GlassIconButton: UIButton {
    private let glass: GlassView

    init(icon: String, size: CGFloat = 36, tone: GlassTone = .regular) {
        self.glass = GlassView(tone: tone, radius: size / 2)
        super.init(frame: .zero)
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        glass.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setImage(UIImage(systemName: icon), for: .normal)
        tintColor = .white
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
        addTarget(self, action: #selector(pressIn), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressOut), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func pressIn() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 1.09, y: 1.09)
        }
    }

    @objc private func pressOut() {
        UIView.animate(withDuration: 0.44, delay: 0, usingSpringWithDamping: 0.52, initialSpringVelocity: 0.7,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }
}
