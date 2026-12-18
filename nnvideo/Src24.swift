import Foundation
import CryptoKit

/// 缓存线路（src24 / newxc）：AES-GCM 信封 + HMAC 签名，换取真正的 m3u8 地址
/// 协议：POST {url}?action=cache，body {"episode":"<vod_token>"}，返回资源 {url, ck, headers, ...}
final class Src24 {
    static let shared = Src24()

    private var cfgURL: String?
    private var apiKey: String?
    private var lastError: String?
    private var ready = false
    private var isLoading = false
    private var waiting: [(Bool) -> Void] = []

    /// 播放地址是否属于缓存线路的标识形态（如 "178389@1"）
    func tokenLike(_ s: String) -> Bool {
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        return Int(parts[0]) != nil && Int(parts[1]) != nil
    }

    /// host → 播放所需请求头（UA / Cookie）
    private var hostHeaders: [String: [String: String]] = [:]
    /// host → CDN 签名上下文
    private var hostSigners: [String: Src24Signer] = [:]

    func headers(for url: URL) -> [String: String] {
        guard let host = url.host else { return [:] }
        return hostHeaders[host] ?? [:]
    }

    func signer(for url: URL) -> Src24Signer? {
        guard let host = url.host else { return nil }
        return hostSigners[host]
    }

    // MARK: - 解析

    func resolve(token: String, completion: @escaping (String?, String?) -> Void) {
        // 回调统一回主线程，调用方会直接改 UI
        let done: (String?, String?) -> Void = { link, err in
            DispatchQueue.main.async { completion(link, err) }
        }
        loadConfig { [weak self] ok in
            guard let self = self, ok, let base = self.cfgURL, let key = self.apiKey else {
                done(nil, "缓存线路配置不可用")
                return
            }
            self.call(base: base, apiKey: key, action: "cache",
                      body: ["episode": token]) { obj in
                guard let obj = obj else {
                    done(nil, self.lastError ?? "缓存线路请求失败")
                    return
                }
                guard API.text(obj["code"]) == "0",
                      let data = obj["data"] as? [String: Any],
                      let res = data["resource"] as? [String: Any] else {
                    done(nil, API.text(obj["message"]).isEmpty ? "缓存线路无响应" : API.text(obj["message"]))
                    return
                }
                let playURL = API.text(res["url"])
                guard !playURL.isEmpty else {
                    done(nil, "缓存线路未返回地址")
                    return
                }
                var h: [String: String] = [:]
                if let ua = (res["headers"] as? [String: Any]), let v = ua["User-Agent"] as? String, !v.isEmpty {
                    h["User-Agent"] = v
                }
                if let ck = res["ck"] as? String, !ck.isEmpty {
                    h["Cookie"] = Src24.decodeCookie(ck)
                }
                if let host = URL(string: playURL)?.host {
                    self.hostHeaders[host] = h
                    // CDN 防盗链签名上下文（ck 明文 + 替换域名 + 加密串）
                    let rd = API.text(res["replace_domain"])
                    let red = API.text(res["replace_encrypt_domain"])
                    let domain = rd.isEmpty ? "\(URL(string: playURL)?.scheme ?? "http")://\(host)" : rd
                    if let signer = Src24Signer(ckRaw: API.text(res["ck"]), domain: domain,
                                                encrypt: red, userAgent: h["User-Agent"] ?? "Mozi") {
                        self.hostSigners[host] = signer
                        self.hostSigners[URL(string: domain)?.host ?? ""] = signer
                    }
                }
                Log.write("src24 cache ok host=\(URL(string: playURL)?.host ?? "-")")
                done(playURL, nil)
            }
        }
    }

