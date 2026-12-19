import Foundation
import CryptoKit

/// 缓存线路（src24 / newxc）：AES-GCM 信封 + HMAC 签名，换取真正的 m3u8 地址
/// 协议：POST {url}?action=cache，body {"episode":"<vod_token>"}，返回资源 {url, ck, headers, ...}
final class Src24 {
    static let shared = Src24()

    var cfgURL: String?
    var apiKey: String?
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
    var hostHeaders: [String: [String: String]] = [:]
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
        // 走安卓同款链路：cache → start → 委托 → collection_v2 → store，一趟就把地址拿到
        Src24Chain.shared.playable(token: token) { [weak self] link, err in
            if let link = link {
                done(link, nil)
                return
            }
            guard let self = self else {
                done(nil, err)
                return
            }
            // 链路没成再退回旧行为：轮询缓存（万一服务端已经在生成）
            self.loadConfig { ok in
                guard ok, let base = self.cfgURL, let key = self.apiKey else {
                    done(nil, err ?? "缓存线路配置不可用")
                    return
                }
                self.fetch(base: base, key: key, token: token, attempt: 0, done: done)
            }
        }
    }

    /// 登记某个 host 播放时要带的请求头
    func register(host: String?, ua: String) {
        guard let host = host, !host.isEmpty else { return }
        hostHeaders[host] = ["User-Agent": ua.isEmpty ? "Mozi" : ua, "Accept": "*/*"]
    }

    /// 详情页一打开就把前几集的地址先跑出来（安卓端同样是打开详情就开始准备）
    func prewarm(tokens: [String]) {
        let list = Array(tokens.filter { tokenLike($0) }.prefix(3))
        guard !list.isEmpty else { return }
        Log.write("src24 prewarm \(list.count) 集")
        func step(_ i: Int) {
            guard i < list.count else { return }
            Src24Chain.shared.playable(token: list[i]) { link, _ in
                if link == nil { Log.write("src24 prewarm fail \(list[i])") }
                step(i + 1)
            }
        }
        step(0)
    }

    /// 缓存服务对未命中的集会先建任务（status=assigned 等），这里轮询几次等它 ready
    private func fetch(base: String, key: String, token: String, attempt: Int,
                       done: @escaping (String?, String?) -> Void) {
        call(base: base, apiKey: key, action: "cache", body: ["episode": token]) { [weak self] obj in
            guard let self = self else { return }
            guard let obj = obj else {
                done(nil, self.lastError ?? "缓存线路请求失败")
                return
            }
            let code = API.text(obj["code"]).isEmpty ? "-" : API.text(obj["code"])
            let data = obj["data"] as? [String: Any]
            let status = API.text(data?["status"])
            let res = data?["resource"] as? [String: Any]
            if code != "0" {
                let msg = API.text(obj["message"])
                done(nil, "缓存线路返回\(code)\(msg.isEmpty ? "" : " " + msg)")
                return
            }
            let playURL = res == nil ? "" : API.text(res!["url"])
            guard let res = res, !playURL.isEmpty else {
                // 未命中：先让服务端建缓存任务，再持续轮询（安卓端就是靠这个预热，命中后永久可播）
                if attempt % 6 == 0 {
                    self.call(base: base, apiKey: key, action: "start", body: ["episode": token]) { _ in }
                }
                if attempt < 24 {
                    // 前几轮密一点，命中就立刻能播
                    let gap: Double = attempt < 5 ? 1.0 : 3.0
                    DispatchQueue.main.asyncAfter(deadline: .now() + gap) {
                        self.fetch(base: base, key: key, token: token, attempt: attempt + 1, done: done)
                    }
                } else {
                    done(nil, "该集缓存没命中(\(token))")
                }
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
            Log.write("src24 cache ok status=\(status) host=\(URL(string: playURL)?.host ?? "-")")
            done(playURL, nil)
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

    func loadConfig(_ done: @escaping (Bool) -> Void) {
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

    func call(base: String, apiKey: String, action: String,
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

        func headers(device: String, withToken: Bool) -> [String: String] {
            var h = Session.commonHeaders()
            h["d"] = device
            h["y"] = "1"
            h["packageName"] = "com.sexy.goddess"
            h["version"] = "1.7.0"
            h["deviceCode"] = device
            h["modelName"] = "iPhone"
            if withToken, let t = Session.token { h["t"] = t }
            h["X-Cache-Time"] = "\(ts)"
            h["X-Cache-Nonce"] = nonce
            h["X-Cache-Signature"] = sig
            h["Content-Type"] = "application/json"
            return h
        }

        // 首选用 App 自己的设备号；被拒时退回安卓端同款固定设备号再试一次
        let variants: [(String, Bool)] = [(Session.deviceId, true), ("9774d56d682e549c", false)]
        let payloadData = Data(payload.utf8)

        func attempt(_ index: Int) {
            guard index < variants.count else { done(nil); return }
            let (device, withToken) = variants[index]
            var req = URLRequest(url: full)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            for (k, v) in headers(device: device, withToken: withToken) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            req.httpBody = payloadData
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let data = data,
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let d = Data(base64Encoded: API.text(obj["data"])),
                      let tag = Data(base64Encoded: API.text(obj["tag"])),
                      let rnonce = Data(base64Encoded: API.text(obj["nonce"])) else {
                    let snippet = data.flatMap { String(data: $0.prefix(40), encoding: .utf8) } ?? ""
                    Log.write("src24 http fail status=\(status) err=\(err?.localizedDescription ?? "-")")
                    if status == 0 || status == 403 || status == 401 || status == 500 {
                        attempt(index + 1)
                        return
                    }
                    self.lastError = "缓存线路请求失败(\(status))\(snippet.isEmpty ? "" : " " + snippet)"
                    done(nil)
                    return
                }
                self.decrypt(data: data, obj: obj, d: d, tag: tag, rnonce: rnonce,
                             nonce: nonce, status: status, encKey: encKeyData, done: done)
            }.resume()
        }
        attempt(0)
    }

    private func decrypt(data: Data, obj: [String: Any], d: Data, tag: Data, rnonce: Data,
                         nonce: String, status: Int, encKey: Data,
                         done: @escaping ([String: Any]?) -> Void) {
        // ts 可能是浮点数，必须按整数格式化，否则 AAD 不一致解不开
        let rts = (obj["ts"] as? NSNumber)?.int64Value ?? 0
        let reqNonce = API.text(obj["request_nonce"]).isEmpty ? nonce : API.text(obj["request_nonce"])
        let raad = "play-cache-v1\nresponse\nPOST\n\(reqNonce)\n\(rts)\n\(API.text(obj["nonce"]))\n\(status)"
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: rnonce),
                                            ciphertext: d, tag: tag)
            let pt = try AES.GCM.open(box, using: SymmetricKey(data: encKey),
                                      authenticating: Data(raad.utf8))
            let parsed = (try? JSONSerialization.jsonObject(with: pt)) as? [String: Any]
            done(parsed)
        } catch {
            Log.write("src24 open fail \(error.localizedDescription)")
            self.lastError = "缓存线路解密失败"
            done(nil)
        }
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

