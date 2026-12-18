import Foundation
import CryptoKit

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

    /// 设备号：接口要求带一个稳定的设备标识
    static var deviceId: String {
        let key = "nn.device"
        if let v = UserDefaults.standard.string(forKey: key), !v.isEmpty { return v }
        let v = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(v, forKey: key)
        return v
    }

    /// 与安卓版一致的公共请求头（p=android / pkg=真实包名 / d=设备号）
    static func commonHeaders() -> [String: String] {
        return [
            "v": "1.7.0",
            "p": "android",
            "pkg": "com.sexy.goddess",
            "User-Agent": "prince/1.7.0",
            "d": deviceId,
            "product": "android",
            "os": "android"
        ]
    }

    static func clear() {
        token = nil
        username = nil
    }

    /// 接口要求的密码形式：MD5 大写十六进制
    static func md5(_ text: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    /// 登录：账号是手机号，密码要 MD5 后再发。
    /// 接口实际参数名是 u / p（从安卓版 Retrofit 注解解出：GET login?u=&p=）
    static func login(user: String, pass: String, completion: @escaping (Bool, String) -> Void) {
        let phone = Query.encode(user.trimmingCharacters(in: .whitespacesAndNewlines))
        let pwd = Query.encode(md5(pass))
        attempt(pairs: [("u", phone), ("p", pwd)], user: user, completion: { ok, msg in
            if ok {
                completion(true, msg)
                return
            }
            Session.attempt(pairs: [("phone", phone), ("pwd", pwd)], user: user) { ok2, msg2 in
                completion(ok2, ok2 ? msg2 : (msg.isEmpty ? msg2 : msg))
            }
        })
    }

    private static func attempt(pairs: [(String, String)], user: String,
                                completion: @escaping (Bool, String) -> Void) {
        let query = pairs.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        let path = "/login?" + query
        guard let url = URL(string: Log.apiBase + path) else {
            completion(false, "账号格式不对")
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        for (k, v) in Session.commonHeaders() {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let token = Session.token { req.setValue(token, forHTTPHeaderField: "t") }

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
                done(false, "登录返回看不懂，稍后再试")
                return
            }

            let status = API.int(obj["status"])
            let msg = API.text(obj["msg"])

            var token = API.text(obj["token"])
            var nick = ""
            if token.isEmpty { token = API.text(obj["access_token"]) }
            if let d = obj["data"] as? [String: Any] {
                if token.isEmpty { token = API.text(d["token"]) }
                if token.isEmpty { token = API.text(d["access_token"]) }
                if let u = d["user"] as? [String: Any] {
                    nick = API.text(u["user_nick_name"])
                    if nick.isEmpty { nick = API.text(u["user_phone"]) }
                }
            }

            if status == 0 || !token.isEmpty {
                Session.token = token
                Session.username = nick.isEmpty ? user : nick
                Log.write("login ok user=\(user) tokenLen=\(token.count)")
                done(true, msg.isEmpty ? "登录成功" : msg)
            } else {
                Log.write("login fail status=\(status) msg=\(msg)")
                done(false, msg.isEmpty ? "用户名或密码错误" : msg)
            }
        }.resume()
    }
}
