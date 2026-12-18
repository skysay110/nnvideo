# -*- coding: utf-8 -*-
import io
p = "LoginViewController.swift"
s = io.open(p, encoding="utf-8").read()
s = s.replace('style(userField, placeholder: "用户名 / 手机号")', 'style(userField, placeholder: "手机号")')
s = s.replace('style(passField, placeholder: "密码")', 'style(passField, placeholder: "密码（至少 6 位）")')
s = s.replace('userField.autocapitalizationType = .none', 'userField.autocapitalizationType = .none\n        userField.keyboardType = .phonePad')
s = s.replace('tipLabel.text = "用牛牛视频的账号登录，登录后才有账号线路"',
              'tipLabel.text = "用牛牛视频的手机号和密码登录，密码会按接口要求加密后再发"')
s = s.replace('''        if user.isEmpty || pass.isEmpty {
            tipLabel.text = "用户名和密码都要填"
            return
        }''', '''        if user.isEmpty {
            tipLabel.text = "请输入手机号"
            return
        }
        if pass.count < 6 {
            tipLabel.text = "密码至少 6 位"
            return
        }''')
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("ok", len(s))
