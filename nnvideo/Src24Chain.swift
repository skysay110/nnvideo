import Foundation

/// 缓存线路的「自己动手」链路（对齐安卓端真实行为）：
/// cache 未命中 → start 分配会话 → 客户端执行委托(result_v2)拿整剧清单
/// → collection_v2 换该集真实 m3u8 → store 回写缓存 → 播放
///
/// 安卓之所以「点一下就开始缓存、之后就能播」，靠的就是这条链，
/// 而不是像旧版那样坐着干等 cache 命中。
final class Src24Chain {
    static let shared = Src24Chain()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    /// 已解析地址（同一集反复切源/回看直接用）
    private var resolved: [String: (url: String, at: Date)] = [:]
    /// 同一集正在解析时，后来的人挂在队列上等结果，别重复跑链路
    private var inflight: [String: [(String?, String?) -> Void]] = [:]
    /// 最近一次拿到的整剧清单，切集时能少跑一趟 result_v2
    private var list: [[String: Any]] = []
    private var listAt = Date()

    // MARK: - 对外

    func playable(token: String, completion: @escaping (String?, String?) -> Void) {
        let done: (String?, String?) -> Void = { link, err in
            DispatchQueue.main.async { completion(link, err) }
        }
        if Thread.isMainThread {
            begin(token: token, done: done)
        } else {
            DispatchQueue.main.async { self.begin(token: token, done: done) }
        }
    }

    private func begin(token: String, done: @escaping (String?, String?) -> Void) {
        if let hit = cached(token) {
            done(hit, nil)
            return
        }
        if inflight[token] != nil {
            inflight[token]?.append(done)
            return
        }
        inflight[token] = [done]
        Src24.shared.loadConfig { ok in
            guard ok, let base = Src24.shared.cfgURL, let key = Src24.shared.apiKey else {
                self.finish(token: token, link: nil, err: "缓存线路配置不可用")
                return
            }
            self.collect(base: base, apiKey: key, token: token,
                         deadline: Date().addingTimeInterval(24)) { link, err in
                self.finish(token: token, link: link, err: err)
            }        }
    }

    private func finish(token: String, link: String?, err: String?) {
        let callbacks = inflight.removeValue(forKey: token) ?? []
        if let link = link { remember(token, link) }
        for cb in callbacks { cb(link, err) }
    }

    func cached(_ token: String) -> String? {
        guard let e = resolved[token], Date().timeIntervalSince(e.at) < 1200 else { return nil }
        return e.url
    }

    private func remember(_ token: String, _ url: String) {
        resolved[token] = (url, Date())
        if resolved.count > 80 { resolved.removeAll() }
    }

    // MARK: - 链路

    private func collect(base: String, apiKey: String, token: String,
                         deadline: Date,
                         done: @escaping (String?, String?) -> Void) {
        Src24.shared.call(base: base, apiKey: apiKey, action: "cache",
                          body: ["episode": token]) { obj in
            if let data = obj?["data"] as? [String: Any],
               API.text(data["status"]) == "hit",
               let res = data["resource"] as? [String: Any] {
                let raw = API.text(res["url"])
                if !raw.isEmpty {
                    let url = self.register(res, fallbackURL: raw)
                    self.probe(url, deadline: deadline) { ok in
                        if ok {
                            self.remember(token, url)
                            Log.write("src24 hit \(token)")
                            done(url, nil)
                        } else {
                            self.start(base: base, apiKey: apiKey, token: token,
                                       deadline: deadline, done: done)
                        }
                    }
                    return
                }
            }
            self.start(base: base, apiKey: apiKey, token: token,
                       deadline: deadline, done: done)
        }
    }

