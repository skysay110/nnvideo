import Foundation
import CryptoKit
import AVFoundation

/// newxc 缓存线路的 CDN 签名：wsSecret = md5(replace_encrypt_domain + path + hex(时间))
/// 最终地址 = replace_domain + path + "?" + ck明文 + "&wsSecret=..&wsTime=.."
struct Src24Signer {
    let ckPlain: String
    let domain: String
    let encrypt: String
    let userAgent: String

    init?(ckRaw: String, domain: String, encrypt: String, userAgent: String) {
        guard !ckRaw.isEmpty, !domain.isEmpty, !encrypt.isEmpty else { return nil }
        let plain = Src24Signer.decodeCK(ckRaw)
        guard !plain.isEmpty else { return nil }
        self.ckPlain = plain
        self.domain = domain.hasSuffix("/") ? String(domain.dropLast()) : domain
        self.encrypt = encrypt
        self.userAgent = userAgent.isEmpty ? "Mozi" : userAgent
    }

    static func decodeCK(_ ck: String) -> String {
        if ck.contains("=") && ck.contains("&") { return ck }
        var s = ck.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        if let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8), !t.isEmpty {
            return t
        }
        return ""
    }

    static func normalizedPath(_ url: URL) -> String {
        let parts = url.path.split(separator: "/").map(String.init)
        return "/" + parts.joined(separator: "/")
    }

    /// 对一个真实媒体地址生成带签名的地址
    func signed(_ real: URL) -> URL? {
        let path = Src24Signer.normalizedPath(real)
        let ws = String(Int(Date().timeIntervalSince1970), radix: 16)
        let md5 = Src24Signer.md5Hex(encrypt + path + ws)
        let text = domain + path + "?" + ckPlain + "&wsSecret=" + md5 + "&wsTime=" + ws
        return URL(string: text)
    }

    static func md5Hex(_ s: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 用自定义 scheme 拦截 AVPlayer 的每一次请求：播放列表重写成签名地址，分片逐个签名
final class SignedResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "nnsign"
    static let host = "x"

    private let signer: Src24Signer
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private let lock = NSLock()
    private let session: URLSession

    init(signer: Src24Signer) {
        self.signer = signer
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
        super.init()
    }

    static func wrap(_ real: URL) -> URL {
        let b64 = Data(real.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        // 必须以 .m3u8 结尾：AVFoundation 先按扩展名判定媒体类型，否则直接 -12881 打不开
        return URL(string: "\(scheme)://\(host)/\(b64).m3u8")!
    }

    static func unwrap(_ url: URL) -> URL? {
        var s = url.path
        if s.hasPrefix("/") { s.removeFirst() }
        if let dot = s.lastIndex(of: "."), s[s.index(after: dot)...].count <= 5 {
            s = String(s[s.startIndex..<dot])
        }
        s = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) else { return nil }
        return URL(string: t)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme == SignedResourceLoader.scheme,
              let real = SignedResourceLoader.unwrap(url) else { return false }
        start(loadingRequest, real: real)
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        lock.lock()
        let t = tasks[ObjectIdentifier(loadingRequest)]
        tasks.removeValue(forKey: ObjectIdentifier(loadingRequest))
        lock.unlock()
        t?.cancel()
    }

    private func start(_ req: AVAssetResourceLoadingRequest, real: URL) {
        guard let signed = signer.signed(real) else {
            req.finishLoading(with: NSError(domain: "nn.sign", code: -1))
            return
        }
        var r = URLRequest(url: signed)
        r.timeoutInterval = 25
        r.setValue(signer.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("*/*", forHTTPHeaderField: "Accept")
        let key = ObjectIdentifier(req)
        let task = session.dataTask(with: r) { [weak self] data, resp, err in
            guard let self = self else { return }
            self.lock.lock()
            self.tasks.removeValue(forKey: key)
            self.lock.unlock()
            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if let err = err {
                req.finishLoading(with: err)
                return
            }
            guard status == 200, let data = data else {
                req.finishLoading(with: NSError(domain: "nn.sign", code: status,
                                                userInfo: [NSLocalizedDescriptionKey: "CDN \(status)"]))
                return
            }
            let text = String(data: data, encoding: .utf8)
            let isPlaylist = (text?.hasPrefix("#EXTM3U") ?? false) || real.path.contains(".m3u8")
            if isPlaylist, let text = text {
                let rewritten = self.rewrite(text, base: real)
                self.respond(req, body: Data(rewritten.utf8), type: "application/vnd.apple.mpegurl")
            } else {
                self.respond(req, body: data, type: SignedResourceLoader.mime(for: real))
            }
        }
        lock.lock()
        tasks[key] = task
        lock.unlock()
        task.resume()
    }

    /// 兜底方案：把播放列表抓下来、每条地址当场签好，存成本地 m3u8 交给 AVPlayer 播放
    static func makeLocalPlaylist(real: URL, signer: Src24Signer, completion: @escaping (URL?) -> Void) {
        var r = URLRequest(url: real)
        r.timeoutInterval = 25
        r.setValue(signer.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: r) { data, _, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8),
                  text.hasPrefix("#EXTM3U") else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            func sign(_ s: String) -> String {
                guard let abs = URL(string: s, relativeTo: real)?.absoluteURL,
                      let signed = signer.signed(abs) else { return s }
                return signed.absoluteString
            }
            let out = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
                let l = String(line)
                if l.hasPrefix("#") {
                    guard l.contains("URI=\""), let st = l.range(of: "URI=\""),
                          let en = l[st.upperBound...].firstIndex(of: "\"") else { return l }
                    let raw = String(l[st.upperBound..<en])
                    return l.replacingOccurrences(of: "URI=\"\(raw)\"", with: "URI=\"\(sign(raw))\"")
                }
                let t = l.trimmingCharacters(in: .whitespaces)
                return t.isEmpty ? l : sign(t)
            }.joined(separator: "\n")
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("nn-\(UUID().uuidString).m3u8")
            do {
                try Data(out.utf8).write(to: file)
                DispatchQueue.main.async { completion(file) }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }.resume()
    }

    /// 按扩展名给出分片 MIME，fMP4 与 TS 不能混用
    static func mime(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "m4s", "mp4", "m4v": return "video/mp4"
        case "aac", "m4a": return "audio/mp4"
        case "m3u8": return "application/vnd.apple.mpegurl"
        default: return "video/mp2t"
        }
    }

    private func respond(_ req: AVAssetResourceLoadingRequest, body: Data, type: String) {
        if let info = req.contentInformationRequest {
            info.contentType = type
            info.contentLength = Int64(body.count)
            info.isByteRangeAccessSupported = true
        }
        var out = body
        // AVPlayer 偶尔按字节区间取数据，必须切出对应片段，否则会判定媒体损坏
        if let dr = req.dataRequest, dr.requestedLength > 0 {
            let start = Int(max(0, dr.requestedOffset))
            if start < body.count {
                let len = min(Int(dr.requestedLength), body.count - start)
                out = body.subdata(in: start..<(start + len))
            }
        }
        req.dataRequest?.respond(with: out)
        req.finishLoading()
    }

    /// 把播放列表里的分片/密钥地址统一换成自定义 scheme
    private func rewrite(_ text: String, base: URL) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let l = String(line)
            if l.hasPrefix("#") {
                guard l.contains("URI=\"") else { return l }
                var out = l
                if let start = out.range(of: "URI=\"") {
                    let rest = out[start.upperBound...]
                    if let end = rest.firstIndex(of: "\"") {
                        let raw = String(rest[rest.startIndex..<end])
                        if let abs = URL(string: raw, relativeTo: base)?.absoluteURL {
                            out = out.replacingOccurrences(of: "URI=\"\(raw)\"",
                                                           with: "URI=\"\(SignedResourceLoader.wrap(abs).absoluteString)\"")
                        }
                    }
                }
                return out
            }
            let t = l.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { return l }
            if let abs = URL(string: t, relativeTo: base)?.absoluteURL {
                return SignedResourceLoader.wrap(abs).absoluteString
            }
            return l
        }.joined(separator: "\n")
    }
}
