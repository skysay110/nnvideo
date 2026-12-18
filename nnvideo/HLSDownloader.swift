import Foundation

/// 自建 HLS 下载器：解析 m3u8 → 下载全部分片（需要时 AES-128 解密）→ 生成本地播放列表
/// 不依赖系统的离线资产下载，哪一步失败都会给出明确原因
final class HLSDownloader {

    enum Fail: LocalizedError {
        case msg(String)

        var errorDescription: String? {
            switch self {
            case .msg(let s): return s
            }
        }
    }

    private struct KeyInfo {
        var uri: URL
        var iv: [UInt8]?
    }

    private struct Segment {
        var url: URL
        var duration: Double
        var key: KeyInfo?
        var index: Int
    }

    private let userAgent: String
    private let referer: String
    private let cookie: String
    private var sign: ((URL) -> URL?)?
    private let session: URLSession
    private var keyCache: [String: Data] = [:]

    init(userAgent: String, referer: String, cookie: String = "", sign: ((URL) -> URL?)? = nil) {
        self.userAgent = userAgent
        self.referer = referer
        self.cookie = cookie
        self.sign = sign
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
    }

    // MARK: - 入口

    func run(playlistURL: URL, outputDir: URL, depth: Int = 0,
             progress: @escaping (Double) -> Void,
             completion: @escaping (Result<URL, Error>) -> Void) {
        loadText(playlistURL) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                completion(.failure(err))
            case .success(let body):
                if body.contains("#EXT-X-STREAM-INF") {
                    guard depth < 3, let variant = HLSDownloader.variantURL(body, base: playlistURL) else {
                        completion(.failure(Fail.msg("主列表里没找到可用的清晰度")))
                        return
                    }
                    self.run(playlistURL: variant, outputDir: outputDir, depth: depth + 1,
                             progress: progress, completion: completion)
                    return
                }
                guard body.contains("#EXTINF") else {
                    completion(.failure(Fail.msg("这个地址不是点播列表，下载不了")))
                    return
                }
                self.parseThenFetch(body: body, base: playlistURL, outputDir: outputDir,
                                    progress: progress, completion: completion)
            }
        }
    }

    // MARK: - 取文本

    private func loadText(_ url: URL, completion: @escaping (Result<String, Error>) -> Void) {
        var req = URLRequest(url: (sign?(url) ?? nil) ?? url, timeoutInterval: 20)
        if !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        session.dataTask(with: req) { data, resp, err in
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(Fail.msg("列表被服务器拒绝（\(http.statusCode)）")))
                return
            }
            if let err = err {
                completion(.failure(Fail.msg("列表打不开：\(err.localizedDescription)")))
                return
            }
            guard let data = data, let text = String(data: data, encoding: .utf8),
                  text.contains("#EXTM3U") else {
                completion(.failure(Fail.msg("列表内容是空的")))
                return
            }
            completion(.success(text))
        }.resume()
    }

    // MARK: - 解析

    private static func variantURL(_ body: String, base: URL) -> URL? {
        let lines = body.components(separatedBy: .newlines)
        var wantNext = false
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-STREAM-INF") {
                wantNext = true
                continue
            }
            if wantNext {
                if line.hasPrefix("#") { continue }
                return URL(string: line, relativeTo: base)?.absoluteURL
            }
        }
        return nil
    }

    private func parseThenFetch(body: String, base: URL, outputDir: URL,
                                progress: @escaping (Double) -> Void,
                                completion: @escaping (Result<URL, Error>) -> Void) {
        var segments: [Segment] = []
        var currentKey: KeyInfo?
        var pendingDuration: Double = 0
        var seq = 0

        for raw in body.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-KEY") {
                let attrs = HLSDownloader.attributes(line)
                let method = (attrs["METHOD"] ?? "NONE").uppercased()
                if method == "AES-128", let uriText = attrs["URI"],
                   let keyURL = URL(string: uriText, relativeTo: base)?.absoluteURL {
                    var iv: [UInt8]?
                    if let ivText = attrs["IV"], ivText.lowercased().hasPrefix("0x") {
                        iv = HLSDownloader.hexBytes(String(ivText.dropFirst(2)))
                    }
                    currentKey = KeyInfo(uri: keyURL, iv: iv)
                } else {
                    currentKey = nil
                }
                continue
            }
            if line.hasPrefix("#EXTINF") {
                let head = line.dropFirst(7).components(separatedBy: ",").first ?? ""
                pendingDuration = Double(head.trimmingCharacters(in: .whitespaces)) ?? 0
                continue
            }
            if line.hasPrefix("#") { continue }
            guard let segURL = URL(string: line, relativeTo: base)?.absoluteURL else { continue }
            segments.append(Segment(url: segURL, duration: pendingDuration > 0 ? pendingDuration : 0,
                                    key: currentKey, index: seq))
            seq += 1
            pendingDuration = 0
        }

        guard !segments.isEmpty else {
            completion(.failure(Fail.msg("列表里没有分片")))
            return
        }

        fetchKeys(segments: segments, index: 0) { [weak self] err in
            guard let self = self else { return }
            if let err = err {
                completion(.failure(err))
                return
            }
            self.downloadSegments(segments, outputDir: outputDir, progress: progress) { result in
                switch result {
                case .failure(let e):
                    completion(.failure(e))
                case .success(let names):
                    do {
                        let listURL = try HLSDownloader.writePlaylist(segments: segments, names: names, dir: outputDir)
                        completion(.success(listURL))
                    } catch {
                        completion(.failure(Fail.msg("播放列表写不出来")))
                    }
                }
            }
        }
    }

    private static func attributes(_ line: String) -> [String: String] {
        var out: [String: String] = [:]
        guard let colon = line.firstIndex(of: ":") else { return out }
        let tail = String(line[line.index(after: colon)...])
        var key = ""
        var value = ""
        var inQuotes = false
        for ch in tail {
            if ch == "\"" {
                inQuotes.toggle()
                continue
            }
            if ch == "," && !inQuotes {
                if !key.isEmpty { out[key.trimmingCharacters(in: .whitespaces)] = value }
                key = ""
                value = ""
                continue
            }
            if ch == "=" && !inQuotes && key.isEmpty {
                key = value
                value = ""
                continue
            }
            value.append(ch)
        }
        if !key.isEmpty { out[key.trimmingCharacters(in: .whitespaces)] = value }
        return out
    }

    private static func hexBytes(_ s: String) -> [UInt8]? {
        var bytes: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let next = s.index(i, offsetBy: 2, limitedBy: s.endIndex) ?? s.endIndex
            guard let b = UInt8(s[i..<next], radix: 16) else { return nil }
            bytes.append(b)
            i = next
        }
        return bytes.count == 16 ? bytes : nil
    }

    // MARK: - 取 key

    private func fetchKeys(segments: [Segment], index: Int,
                           completion: @escaping (Error?) -> Void) {
        guard index < segments.count else {
            completion(nil)
            return
        }
        guard let key = segments[index].key else {
            fetchKeys(segments: segments, index: index + 1, completion: completion)
            return
        }
        let cacheKey = key.uri.absoluteString
        if keyCache[cacheKey] != nil {
            fetchKeys(segments: segments, index: index + 1, completion: completion)
            return
        }
        var req = URLRequest(url: (sign?(key.uri) ?? nil) ?? key.uri, timeoutInterval: 15)
        if !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(Fail.msg("解密密钥被拒绝（\(http.statusCode)）"))
                return
            }
            if let err = err {
                completion(Fail.msg("解密密钥取不到：\(err.localizedDescription)"))
                return
            }
            guard let data = data, data.count >= 16 else {
                completion(Fail.msg("解密密钥长度不对"))
                return
            }
            self.keyCache[cacheKey] = data
            self.fetchKeys(segments: segments, index: index + 1, completion: completion)
        }.resume()
    }

    // MARK: - 下载分片

    private func downloadSegments(_ segments: [Segment], outputDir: URL,
                                  progress: @escaping (Double) -> Void,
                                  completion: @escaping (Result<[String], Error>) -> Void) {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        let total = segments.count
        let lock = NSLock()
        let counter = ProgressBox()
        var failure: Error?
        var names = [String](repeating: "", count: total)

        for seg in segments {
            queue.addOperation { [weak self] in
                guard let self = self else { return }
                lock.lock()
                let stop = failure != nil
                lock.unlock()
                if stop { return }

                let name = String(format: "seg_%05d.ts", seg.index)
                let dest = outputDir.appendingPathComponent(name)
                if let size = try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 512 {
                    lock.lock()
                    names[seg.index] = name
                    lock.unlock()
                    counter.done(total: total, progress: progress)
                    return
                }

                var req = URLRequest(url: (self.sign?(seg.url) ?? nil) ?? seg.url, timeoutInterval: 20)
                if !self.userAgent.isEmpty { req.setValue(self.userAgent, forHTTPHeaderField: "User-Agent") }
                if !self.cookie.isEmpty { req.setValue(self.cookie, forHTTPHeaderField: "Cookie") }
                if !self.referer.isEmpty { req.setValue(self.referer, forHTTPHeaderField: "Referer") }
                let sem = DispatchSemaphore(value: 0)
                var payload: Data?
                var failureText: String?
                self.session.dataTask(with: req) { data, resp, err in
                    if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        failureText = "分片被服务器拒绝（\(http.statusCode)）"
                    } else if let err = err {
                        failureText = "分片下载中断：\(err.localizedDescription)"
                    } else if let data = data, !data.isEmpty {
                        payload = data
                    } else {
                        failureText = "分片是空的"
                    }
                    sem.signal()
                }.resume()
                sem.wait()

                if let text = failureText {
                    lock.lock()
                    if failure == nil { failure = HLSDownloader.Fail.msg(text) }
                    lock.unlock()
                    return
                }
                guard var data = payload else { return }
                if let key = seg.key,
                   let keyData = self.keyCache[key.uri.absoluteString] {
                    let iv = key.iv ?? HLSDownloader.sequenceIV(seg.index)
                    guard let plain = Crypto.aesCBCDecryptRaw(data, key: keyData, iv: iv) else {
                        lock.lock()
                        if failure == nil { failure = HLSDownloader.Fail.msg("分片解密失败") }
                        lock.unlock()
                        return
                    }
                    data = plain
                }
                do {
                    try data.write(to: dest)
                } catch {
                    lock.lock()
                    if failure == nil { failure = HLSDownloader.Fail.msg("分片存不下来") }
                    lock.unlock()
                    return
                }
                lock.lock()
                names[seg.index] = name
                lock.unlock()
                counter.done(total: total, progress: progress)
            }
        }

        queue.waitUntilAllOperationsAreFinished()
        if let failure = failure {
            completion(.failure(failure))
            return
        }
        let missing = names.contains { $0.isEmpty }
        if missing {
            completion(.failure(Fail.msg("有分片没下完整")))
            return
        }
        progress(0.99)
        completion(.success(names))
    }

    private static func sequenceIV(_ index: Int) -> [UInt8] {
        var iv = [UInt8](repeating: 0, count: 16)
        var n = UInt64(index)
        var i = 15
        while n > 0 && i >= 0 {
            iv[i] = UInt8(n & 0xFF)
            n >>= 8
            i -= 1
        }
        return iv
    }

    // MARK: - 写本地列表

    private static func writePlaylist(segments: [Segment], names: [String], dir: URL) throws -> URL {
        var text = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-PLAYLIST-TYPE:VOD\n"
        let maxDur = segments.map { $0.duration }.max() ?? 10
        text += "#EXT-X-TARGETDURATION:\(Int(maxDur.rounded(.up)))\n"
        text += "#EXT-X-MEDIA-SEQUENCE:0\n"
        for (i, seg) in segments.enumerated() {
            let dur = seg.duration > 0 ? seg.duration : 10
            text += "#EXTINF:\(String(format: "%.3f", dur)),\n\(names[i])\n"
        }
        text += "#EXT-X-ENDLIST\n"
        let url = dir.appendingPathComponent("index.m3u8")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// 分片完成计数（多线程安全）
final class ProgressBox {
    private let lock = NSLock()
    private var value = 0

    func done(total: Int, progress: @escaping (Double) -> Void) {
        lock.lock()
        value += 1
        let now = value
        lock.unlock()
        guard total > 0 else { return }
        let p = min(0.98, Double(now) / Double(total))
        DispatchQueue.main.async { progress(p) }
    }
}
