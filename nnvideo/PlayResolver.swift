import Foundation

/// 播放地址解析：吃瓜线路 → 该源自己的解析接口 → 备用（牛牛资源）
final class PlayResolver {
    static let shared = PlayResolver()

    private var config: [String: Any]?
    private var loadingConfig = false
    private var waiting: [([String: Any]?) -> Void] = []

    func resolve(playerId: String, epUrl: String, completion: @escaping (URL?, String) -> Void) {
        let raw = epUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if PlayResolver.isDirect(raw), let u = URL(string: raw) {
            completion(u, "直接地址")
            return
        }

        // 缓存线路（newxc 等）：标识形如 178389@1，走 src24 换真实地址
        if Src24.shared.tokenLike(raw) {
            Src24.shared.resolve(token: raw) { [weak self] link, err in
                if let link = link, let u = URL(string: link) {
                    completion(u, "缓存线路")
                    return
                }
                guard let self = self else {
                    completion(nil, err ?? "缓存线路不可用")
                    return
                }
                // 缓存没命中时再走一遍普通解析线路，别直接判死
                self.resolveByTemplate(playerId: playerId, raw: raw,
                                       prefix: err ?? "缓存线路不可用",
                                       completion: completion)
            }
            return
        }

        resolveByTemplate(playerId: playerId, raw: raw, prefix: "", completion: completion)
    }

    /// 走 /config 里的 parser 模板（普通线路 / 缓存线路的兜底）
    private func resolveByTemplate(playerId: String, raw: String, prefix: String,
                                   completion: @escaping (URL?, String) -> Void) {
        loadConfig { [weak self] cfg in
            guard let self = self else { return }
            var plan: [(String, String, String)] = []   // 名称 / 地址 / UA

            if raw.hasSuffix("_51cg") {
                let base = ((cfg?["src4"] as? [String: Any])?["yUrl"] as? String) ?? "http://116.211.150.40:5231/cg/jx.php?id="
                plan.append(("吃瓜线路", base + raw, ""))
            }

            if let p = self.parser(cfg, playerId), let tpl = p["url"] as? String, !tpl.isEmpty {
                if API.text(p["enable"]) != "0" {
                    let target = tpl.contains("%s") ? tpl.replacingOccurrences(of: "%s", with: raw) : tpl + raw
                    let name = API.text(p["player_name"])
                    plan.append((name.isEmpty ? playerId : name, target, PlayResolver.userAgent(of: p)))
                }
            }


            if plan.isEmpty {
                completion(nil, prefix.isEmpty ? "无可用线路" : prefix + "；无可用线路")
                return
            }
            self.attempt(plan: plan, index: 0, errors: prefix.isEmpty ? [] : [prefix], completion: completion)
        }
    }

    // MARK: - 依次尝试

    private func attempt(plan: [(String, String, String)],
                         index: Int,
                         errors: [String],
                         completion: @escaping (URL?, String) -> Void) {
        if index >= plan.count {
            completion(nil, errors.joined(separator: "；"))
            return
        }
        let item = plan[index]
        API.shared.getText(item.1, userAgent: item.2, timeout: 8) { [weak self] text in
            guard let self = self else { return }
            if let text = text, let found = PlayResolver.extractURL(text), let u = URL(string: found) {
                completion(u, item.0)
                return
            }
            // 解析接口有的会返回 base64+AES-128-ECB 密文（key 取请求 path+query 前 16 位）
            if let text = text,
               let plain = Crypto.decrypt(base64: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                          path: PlayResolver.requestPath(item.1)),
               let str = String(data: plain, encoding: .utf8),
               let found = PlayResolver.extractURL(str) ?? PlayResolver.looseURL(str),
               let u = URL(string: found) {
                completion(u, item.0)
                return
            }
            var errs = errors
            errs.append(item.0 + " 无响应")
            self.attempt(plan: plan, index: index + 1, errors: errs, completion: completion)
        }
    }

    /// 请求地址去掉 scheme/host 后的 path+query（解析接口的 AES key 用它推）
    static func requestPath(_ s: String) -> String {
        guard let u = URL(string: s) else { return s }
        var p = u.path
        if let q = u.query, !q.isEmpty { p += "?" + q }
        return p
    }

    // MARK: - 配置

    private func loadConfig(_ done: @escaping ([String: Any]?) -> Void) {
        if let c = config {
            done(c)
            return
        }
        waiting.append(done)
        if loadingConfig { return }
        loadingConfig = true
        API.shared.get("/config") { [weak self] obj in
            guard let self = self else { return }
            self.loadingConfig = false
            self.config = obj?["data"] as? [String: Any] ?? [:]
            let callbacks = self.waiting
            self.waiting.removeAll()
            for cb in callbacks { cb(self.config) }
        }
    }

