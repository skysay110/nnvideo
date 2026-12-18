import UIKit

/// 账号登录：登录成功后 token 会带入全部接口请求
final class LoginViewController: UIViewController {

    private let aurora = AuroraBackground()
    private let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let userField = UITextField()
    private let passField = UITextField()
    private let actionButton = UIButton(type: .system)
    private let tipLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        title = "账号登录"
        build()
        refresh()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    private func build() {
        aurora.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(aurora)

        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let inner = card.contentView

        let titleLabel = UILabel()
        titleLabel.text = "登录后可用账号线路"
        titleLabel.font = Theme.font(20, .bold)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        inner.addSubview(titleLabel)

        style(userField, placeholder: "手机号")
        userField.keyboardType = .phonePad
        style(passField, placeholder: "密码（至少 6 位）")
        passField.isSecureTextEntry = true
        passField.returnKeyType = .go
        passField.delegate = self
        userField.returnKeyType = .next
        userField.delegate = self

        actionButton.setTitle("登录", for: .normal)
        actionButton.titleLabel?.font = Theme.font(17, .semibold)
        actionButton.setTitleColor(.white, for: .normal)
        actionButton.backgroundColor = Theme.accent
        actionButton.layer.cornerRadius = 14
        actionButton.layer.cornerCurve = .continuous
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.addTarget(self, action: #selector(primaryTap), for: .touchUpInside)
        inner.addSubview(actionButton)

        tipLabel.text = ""
        tipLabel.font = Theme.font(13)
        tipLabel.textColor = UIColor(white: 1, alpha: 0.55)
        tipLabel.numberOfLines = 0
        tipLabel.textAlignment = .center
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        inner.addSubview(tipLabel)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),

            titleLabel.topAnchor.constraint(equalTo: inner.topAnchor, constant: 22),
            titleLabel.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: inner.trailingAnchor, constant: -20),

            userField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 18),
            userField.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: 20),
            userField.trailingAnchor.constraint(equalTo: inner.trailingAnchor, constant: -20),
            userField.heightAnchor.constraint(equalToConstant: 46),

            passField.topAnchor.constraint(equalTo: userField.bottomAnchor, constant: 12),
            passField.leadingAnchor.constraint(equalTo: userField.leadingAnchor),
            passField.trailingAnchor.constraint(equalTo: userField.trailingAnchor),
            passField.heightAnchor.constraint(equalToConstant: 46),

            actionButton.topAnchor.constraint(equalTo: passField.bottomAnchor, constant: 20),
            actionButton.leadingAnchor.constraint(equalTo: userField.leadingAnchor),
            actionButton.trailingAnchor.constraint(equalTo: userField.trailingAnchor),
            actionButton.heightAnchor.constraint(equalToConstant: 48),

            tipLabel.topAnchor.constraint(equalTo: actionButton.bottomAnchor, constant: 14),
            tipLabel.leadingAnchor.constraint(equalTo: userField.leadingAnchor),
            tipLabel.trailingAnchor.constraint(equalTo: userField.trailingAnchor),
            tipLabel.bottomAnchor.constraint(equalTo: inner.bottomAnchor, constant: -20)
        ])
    }

    private func style(_ field: UITextField, placeholder: String) {
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.4)]
        )
        field.textColor = .white
        field.font = Theme.font(16)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.backgroundColor = UIColor(white: 1, alpha: 0.08)
        field.layer.cornerRadius = 12
        field.layer.cornerCurve = .continuous
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(field)
    }

    private func refresh() {
        if Session.isLoggedIn {
            actionButton.setTitle("退出登录", for: .normal)
            actionButton.backgroundColor = UIColor(white: 1, alpha: 0.14)
            userField.text = Session.username
            passField.text = ""
            tipLabel.text = "已登录：\(Session.username ?? "-")\n登录状态已随接口请求生效"
        } else {
            actionButton.setTitle("登录", for: .normal)
            actionButton.backgroundColor = Theme.accent
            tipLabel.text = "用牛牛视频的手机号和密码登录，密码会按接口要求加密后再发"
        }
    }

    @objc private func primaryTap() {
        if Session.isLoggedIn {
            Session.clear()
            refresh()
            tipLabel.text = "已退出登录"
            return
        }
        let user = (userField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = passField.text ?? ""
        if user.isEmpty {
            tipLabel.text = "请输入手机号"
            return
        }
        if pass.count < 6 {
            tipLabel.text = "密码至少 6 位"
            return
        }
        view.endEditing(true)
        actionButton.isEnabled = false
        tipLabel.text = "正在登录…"
        Session.login(user: user, pass: pass) { [weak self] ok, msg in
            guard let self = self else { return }
            self.actionButton.isEnabled = true
            if ok {
                self.refresh()
                self.tipLabel.text = "登录成功：\(Session.username ?? user)"
                Log.write("login screen ok")
            } else {
                self.tipLabel.text = msg
            }
        }
    }
}

extension LoginViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === userField {
            passField.becomeFirstResponder()
        } else {
            primaryTap()
        }
        return true
    }
}
