import Foundation
import Network

/// 本地 HTTP 代理：把 AVPlayer 的 http 请求转给带签名/防盗链的上游。
/// 相比自定义 scheme，这是真实 http 响应，AVPlayer 不会因为媒体类型嗅探失败而报 -12881。
final class LocalProxy {
    static let shared = LocalProxy()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "nn.proxy")
    private var signer: Src24Signer?
    /// 不需要逐条签名、但上游要求特定请求头（如 UA: Mozi）时用这套头
    private var extraHeaders: [String: String] = [:]
    private(set) var port: UInt16 = 0
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    /// 启动监听（幂等），返回是否可用
    @discardableResult
    func start(signer: Src24Signer) -> Bool {
        self.signer = signer
        self.extraHeaders = ["User-Agent": signer.userAgent, "Accept": "*/*"]
        return ensureListening()
    }

    /// 只带固定请求头的代理（缓存线路拿到的地址不需要再签名，但上游认 UA）
    @discardableResult
    func start(headers: [String: String]) -> Bool {
        self.signer = nil
        var h = headers
        if (h["User-Agent"] ?? "").isEmpty { h["User-Agent"] = "Mozi" }
        if (h["Accept"] ?? "").isEmpty { h["Accept"] = "*/*" }
        self.extraHeaders = h
        return ensureListening()
    }

    private func ensureListening() -> Bool {
        if listener != nil, port > 0 { return true }
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: .any)
            l.stateUpdateHandler = { [weak self] state in
                if case .ready = state {
                    self?.port = l.port?.rawValue ?? 0
                    ok = (self?.port ?? 0) > 0
                    sem.signal()
                }
            }
            l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener = l
            l.start(queue: queue)
        } catch {
            Log.write("proxy start fail \(error.localizedDescription)")
            return false
        }
        _ = sem.wait(timeout: .now() + 3)
        return ok
    }

    /// 把真实地址包装成本地代理地址（保留扩展名，便于播放器判断媒体类型）
    func url(for real: URL) -> URL? {
        guard port > 0 else { return nil }
        let b64 = Data(real.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let name = real.lastPathComponent.isEmpty ? "index.m3u8" : real.lastPathComponent
        return URL(string: "http://127.0.0.1:\(port)/p/\(b64)/\(name)")
    }

    static func unwrap(path: String) -> URL? {
        let comps = path.split(separator: "/", omittingEmptySubsequences: true)
        guard comps.count >= 2, comps[0] == "p" else { return nil }
        var s = String(comps[1]).replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) else { return nil }
        return URL(string: t)
    }

    // MARK: - 连接处理

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        var buffer = Data()
        func read() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let d = data { buffer.append(d) }
                if let r = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(data: buffer[..<r.lowerBound], encoding: .utf8) ?? ""
                    self.serve(conn, head: head)
                    return
                }
                if error != nil || isComplete || buffer.count > 128 * 1024 {
                    conn.cancel()
                    return
                }
                read()
            }
        }
        read()
    }

    private func serve(_ conn: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let first = lines.first?.split(separator: " ") ?? []
        guard first.count >= 2 else { conn.cancel(); return }
        let method = String(first[0])
        var target = String(first[1])
        if target.hasPrefix("http://"), let u = URL(string: target) { target = u.path }
        let path = target.split(separator: "?").first.map(String.init) ?? target

        var range: String?
        for l in lines.dropFirst() {
            let low = l.lowercased()
            if low.hasPrefix("range:") { range = l.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) }
        }

        guard let real = LocalProxy.unwrap(path: path) else {
            reply(conn, status: 404, type: "text/plain", body: Data("bad path".utf8), extra: nil)
            return
        }
        let signed = signer?.signed(real) ?? real
        var req = URLRequest(url: signed)
        req.httpMethod = method == "HEAD" ? "HEAD" : "GET"
        req.timeoutInterval = 25
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(signer?.userAgent ?? "Mozi", forHTTPHeaderField: "User-Agent")
        }
        if req.value(forHTTPHeaderField: "Accept") == nil {
            req.setValue("*/*", forHTTPHeaderField: "Accept")
        }
        if let r = range { req.setValue(r, forHTTPHeaderField: "Range") }

        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if err != nil || status == 0 {
                self.reply(conn, status: 502, type: "text/plain", body: Data("upstream error".utf8), extra: nil)
                return
            }
            if status >= 400 {
                self.reply(conn, status: status, type: "text/plain",
                           body: data ?? Data(), extra: nil)
                return
            }
            let body = data ?? Data()
            let text = String(data: body, encoding: .utf8)
            if (text?.hasPrefix("#EXTM3U") ?? false) || real.path.contains(".m3u8") {
                let rewritten = self.rewrite(text ?? "", base: real)
                self.reply(conn, status: 200, type: "application/vnd.apple.mpegurl",
                           body: Data(rewritten.utf8), extra: nil)
            } else {
                let cr = http?.value(forHTTPHeaderField: "Content-Range")
                self.reply(conn, status: status, type: LocalProxy.mime(for: real),
                           body: body, extra: cr.map { ["Content-Range": $0] } ?? nil)
            }
        }.resume()
    }

    private func reply(_ conn: NWConnection, status: Int, type: String, body: Data, extra: [String: String]?) {
        var head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : (status == 206 ? "Partial Content" : "STATUS"))\r\n"
        head += "Content-Type: \(type)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Accept-Ranges: bytes\r\n"
        if let extra = extra {
            for (k, v) in extra { head += "\(k): \(v)\r\n" }
        }
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    static func mime(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "m4s", "mp4", "m4v": return "video/mp4"
        case "aac", "m4a": return "audio/mp4"
        case "m3u8": return "application/vnd.apple.mpegurl"
        default: return "video/mp2t"
        }
    }

    /// 播放列表里每一行都换成代理地址
    private func rewrite(_ text: String, base: URL) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let l = String(line)
            func local(_ s: String) -> String {
                guard let abs = URL(string: s, relativeTo: base)?.absoluteURL,
                      let p = LocalProxy.shared.url(for: abs) else { return s }
                return p.absoluteString
            }
            if l.hasPrefix("#") {
                guard l.contains("URI=\""), let st = l.range(of: "URI=\""),
                      let en = l[st.upperBound...].firstIndex(of: "\"") else { return l }
                let raw = String(l[st.upperBound..<en])
                return l.replacingOccurrences(of: "URI=\"\(raw)\"", with: "URI=\"\(local(raw))\"")
            }
            let t = l.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? l : local(t)
        }.joined(separator: "\n")
    }
}
