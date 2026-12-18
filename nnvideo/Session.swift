import Foundation

/// 账号会话：登录后保存 token 与用户名，供全部接口带凭据
enum Session {
    private static let kToken = "nn.token"
    private static let kUser = "nn.user"

    static var token: String? {
        get { return UserDefaults.standard.string(forKey: kToken) }
        set {
            if let v = newValue, !v.isEmpty {
                UserDefaults.standard.set(v, forKey: kToken)
            } else {
                UserDefaults.standard.removeObject(forKey: kToken)
            }
        }
    }

    static var username: String? {
        get { return UserDefaults.standard.string(forKey: kUser) }
        set {
            if let v = newValue, !v.isEmpty {
                UserDefaults.standard.set(v, forKey: kUser)
            } else {
                UserDefaults.standard.removeObject(forKey: kUser)
            }
        }
    }

    static var isLoggedIn: Bool { return !(token ?? "").isEmpty }

    static func clear() {
        token = nil
        username = nil
    }

    /// 登录：/login 返回明文 JSON（也可能被 AES 加密），两种都兼容
    static func login(user: String, pass: String, completion: @escaping (Bool, String) -> Void) {
        let path = "/login?username=\(Query.encode(user))&password=\(Query.encode(pass))"
        guard let url = URL(string: Log.apiBase + path) else {
            completion(false, "用户名或密码格式不对")
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("1.7.0", forHTTPHeaderField: "v")
        req.setValue("ios", forHTTPHeaderField: "p")
        req.setValue("com.fei.sdf.hdhsj", forHTTPHeaderField: "pkg")
        req.setValue("prince/1.7.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, _, err in
            func done(_ ok: Bool, _ msg: String) {
                DispatchQueue.main.async { completion(ok, msg) }
            }
            guard let data = data, let text = String(data: data, encoding: .utf8) else {
                done(false, err?.localizedDescription ?? "网络连不上，稍后再试")
                return
            }

            var json: [String: Any]?
            if let d = text.data(using: .utf8),
               let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                json = o
            } else if let plain = Crypto.decrypt(base64: text, path: path),
                      let o = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] {
                json = o
            }
            guard let obj = json else {
                done(false, "登录返回看不懂，换个账号再试")
                return
            }

            let status = API.int(obj["status"])
            let msg = API.text(obj["msg"])

            var token = API.text(obj["token"])
            if token.isEmpty { token = API.text(obj["access_token"]) }
            if token.isEmpty, let d = obj["data"] as? [String: Any] {
                token = API.text(d["token"])
                if token.isEmpty { token = API.text(d["access_token"]) }
            }

            if status == 0 || !token.isEmpty {
                Session.token = token
                Session.username = user
                Log.write("login ok user=\(user) tokenLen=\(token.count)")
                done(true, msg.isEmpty ? "登录成功" : msg)
            } else {
                Log.write("login fail status=\(status) msg=\(msg)")
                done(false, msg.isEmpty ? "用户名或密码错误" : msg)
            }
        }.resume()
    }
}