    private func start(base: String, apiKey: String, token: String,
                       deadline: Date, done: @escaping (String?, String?) -> Void) {
        Src24.shared.call(base: base, apiKey: apiKey, action: "start",
                          body: ["episode": token, "reuse_list": true]) { obj in
            guard let data = obj?["data"] as? [String: Any],
                  let req = data["request"] as? [String: Any],
                  let url = req["url"] as? String, !url.isEmpty,
                  let rkey = req["response_key"] as? String,
                  let riv = req["response_iv"] as? String else {
                done(nil, "缓存线路分配失败")
                return
            }
            let sid = API.text(data["session_id"])
            let attempt = API.text(data["attempt"])
            let headers = req["headers"] as? [String: Any] ?? [:]
            let body = req["body"] as? [String: Any] ?? [:]

            // 1) 代跑委托：整剧清单
            self.postJSONForm(url: url, fields: body, headers: headers,
                              key: rkey, iv: riv, deadline: deadline) { plain in
                guard let plain = plain, let obj = Self.json(plain),
                      let result = obj["result"] as? [String: Any],
                      let items = result["vod_collection"] as? [[String: Any]] else {
                    done(nil, "缓存线路清单获取失败")
                    return
                }
                self.list = items
                self.listAt = Date()
                guard let target = Self.pick(items, token: token) else {
                    done(nil, "清单里没有这一集")
                    return
                }
                // 2) collection_v2：这一集的真实地址
                var fields: [String: Any] = [
                    "sig": "", "nc_token": "", "code": "", "phone": "",
                    "collection_id": API.text(target["id"]),
                    "vod_id": API.text(target["vod_id"]),
                    "session_id": "",
                    "vod_token": API.text(target["vod_token"]),
                    "cur_time": API.text(target["cur_time"])
                ]
                if API.text(fields["collection_id"]).isEmpty { fields["collection_id"] = 0 }
                self.postJSONForm(url: "https://u.gslock.com/api/new_video/collection_v2",
                                  fields: fields, headers: headers,
                                  key: rkey, iv: riv, deadline: deadline) { plain in
                    guard let plain = plain, let obj = Self.json(plain),
                          let col = obj["result"] as? [String: Any] else {
                        done(nil, "缓存线路取地址失败")
                        return
                    }
                    let ck = API.text(col["ck"])
                    let ckPlain = Src24Signer.decodeCK(ck)
                    var candidates: [String] = []
                    if let alt = Self.backup(col["m3u8_json"]) { candidates.append(alt) }
                    for raw in [API.text(col["vod_url"]), API.text(col["out_vod_url"])]
                    where !raw.isEmpty {
                        if !ckPlain.isEmpty { candidates.append(raw + "?" + ckPlain) }
                        candidates.append(raw)
                    }
                    // 3) 回写缓存（安卓同样先 store 再播）
                    if !API.text(col["vod_url"]).isEmpty, !ck.isEmpty {
                        Src24.shared.call(base: base, apiKey: apiKey, action: "store", body: [
                            "session_id": sid, "attempt": attempt,
                            "url": API.text(col["vod_url"]), "ck": ck
                        ]) { _ in }
                        Src24.shared.call(base: base, apiKey: apiKey, action: "cache",
                                          body: ["episode": token]) { _ in }
                    }
                    var left = candidates
                    var lastErr = "该集地址都打不开"
                    func next() {
                        guard let c = left.first, Date() < deadline else {
                            done(nil, lastErr)
                            return
                        }
                        left.removeFirst()
                        self.probe(c, deadline: deadline) { ok in
                            if ok {
                                self.remember(token, c)
                                Src24.shared.register(host: URL(string: c)?.host, ua: "Mozi")
                                Log.write("src24 chain ok \(token) host=\(URL(string: c)?.host ?? "-")")
                                done(c, nil)
                            } else {
                                lastErr = "地址不可用(\(URL(string: c)?.host ?? "-"))"
                                next()
                            }
                        }
                    }
                    next()
                }
            }
        }
    }

    // MARK: - 委托请求（base64 + AES-256-CBC）

