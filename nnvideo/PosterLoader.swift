import Foundation
import CommonCrypto

/// 封面图加载：对齐安卓端「海报图片规则」机制
/// 1. 请求 /images/poster-rules 拿到规则（每个封面域名对应 origin / 加密方式 / key / iv / UA）
/// 2. 把封面地址的域名替换成规则里的 origin（真实对象名往往多一个 .js），按规则带 UA 下载
/// 3. 下载到的内容按 mode 解密（aes_base64 / aes_raw / xor_100 ...）得到真正的图片
/// 4. 某个域名对不上规则时，拿全部规则的 origin + key/iv 兜底试一遍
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
    private var rulesList: [Rule] = []
    private var rulesLoaded = false
    /// 某个封面域名已经验证过可用的规则（下次直接命中，不再试探）
    private var routeCache: [String: Rule] = [:]
    /// 完全连不上的 origin，避免每次封面都等超时
    private var deadOrigins: Set<String> = []
    /// 已经确认失败的封面地址，不再重复请求
    private var failedURLs: Set<String> = []
    /// 同一域名连续失败次数，够多就不再走全规则兜底
    private var hostFailCount: [String: Int] = [:]
    /// 已经探过全规则兜底的域名（每个域名只探一次，避免整页封面重复开请求）
    private var hostExplored: Set<String> = []
    /// 该域名第一次真正拿到 200 但解不出图片时的现场：状态/长度/头部hex/文件名
    private var probes: [String: String] = [:]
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

    private func remember(_ host: String, _ rule: Rule) {
        lock.lock()
        routeCache[host] = rule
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
        rulesList = Array(map.values)
        rulesLoaded = true
        lock.unlock()
        Log.write("poster rules loaded: \(map.count)")
    }

    // MARK: - 候选路径

    /// origin 上的真实对象名常比原地址多一个 ".js"（xxx.jpg → xxx.jpg.js），
    /// 有些对象名还带前导空格（编码成 %20），全部列出来依次试。
    private func paths(for urlString: String, orig: URL) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        func add(_ s: String) {
            if s.isEmpty || seen.contains(s) { return }
            seen.insert(s)
            out.append(s)
        }
        if let schemeRange = urlString.range(of: "://"),
           let slash = urlString[schemeRange.upperBound...].firstIndex(of: "/") {
            let suffix = String(urlString[slash...])
            add(suffix)
            add(suffix + ".js")
        }
        let name = orig.lastPathComponent
        if !name.isEmpty {
            add("/" + name)
            add("/" + name + ".js")
            add("/%20" + name)
            add("/%20" + name + ".js")
        }
        return out
    }

    // MARK: - 下载 + 解密

    /// 用某条规则把一批候选路径试一遍
    private func attemptRule(_ r: Rule, host: String, paths: [String], timeout: Double) -> (Data?, Int, Data?) {
        var origin = r.origin
        while origin.hasSuffix("/") { origin.removeLast() }
        guard !origin.isEmpty, !paths.isEmpty else { return (nil, 0, nil) }

        var lastStatus = 0
        var lastRaw: Data?
        for p in paths {
            guard let u = URL(string: origin + p) else { continue }
            var req = URLRequest(url: u)
            req.timeoutInterval = timeout
            if !r.userAgent.isEmpty { req.setValue(r.userAgent, forHTTPHeaderField: "User-Agent") }
            let (body, status) = sendSync(req, wait: timeout + 3)
            guard let raw = body, !raw.isEmpty else {
                lastStatus = status
                if status == 0 {
                    // 这个 origin 连不上，整轮跳过
                    lock.lock()
                    deadOrigins.insert(PosterLoader.hostOf(origin))
                    lock.unlock()
                    break
                }
                continue
            }
            lastStatus = status
            lastRaw = raw
            if status >= 400 { continue }
            if PosterLoader.isImage(raw) { return (raw, status, raw) }
            if let d = decode(raw, rule: r, filename: u.lastPathComponent) { return (d, status, raw) }
            if let d = decodeAny(raw, rule: r) { return (d, status, raw) }
            let name = String(u.lastPathComponent.prefix(22))
            let probe = "\(host) \(status) \(raw.count)\n\(name)\n\(PosterLoader.hexHead(raw, 3))"
            lock.lock()
            if probes[host] == nil { probes[host] = probe }
            lock.unlock()
        }
        return (nil, lastStatus, lastRaw)
    }

    private func fetchSync(_ urlString: String) -> Data? {
        guard let orig = URL(string: urlString), let host = orig.host?.lowercased() else {
            record(urlString, "URL无效")
            return nil
        }

        lock.lock()
        if failedURLs.contains(urlString) {
            lock.unlock()
            return nil
        }
        let matched = rules[host]
        let cached = routeCache[host]
        let list = rulesList
        let dead = deadOrigins
        lock.unlock()

        let allPaths = paths(for: urlString, orig: orig)
        let namePaths = allPaths.filter { $0.hasSuffix(".js") }

        var lastStatus = 0
        var lastRaw: Data?
        var triedOrigins = Set<String>()

        // 1) 已验证规则 → 该域名规则（只试最可能的几条路径，控制耗时）
        for rule in [cached, matched].compactMap({ $0 }) {
            if triedOrigins.contains(rule.origin) { continue }
            triedOrigins.insert(rule.origin)
            let (img, st, raw) = attemptRule(rule, host: host, paths: Array(allPaths.prefix(3)), timeout: 4)
            if let img = img {
                remember(host, rule)
                return img
            }
            lastStatus = st
            if raw != nil { lastRaw = raw }
        }

        // 2) 兜底：拿其它规则的 origin + key/iv 试一遍
        //    每个封面域名只探一次（谁先探到谁负责探），避免整页封面同时开一大堆请求
        lock.lock()
        var shouldExplore = false
        if !hostExplored.contains(host) {
            hostExplored.insert(host)
            shouldExplore = true
        }
        lock.unlock()
        if shouldExplore {
            for rule in list where !triedOrigins.contains(rule.origin) {
                if dead.contains(PosterLoader.hostOf(rule.origin)) { continue }
                triedOrigins.insert(rule.origin)
                let (img, st, raw) = attemptRule(rule,
                                                 host: host,
                                                 paths: Array(namePaths.prefix(2)),
                                                 timeout: 4)
                if let img = img {
                    remember(host, rule)
                    return img
                }
                lastStatus = st
                if raw != nil { lastRaw = raw }
            }
        }

        // 3) 普通图床（没有规则）：直接取原地址
        if matched == nil, cached == nil {
            var req = URLRequest(url: orig)
            req.timeoutInterval = 8
            let (body, status) = sendSync(req, wait: 10)
            if let raw = body, !raw.isEmpty {
                lastStatus = status
                lastRaw = raw
                if PosterLoader.isImage(raw) { return raw }
                let dummy = Rule(marker: "", origin: "", mode: "", key: "", iv: "", userAgent: "")
                if let d = decodeAny(raw, rule: dummy) { return d }
            } else {
                lastStatus = status
            }
        }

        lock.lock()
        failedURLs.insert(urlString)
        if failedURLs.count > 600 { failedURLs.removeAll() }
        hostFailCount[host, default: 0] += 1
        lock.unlock()

        lock.lock()
        let probe = probes[host]
        lock.unlock()

        let modeText = matched?.mode ?? cached?.mode ?? "无规则"
        Log.write("img fail host=\(host) mode=\(modeText) st=\(lastStatus) len=\(lastRaw?.count ?? 0)")
        if let probe = probe {
            record(urlString, probe)
        } else {
            record(urlString, "\(host) \(modeText)\nst=\(lastStatus) len=\(lastRaw?.count ?? 0)\n\(lastRaw.map { PosterLoader.hexHead($0, 3) } ?? "-")")
        }
        return nil
    }

    /// 兜底：穷举常见还原方式
    private func decodeAny(_ data: Data, rule: Rule) -> Data? {
        let key = Array(rule.key.utf8)
        let iv = Array(rule.iv.utf8)
        let iv0 = [UInt8](repeating: 0, count: 16)

        // 1) 明文 CBC（明文可能是 base64 文本）
        if key.count == 16 {
            if let o = Crypto.decryptCBC(data, key: key, iv: iv.count == 16 ? iv : iv0) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
            // 2) 明文 ECB
            if let o = Crypto.decryptECB(data, key: key) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
        }
        // 3) base64 → CBC / ECB
        if let b = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
            if key.count == 16 {
                if let o = Crypto.decryptCBC(b, key: key, iv: iv.count == 16 ? iv : iv0) {
                    if PosterLoader.isImage(o) { return o }
                    if let img = PosterLoader.imageFromBase64(o) { return img }
                }
                if let o = Crypto.decryptECB(b, key: key) {
                    if PosterLoader.isImage(o) { return o }
                    if let img = PosterLoader.imageFromBase64(o) { return img }
                }
            }
            // key 不是 16 位时用 md5 派生的 16 位
            if !rule.key.isEmpty {
                let k2 = PosterLoader.md5Key(rule.key)
                if let o = Crypto.decryptCBC(b, key: k2, iv: iv.count == 16 ? iv : iv0) {
                    if PosterLoader.isImage(o) { return o }
                    if let img = PosterLoader.imageFromBase64(o) { return img }
                }
            }
        }
        // 4) md5 摘要拆成 key + iv
        if !rule.key.isEmpty {
            let hex = PosterLoader.md5Hex(rule.key)
            let kA = Array(hex.prefix(16).utf8)
            let ivA = Array(hex.suffix(16).utf8)
            if let o = Crypto.decryptCBC(data, key: kA, iv: ivA) {
                if PosterLoader.isImage(o) { return o }
                if let img = PosterLoader.imageFromBase64(o) { return img }
            }
        }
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
            if key.count == 16, iv.count == 16,
               let out = Crypto.decryptCBC(data, key: key, iv: iv) {
                if PosterLoader.isImage(out) { return out }
                if let img = PosterLoader.imageFromBase64(out) { return img }
            }
            return nil
        case "aes_base64":
            let key = Array(rule.key.utf8)
            let iv = Array(rule.iv.utf8)
            let k2 = key.count == 16 ? key : PosterLoader.md5Key(rule.key)
            // 实测顺序：密文 --AES-CBC--> base64 文本 --base64--> JPEG
            if let mid = Crypto.decryptCBC(data, key: k2, iv: iv.count == 16 ? iv : [UInt8](repeating: 0, count: 16)) {
                if PosterLoader.isImage(mid) { return mid }
                if let img = PosterLoader.imageFromBase64(mid) { return img }
            }
            if let mid = Crypto.decryptECB(data, key: k2) {
                if PosterLoader.isImage(mid) { return mid }
                if let img = PosterLoader.imageFromBase64(mid) { return img }
            }
            // 兜底：body 本身是 base64
            if let raw = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]) {
                if let out = Crypto.decryptCBC(raw, key: k2, iv: iv.count == 16 ? iv : [UInt8](repeating: 0, count: 16)) {
                    if PosterLoader.isImage(out) { return out }
                    if let img = PosterLoader.imageFromBase64(out) { return img }
                }
            }
            return nil
        case "aes_filename_md5":
            // key 为空：key/iv 全部由文件名 md5 派生，穷举常见组合
            return PosterLoader.sweepFilenameKey(data, filename: filename)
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

    /// aes_filename_md5：key/iv 完全由文件名 md5 派生，穷举各种拆法
    static func sweepFilenameKey(_ data: Data, filename: String) -> Data? {
        let base = (filename as NSString).deletingPathExtension
        var seeds: [String] = [filename, base]
        for ext in [".jpg", ".png", ".webp", ".js", ".jpeg"] {
            seeds.append(base + ext)
            seeds.append(filename + ext)
        }
        seeds.append(base.lowercased())
        seeds.append(base.uppercased())

        var bodies: [Data] = [data]
        if let b = Data(base64Encoded: data, options: [.ignoreUnknownCharacters]), b.count >= 32 {
            bodies.append(b)
        }
        let zero = [UInt8](repeating: 0, count: 16)

        func accept(_ o: Data?) -> Data? {
            guard let o = o else { return nil }
            if isImage(o) { return o }
            if let img = imageFromBase64(o) { return img }
            return trimToImage(o)
        }

        for seed in seeds {
            let hex = md5Hex(seed)
            let kA = Array(hex.prefix(16).utf8)
            let kB = Array(hex.suffix(16).utf8)
            let kR = md5Raw(seed)
            for body in bodies {
                let aligned = body.count % 16 == 0
                if aligned {
                    if let o = accept(Crypto.decryptCBC(body, key: kA, iv: zero)) { return o }
                    if let o = accept(Crypto.decryptCBC(body, key: kA, iv: kB)) { return o }
                    if let o = accept(Crypto.decryptCBC(body, key: kB, iv: kA)) { return o }
                    if let o = accept(Crypto.decryptCBC(body, key: kR, iv: zero)) { return o }
                    if let o = accept(Crypto.decryptCBC(body, key: kR, iv: kR)) { return o }
                }
                if let o = accept(Crypto.decryptECB(body, key: kA)) { return o }
                if let o = accept(Crypto.decryptECB(body, key: kB)) { return o }
                if let o = accept(Crypto.decryptECB(body, key: kR)) { return o }
                // 异或兜底
                var bytes = [UInt8](body)
                for i in 0..<bytes.count { bytes[i] ^= kR[i % 16] }
                if let o = accept(Data(bytes)) { return o }
            }
        }
        return nil
    }

    /// 解密结果前面可能带脏字节，找出 JPEG 区间
    static func trimToImage(_ data: Data) -> Data? {
        guard data.count > 2000 else { return nil }
        let start = Data([0xFF, 0xD8, 0xFF])
        guard let r = data.range(of: start, in: 0..<min(data.count, 128)) else { return nil }
        let sub = data.subdata(in: r.lowerBound..<data.count)
        // 必须还有 JPEG 结束标记，避免随机密文碰巧命中
        guard sub.count > 2000,
              sub.range(of: Data([0xFF, 0xD9]), in: (sub.count - 64)..<sub.count) != nil else { return nil }
        return sub
    }

    static func hostOf(_ origin: String) -> String {
        guard let u = URL(string: origin), let h = u.host else { return origin }
        return h.lowercased()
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
        // AVIF / HEIC 等 ISO-BMFF 容器：偏移 4 处是 ftyp
        if b.count >= 8 && (String(bytes: b[4..<8], encoding: .ascii) ?? "") == "ftyp" { return true }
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