    /// ck 常见是 base64("s=..&Time=..&uid=..")，解不开就原样当 Cookie
    private static func decodeCookie(_ ck: String) -> String {
        if ck.contains("=") && ck.contains("&") { return ck }
        var s = ck.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        if let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8),
           t.contains("=") || t.contains("&") {
            return t
        }
        return ck
    }

    // MARK: - 配置

    private func loadConfig(_ done: @escaping (Bool) -> Void) {
        if ready {
            done(!(cfgURL ?? "").isEmpty && !(apiKey ?? "").isEmpty)
            return
        }
        waiting.append(done)
        if isLoading { return }
        isLoading = true
        API.shared.get("/config") { [weak self] obj in
            guard let self = self else { return }
            self.isLoading = false
            let data = obj?["data"] as? [String: Any]
            let s = data?["src24"] as? [String: Any]
            self.cfgURL = API.text(s?["url"])
            self.apiKey = API.text(s?["apiKey"])
            self.ready = true
            let cbs = self.waiting
            self.waiting.removeAll()
            let ok = !(self.cfgURL ?? "").isEmpty && !(self.apiKey ?? "").isEmpty
            for cb in cbs { cb(ok) }
        }
    }

    // MARK: - 请求

    private func call(base: String, apiKey: String, action: String,
                      body: [String: Any], done: @escaping ([String: Any]?) -> Void) {
        let scope = "src24"
        let plain = Src24.jsonString(body)
        let encKeyData = Src24.sha256("play-cache-v1:enc:" + apiKey)
        let macKeyData = Src24.sha256("play-cache-v1:mac:" + apiKey)

        var nonceBytes = [UInt8](repeating: 0, count: 12)
        _ = SecRandomCopyBytes(kSecRandomDefault, nonceBytes.count, &nonceBytes)
        let nonce = Data(nonceBytes).base64EncodedString()
        let ts = Int(Date().timeIntervalSince1970)

        let aad = "play-cache-v1\nrequest\nPOST\n\(ts)\n\(nonce)"
        let box: AES.GCM.SealedBox
        do {
            let key = SymmetricKey(data: encKeyData)
            box = try AES.GCM.seal(Data(plain.utf8), using: key,
                                   nonce: try AES.GCM.Nonce(data: Data(nonceBytes)),
                                   authenticating: Data(aad.utf8))
        } catch {
            Log.write("src24 seal fail \(error.localizedDescription)")
            done(nil)
            return
        }
        let payload = "{\"v\":1,\"ts\":\(ts),\"nonce\":\"\(nonce)\","
            + "\"data\":\"\(box.ciphertext.base64EncodedString())\","
            + "\"tag\":\"\(box.tag.base64EncodedString())\"}"

        let msg = ["play-cache-v1", "POST", "\(ts)", nonce,
                   Data(scope.utf8).base64EncodedString(),
                   Data(action.utf8).base64EncodedString(),
                   Src24.hex(Src24.sha256(payload))].joined(separator: "\n")
        let mac = HMAC<SHA256>.authenticationCode(for: Data(msg.utf8), using: SymmetricKey(data: macKeyData))
        let sig = Src24.hex(Data(mac))

        guard let full = URL(string: base + (base.contains("?") ? "&" : "?") + "action=" + action) else {
            done(nil)
            return
        }
        var req = URLRequest(url: full)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        for (k, v) in Session.commonHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        // 缓存服务除公共头外还校验这几项（与安卓端一致）
        req.setValue("1", forHTTPHeaderField: "y")
        req.setValue("com.sexy.goddess", forHTTPHeaderField: "packageName")
        req.setValue("1.7.0", forHTTPHeaderField: "version")
        req.setValue(Session.deviceId, forHTTPHeaderField: "deviceCode")
        req.setValue("iPhone", forHTTPHeaderField: "modelName")
        if let t = Session.token {
            req.setValue(t, forHTTPHeaderField: "t")
            req.setValue(t, forHTTPHeaderField: "token")
        }
        req.setValue("\(ts)", forHTTPHeaderField: "X-Cache-Time")
        req.setValue(nonce, forHTTPHeaderField: "X-Cache-Nonce")
        req.setValue(sig, forHTTPHeaderField: "X-Cache-Signature")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(payload.utf8)

        URLSession.shared.dataTask(with: req) { data, resp, err in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data, status == 200,
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let d = Data(base64Encoded: API.text(obj["data"])),
                  let tag = Data(base64Encoded: API.text(obj["tag"])),
                  let rnonce = Data(base64Encoded: API.text(obj["nonce"])) else {
                Log.write("src24 http fail status=\(status) err=\(err?.localizedDescription ?? "-")")
                self.lastError = status > 0 ? "缓存线路请求失败(\(status))" : "缓存线路网络错误"
                done(nil)
                return
            }
            // ts 可能是浮点数，必须按整数格式化，否则 AAD 不一致解不开
            let rts = (obj["ts"] as? NSNumber)?.int64Value ?? 0
            let reqNonce = API.text(obj["request_nonce"]).isEmpty ? nonce : API.text(obj["request_nonce"])
            let raad = "play-cache-v1\nresponse\nPOST\n\(reqNonce)\n\(rts)\n\(API.text(obj["nonce"]))\n\(status)"
            do {
                let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: rnonce),
                                                ciphertext: d, tag: tag)
                let pt = try AES.GCM.open(box, using: SymmetricKey(data: encKeyData),
                                          authenticating: Data(raad.utf8))
                let parsed = (try? JSONSerialization.jsonObject(with: pt)) as? [String: Any]
                done(parsed)
            } catch {
                Log.write("src24 open fail \(error.localizedDescription)")
                self.lastError = "缓存线路解密失败"
                done(nil)
            }
        }.resume()
    }

    // MARK: - 工具

    static func sha256(_ s: String) -> Data {
        Data(SHA256.hash(data: Data(s.utf8)))
    }

    static func hex(_ d: Data) -> String {
        d.map { String(format: "%02x", $0) }.joined()
    }

    static func jsonString(_ obj: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}