    private func parser(_ cfg: [String: Any]?, _ playerId: String) -> [String: Any]? {
        let list = cfg?["parser"] as? [[String: Any]] ?? []
        return list.first { API.text($0["player_id"]) == playerId }
    }

    private static func userAgent(of p: [String: Any]) -> String {
        let headers = p["headers"] as? [[String: Any]] ?? []
        for h in headers where API.text(h["key"]).lowercased() == "user-agent" {
            return API.text(h["value"])
        }
        return ""
    }

    // MARK: - 工具

    static func isDirect(_ s: String) -> Bool {
        let lower = s.lowercased()
        // 本地缓存的文件直接播
        if lower.hasPrefix("file://") { return true }
        guard lower.hasPrefix("http") else { return false }
        return lower.contains(".m3u8") || lower.contains(".mp4")
    }

    static func leadingDigits(_ s: String) -> String? {
        var out = ""
        for ch in s {
            if ch.isNumber { out.append(ch) } else { break }
        }
        return out.isEmpty ? nil : out
    }

    static func extractURL(_ text: String) -> String? {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            if let u = deepFind(obj, depth: 0) { return u }
        }
        // 只认真正的视频地址，避免把跳转页/广告页当成播放地址（会播成别的片子）
        if let u = firstMatch("https?://[^\\s\"'<>\\\\]+\\.(m3u8|mp4)[^\\s\"'<>\\\\]*", text) { return u }
        return nil
    }

    /// 宽松取址：解析接口给的 mp4 直链常常没有 .mp4 后缀，只要求是 http 地址
    static func looseURL(_ text: String) -> String? {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["url", "play_url", "m3u8", "video"] {
                if let s = obj[key] as? String, s.lowercased().hasPrefix("http") { return s }
            }
            for (_, v) in obj {
                if let s = v as? String, s.lowercased().hasPrefix("http"),
                   s.count > 24, !s.lowercased().contains(".html") { return s }
            }
        }
        return firstMatch("https?://[^\\s\"'<>\\\\]+", text)
    }

    private static func deepFind(_ any: Any, depth: Int) -> String? {
        if depth > 6 { return nil }
        if let s = any as? String {
            let lower = s.lowercased()
            if (lower.hasPrefix("http://") || lower.hasPrefix("https://")),
               lower.contains(".m3u8") || lower.contains(".mp4") {
                return s
            }
            return nil
        }
        if let dict = any as? [String: Any] {
            for key in ["url", "m3u8", "play_url", "src", "data", "result", "video"] {
                if let v = dict[key], let f = deepFind(v, depth: depth + 1) { return f }
            }
            for (_, v) in dict {
                if let f = deepFind(v, depth: depth + 1) { return f }
            }
        }
        if let arr = any as? [Any] {
            for v in arr {
                if let f = deepFind(v, depth: depth + 1) { return f }
            }
        }
        return nil
    }

    private static func firstMatch(_ pattern: String, _ text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let m = re.firstMatch(in: text, options: [], range: range) else { return nil }
        return ns.substring(with: m.range)
    }

    // MARK: - 可用性

    /// 这条线路我们能不能解析（有解析模板，或地址本身就是视频）
    func usable(playerId: String, epUrl: String, completion: @escaping (Bool) -> Void) {
        let raw = epUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if PlayResolver.isDirect(raw) { completion(true); return }
        if Src24.shared.tokenLike(raw) { completion(true); return }
        if raw.hasSuffix("_51cg") { completion(true); return }
        loadConfig { [weak self] cfg in
            guard let self = self else { completion(false); return }
            if let p = self.parser(cfg, playerId),
               let tpl = p["url"] as? String, !tpl.isEmpty,
               API.text(p["enable"]) != "0" {
                completion(true)
                return
            }
            completion(false)
        }
    }

    /// 探测 m3u8 是否真的能拿到（mp4 无法轻量判断，直接放行）
    func probe(url: URL, completion: @escaping (Bool) -> Void) {
        let s = url.absoluteString.lowercased()
        guard s.contains(".m3u8") else { completion(true); return }
        let extra = Src24.shared.headers(for: url)
        if let signer = Src24.shared.signer(for: url), let signed = signer.signed(url) {
            var req = URLRequest(url: signed, timeoutInterval: 8)
            req.setValue(signer.userAgent, forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(text.contains("#EXTM3U"))
            }.resume()
            return
        }
        if !extra.isEmpty {
            var req = URLRequest(url: url, timeoutInterval: 6)
            for (k, v) in extra { req.setValue(v, forHTTPHeaderField: k) }
            URLSession.shared.dataTask(with: req) { data, _, _ in
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(text.contains("#EXTM3U"))
            }.resume()
            return
        }
        API.shared.getText(s, userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)",
                           timeout: 6) { text in
            completion((text ?? "").contains("#EXTM3U"))
        }
    }
}