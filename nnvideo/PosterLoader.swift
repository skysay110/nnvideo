import Foundation
import CommonCrypto

/// 封面图加载：对齐安卓端「海报图片规则」机制
/// 1. 请求 /images/poster-rules 拿到规则（每个封面域名对应 origin / 加密方式 / key / iv / UA）
/// 2. 把封面地址的域名替换成规则里的 origin，按规则带 UA 下载
/// 3. 下载到的内容按 mode 解密（aes_raw / xor_100 / rewrite_only ...）得到真正的图片
final class PosterLoader {
    static let shared = PosterLoader()

    struct Rule {
        let marker: String
        let origin: String
        let mode: String
        let key: String
        let iv: String
        let userAgent: String
    }

    private var rules: [String: Rule] = [:]
    private var rulesLoaded = false
    private var diag: [String: String] = [:]
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "nn.poster", qos: .userInitiated, attributes: .concurrent)
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    // MARK: - 对外入口（任意线程调用，完成后在主线程回调）

    func load(urlString: String, completion: @escaping (Data?) -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.ensureRules()
            let data = self.fetchSync(urlString)
            DispatchQueue.main.async { completion(data) }
        }
    }

    /// 诊断信息：封面为什么没出来（域名 + 原因），失败时画在格子上
    func diagnosis(for urlString: String) -> String? {
        lock.lock()
        let v = diag[urlString]
        lock.unlock()
        return v
    }

    private func record(_ urlString: String, _ reason: String) {
        lock.lock()
        diag[urlString] = reason
        if diag.count > 400 { diag.removeAll() }
        lock.unlock()
    }

    // MARK: - 规则

    private func ensureRules() {
        lock.lock()
        let loaded = rulesLoaded
        lock.unlock()
        if loaded { return }

        let urlStr = Log.apiBase + "/images/poster-rules"
        guard let u = URL(string: urlStr) else { return }
        var req = URLRequest(url: u)
        req.timeoutInterval = 10
        // 必须用安卓那套头：p=ios + com.fei.sdf.hdhsj 会被服务端直接 500
        for (k, v) in Session.commonHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        if let t = Session.token { req.setValue(t, forHTTPHeaderField: "t") }
        let (ruleBody, ruleStatus) = sendSync(req, wait: 12)
        guard let body = ruleBody, !body.isEmpty else {
            Log.write("poster rules: network fail \(ruleStatus)")
            return
        }
        guard let text = String(data: body, encoding: .utf8),
              let plain = Crypto.decrypt(base64: text, path: "/images/poster-rules"),
              let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let data = obj["data"] as? [String: Any],
              let arr = data["rules"] as? [[String: Any]] else {
            Log.write("poster rules: decrypt/parse fail")
            return
        }
        var map: [String: Rule] = [:]
        for r in arr {
            let marker = (r["marker"] as? String ?? "").lowercased()
            if marker.isEmpty { continue }
            map[marker] = Rule(marker: marker,
                               origin: r["origin"] as? String ?? "",
                               mode: r["mode"] as? String ?? "",
                               key: r["key"] as? String ?? "",
                               iv: r["iv"] as? String ?? "",
                               userAgent: r["user_agent"] as? String ?? "")
        }
        lock.lock()
        rules = map
        rulesLoaded = true
        lock.unlock()
        Log.write("poster rules loaded: \(map.count)")
    }

    // MARK: - 下载 + 解密

    private func fetchSync(_ urlString: String) -> Data? {
        guard let orig = URL(string: urlString), let host = orig.host?.lowercased() else {
            record(urlString, "URL无效")
            return nil
        }

        lock.lock()
        let rule = rules[host]
        lock.unlock()

        // 候选地址：换域名（保留路径）、换域名（只拼文件名）、原地址
        // 实测 origin 上的真实对象名会多一个 ".js" 后缀（xxx.jpg → xxx.jpg.js），两种都试
        var candidates: [URL] = []
        var ua = ""
        if let r = rule, !r.origin.isEmpty {
            var origin = r.origin
            while origin.hasSuffix("/") { origin.removeLast() }
            ua = r.userAgent
            var paths: [String] = []
            if let schemeRange = urlString.range(of: "://"),
               let slash = urlString[schemeRange.upperBound...].firstIndex(of: "/") {
                let suffix = String(urlString[slash...])
                paths.append(suffix)
                paths.append(suffix + ".js")
            }
            let name = orig.lastPathComponent
            if !name.isEmpty {
                paths.append("/" + name)
                paths.append("/" + name + ".js")
            }
            var seen = Set<String>()
            for p in paths {
                if seen.contains(p) { continue }
                seen.insert(p)
                if let u = URL(string: origin + p) { candidates.append(u) }
            }
        }
        candidates.append(orig)

        var lastStatus = 0
        var lastRaw: Data?
        for cand in candidates {
            var req = URLRequest(url: cand)
            req.timeoutInterval = 15
            if !ua.isEmpty { req.setValue(ua, forHTTPHeaderField: "User-Agent") }
            let (body, status) = sendSync(req, wait: 18)
            guard let raw = body, !raw.isEmpty else {
                lastStatus = status
                continue
            }
            lastStatus = status
            lastRaw = raw

            if let r = rule {
                if let decoded = decode(raw, rule: r, filename: cand.lastPathComponent) { return decoded }
                if let decoded = decodeAny(raw, rule: r) { return decoded }
                continue
            }
            if PosterLoader.isImage(raw) { return raw }
        }

        if let r = rule {
            Log.write("img decode fail mode=\(r.mode) host=\(host) st=\(lastStatus) len=\(lastRaw?.count ?? 0)")
            record(urlString, "\(host) \(r.mode)\nst=\(lastStatus) len=\(lastRaw?.count ?? 0)\n\(lastRaw.map { PosterLoader.hexHead($0, 3) } ?? "-")")
        } else {
            record(urlString, "\(host) 无规则\nst=\(lastStatus) len=\(lastRaw?.count ?? 0)\n\(lastRaw.map { PosterLoader.hexHead($0, 3) } ?? "-")")
        }
        return nil
    }

    /// 兜底：穷举常见还原方式
    private func decodeAny(_ data: Data, rule: Rule) -> Data? {
        let key = Array(rule.key.utf8)
        let iv = Array(rule.iv.utf8)
        let iv0 = [UInt8](repeating: 0, count: 16)

        // 1) 明文 CBC（明文可能是 base64 文本）
        if let o = Crypto.decryptCBC(data, key: key, iv: iv.isEmpty ? iv0 : iv) {
            if PosterLoader.isImage(o) { return o }
            if let img = PosterLoader.imageFromBase64(o) { return img }
        }
        // 2) 明文 ECB
        if let o = Crypto.decryptECB(data, key: key) {
            if PosterLoader.isImage(o) { return o }
            if let img = PosterLoader.imageFromBase64(o) { return img }
        }
        // 3) base64 → CBC / ECB
        if let b = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
            if let o = Crypto.decryptCBC(b, key: key, iv: iv.isEmpty ? iv0 : iv) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
            if let o = Crypto.decryptECB(b, key: key) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
            // key 不是 16 位时用 md5 派生的 16 位
            let k2 = PosterLoader.md5Key(rule.key)
            if let o = Crypto.decryptCBC(b, key: k2, iv: iv.isEmpty ? iv0 : iv) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
        }
        // 4) md5 摘要拆成 key + iv
        let hex = PosterLoader.md5Hex(rule.key)
        let kA = Array(hex.prefix(16).utf8)
        let ivA = Array(hex.suffix(16).utf8)
        if let o = Crypto.decryptCBC(data, key: kA, iv: ivA), PosterLoader.isImage(o) { return o }
        // 5) 整文件异或
        if !key.isEmpty {
            var bytes = [UInt8](data)
            for i in 0..<bytes.count { bytes[i] ^= key[i % key.count] }
            let o = Data(bytes)
            if PosterLoader.isImage(o) { return o }
        }
        return nil
    }

    /// 对齐安卓 n4/e 的处理：先看是不是已经是图片；不是再按 mode 还原
    private func decode(_ data: Data, rule: Rule, filename: String) -> Data? {
        if PosterLoader.isImage(data) { return data }
        switch rule.mode {
        case "rewrite_only":
            return data
        case "xor_100":
            var bytes = [UInt8](data)
            let k = Array(rule.key.utf8)
            guard !k.isEmpty else { return data }
            let n = min(bytes.count, 100)
            if n > 0 {
                for i in 0..<n { bytes[i] ^= k[i % k.count] }
            }
            let out = Data(bytes)
            return PosterLoader.isImage(out) ? out : nil
        case "aes_raw":
            let key = Array(rule.key.utf8)
            let iv = Array(rule.iv.utf8)
            if let out = Crypto.decryptCBC(data, key: key, iv: iv), PosterLoader.isImage(out) { return out }
            return nil
        case "aes_base64":
            let key = Array(rule.key.utf8)
            let iv = Array(rule.iv.utf8)
            let k2 = key.count == 16 ? key : PosterLoader.md5Key(rule.key)
            // 实测顺序：密文 --AES-CBC--> base64 文本 --base64--> JPEG
            if let mid = Crypto.decryptCBC(data, key: k2, iv: iv) {
                if PosterLoader.isImage(mid) { return mid }
                if let img = PosterLoader.imageFromBase64(mid) { return img }
            }
            if let mid = Crypto.decryptECB(data, key: k2) {
                if PosterLoader.isImage(mid) { return mid }
                if let img = PosterLoader.imageFromBase64(mid) { return img }
            }
            // 兜底：body 本身是 base64
            if let raw = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
                if let out = Crypto.decryptCBC(raw, key: k2, iv: iv) {
                    if PosterLoader.isImage(out) { return out }
                    if let img = PosterLoader.imageFromBase64(out) { return img }
                }
            }
            return nil
        case "aes_filename_md5":
            // key 为空：用文件名 md5 派生 16 字节密钥，IV 全 0
            let base = (filename as NSString).deletingPathExtension
            for seed in [base, filename] {
                let k = PosterLoader.md5Key(seed)
                let kRaw = PosterLoader.md5Raw(seed)
                if let o = Crypto.decryptCBC(data, key: k, iv: [UInt8](repeating: 0, count: 16)), PosterLoader.isImage(o) { return o }
                if let o = Crypto.decryptECB(data, key: k), PosterLoader.isImage(o) { return o }
                if let o = Crypto.decryptCBC(data, key: kRaw, iv: [UInt8](repeating: 0, count: 16)), PosterLoader.isImage(o) { return o }
                if let o = Crypto.decryptECB(data, key: kRaw), PosterLoader.isImage(o) { return o }
                if let b = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
                    if let o = Crypto.decryptCBC(b, key: k, iv: [UInt8](repeating: 0, count: 16)), PosterLoader.isImage(o) { return o }
                    if let o = Crypto.decryptECB(b, key: k), PosterLoader.isImage(o) { return o }
                    if let o = Crypto.decryptCBC(b, key: kRaw, iv: [UInt8](repeating: 0, count: 16)), PosterLoader.isImage(o) { return o }
                    if let o = Crypto.decryptECB(b, key: kRaw), PosterLoader.isImage(o) { return o }
                }
            }
            return nil
        case "aes_ecb_base64":
            if let raw = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
                let key = Array(rule.key.utf8)
                if key.count == 16, let out = Crypto.decryptECB(raw, key: key), PosterLoader.isImage(out) { return out }
            }
            return nil
        default:
            return nil
        }
    }

    static func md5Key(_ s: String) -> [UInt8] {
        let bytes = Array(s.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        CC_MD5(bytes, CC_LONG(bytes.count), &digest)
        // 转成 32 位 hex 字符串的前 16 个字符
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return Array(hex.prefix(16).utf8)
    }

    /// md5 原始 16 字节（部分服务端直接拿摘要当 key）
    static func md5Raw(_ s: String) -> [UInt8] {
        let bytes = Array(s.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        CC_MD5(bytes, CC_LONG(bytes.count), &digest)
        return digest
    }

    /// md5 的 32 位十六进制字符串
    static func md5Hex(_ s: String) -> String {
        return md5Raw(s).map { String(format: "%02x", $0) }.joined()
    }

    /// 明文里装的可能是 base64 图片文本：再 base64 解一次
    static func imageFromBase64(_ data: Data) -> Data? {
        let text = String(decoding: data, as: UTF8.self)
        guard let img = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]) else { return nil }
        return isImage(img) ? img : nil
    }

    static func isImage(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(12))
        if b.count >= 2 && b[0] == 0xFF && b[1] == 0xD8 { return true }              // JPEG
        if b.count >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return true } // PNG
        if b.count >= 6 && (String(bytes: b[0..<6], encoding: .ascii) ?? "").hasPrefix("GIF8") { return true }
        if b.count >= 2 && b[0] == 0x42 && b[1] == 0x4D { return true }              // BMP
        if b.count >= 4 && String(bytes: b[0..<4], encoding: .ascii) == "RIFF" { return true }
        if b.count >= 2 && b[0] == 0xFF && (b[1] == 0xD8 || b[1] == 0xE0) { return true }
        return false
    }

    func mime(of data: Data) -> String {
        let b = [UInt8](data.prefix(4))
        if b.count >= 1 && b[0] == 0xFF { return "image/jpeg" }
        if b.count >= 4 && b[0] == 0x89 && b[1] == 0x50 { return "image/png" }
        if b.count >= 3 && b[0] == 0x47 && b[1] == 0x49 { return "image/gif" }
        if b.count >= 4 && b[0] == 0x52 && b[1] == 0x49 { return "image/webp" }
        return "image/jpeg"
    }

    // MARK: - 工具

    private func sendSync(_ req: URLRequest, wait: Double) -> (Data?, Int) {
        let sem = DispatchSemaphore(value: 0)
        var result: Data?
        var status = 0
        let task = session.dataTask(with: req) { data, resp, _ in
            status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            result = data
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + wait) == .timedOut {
            task.cancel()
            return (nil, 0)
        }
        return (result, status)
    }

    private static func hexHead(_ data: Data, _ n: Int) -> String {
        return data.prefix(n).map { String(format: "%02x", $0) }.joined()
    }
}