    private func postJSONForm(url: String, fields: [String: Any], headers: [String: Any],
                              key: String, iv: String, deadline: Date,
                              completion: @escaping (Data?) -> Void) {
        guard let u = URL(string: url), Date() < deadline else {
            completion(nil)
            return
        }
        let form = Self.formEncode(fields)
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        for (k, v) in headers {
            let lk = k.lowercased()
            if lk == "content-length" || lk == "connection" { continue }
            req.setValue(API.text(v), forHTTPHeaderField: k)
        }
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(form.utf8)
        session.dataTask(with: req) { data, _, err in
            guard let data = data, err == nil else {
                Log.write("src24 form fail \(err?.localizedDescription ?? "-")")
                completion(nil)
                return
            }
            // 服务端返回 base64(AES-256-CBC(JSON))
            let b64 = String(data: data, encoding: .utf8) ?? ""
            guard let raw = Self.base64(b64) else {
                completion(nil)
                return
            }
            let plain = Crypto.decryptCBCAny(raw, key: Data(key.utf8), iv: Data(iv.utf8))
            completion(plain)
        }.resume()
    }

    // MARK: - 工具

    static func json(_ d: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func base64(_ s: String) -> Data? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = t.firstIndex(of: "{") { t = String(t[t.startIndex..<i]) }
        guard !t.isEmpty else { return nil }
        t = t.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    static func formEncode(_ fields: [String: Any]) -> String {
        func esc(_ s: String) -> String {
            var out = ""
            for c in s.unicodeScalars {
                if c == " " { out += "+"; continue }
                if (c.value >= 48 && c.value <= 57) || (c.value >= 65 && c.value <= 90)
                    || (c.value >= 97 && c.value <= 122) || c == "-" || c == "_"
                    || c == "." || c == "*" {
                    out.unicodeScalars.append(c)
                } else {
                    out += String(format: "%%%02X", c.value)
                }
            }
            return out
        }
        let order = ["sig", "nc_token", "code", "phone", "vod_id", "session_id",
                     "collection_id", "vod_token", "cur_time"]
        var pairs: [String] = []
        var seen: Set<String> = []
        for k in order where fields[k] != nil {
            pairs.append(esc(k) + "=" + esc(API.text(fields[k])))
            seen.insert(k)
        }
        for (k, v) in fields where !seen.contains(k) {
            pairs.append(esc(k) + "=" + esc(API.text(v)))
        }
        return pairs.joined(separator: "&")
    }

    static func pick(_ items: [[String: Any]], token: String) -> [String: Any]? {
        let idx = Int(token.split(separator: "@").last.map(String.init) ?? "") ?? 1
        for item in items where API.text(item["collection"]) == "\(idx)" { return item }
        let i = idx - 1
        if i >= 0 && i < items.count { return items[i] }
        return items.first
    }

    static func backup(_ json: Any) -> String? {
        var arr: [[String: Any]] = []
        if let s = json as? String, let d = s.data(using: .utf8),
           let a = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] {
            arr = a
        } else if let a = json as? [[String: Any]] {
            arr = a
        }
        for item in arr {
            let u = API.text(item["url"])
            if u.hasPrefix("http") { return u }
        }
        return nil
    }

    /// 把命中资源登记请求头（UA），返回可播放地址
    private func register(_ res: [String: Any], fallbackURL: String) -> String {
        let ua = API.text((res["headers"] as? [String: Any])?["User-Agent"])
        let ck = API.text(res["ck"])
        var url = fallbackURL
        if !ck.isEmpty, !fallbackURL.contains("?") {
            let plain = Src24Signer.decodeCK(ck)
            if plain.hasPrefix("k=") || plain.contains("&Time=") { url = fallbackURL + "?" + plain }
        }
        Src24.shared.register(host: URL(string: url)?.host, ua: ua.isEmpty ? "Mozi" : ua)
        return url
    }

    /// 真能播才算：拉前 64 字节看是不是 #EXTM3U
    private func probe(_ url: String, deadline: Date, completion: @escaping (Bool) -> Void) {
        guard let u = URL(string: url), Date() < deadline else {
            completion(false)
            return
        }
        var req = URLRequest(url: u)
        req.timeoutInterval = 8
        req.setValue("Mozi", forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { data, resp, _ in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let head = data.map { String(data: $0.prefix(64), encoding: .utf8) ?? "" } ?? ""
            let ok = (status == 200 || status == 206) && head.hasPrefix("#EXTM3U")
            if !ok { Log.write("src24 probe \(status) \(u.host ?? "-")") }
            completion(ok)
        }.resume()
    }
}
