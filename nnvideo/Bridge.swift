import Foundation
import WebKit

/// JS ↔ 原生 的桥：JS 发请求路径，原生取数、解密，再把 base64(UTF8) 回传
final class Bridge: NSObject, WKScriptMessageHandler {
    static let shared = Bridge()

    weak var webView: WKWebView?
    static let apiBase = "https://ccc.chaojichaojichanga.com:35620"
    let base = Bridge.apiBase
    private let queue = DispatchQueue(label: "nn.net", qos: .userInitiated)
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.timeoutIntervalForRequest = 25
        return URLSession(configuration: c)
    }()

    /// 启动日志，写到 App 的 Documents/nn.log
    static func log(_ text: String) {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let file = dir.appendingPathComponent("nn.log")
        let line = "[\(Date().timeIntervalSince1970)] \(text)\n"
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile()
            h.write(line.data(using: .utf8) ?? Data())
            try? h.close()
        } else {
            try? line.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    func userContentController(_ userContentController: WKUserContentController,
                              didReceive message: WKScriptMessage) {
        guard let body = message.body as? String else { return }
        if body == "BOOT" {
            Bridge.log("页面脚本已运行")
            return
        }
        if body.hasPrefix("LOG|") {
            Bridge.log("js: " + String(body.dropFirst(4)))
            return
        }
        // PLAY|播放地址|标题 —— 交给系统原生播放器
        if body.hasPrefix("PLAY|") {
            let parts = body.dropFirst(5).split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            let urlStr = String(parts.first ?? "")
            let title = parts.count > 1 ? String(parts[1]) : ""
            if let u = URL(string: urlStr) {
                Bridge.log("PLAY host=" + (u.host ?? "?") + " scheme=" + (u.scheme ?? "?"))
                PlayerHost.shared.play(url: u, title: title)
            } else {
                Bridge.log("PLAY bad url")
            }
            return
        }
        // IMG|编号|图片地址 —— 按海报规则下载/解密封面，回传 data: URL
        if body.hasPrefix("IMG|") {
            let parts = body.dropFirst(4).split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return }
            let id = String(parts[0]).filter { $0.isNumber || $0.isLetter }
            let urlStr = String(parts[1])
            PosterLoader.shared.load(urlString: urlStr) { [weak self] data in
                guard let self = self else { return }
                guard let data = data, !data.isEmpty else {
                    self.imgDone(id: id, dataUrl: "")
                    return
                }
                let dataUrl = "data:\(PosterLoader.shared.mime(of: data));base64,\(data.base64EncodedString())"
                self.imgDone(id: id, dataUrl: dataUrl)
            }
            return
        }
        queue.async { [weak self] in
            guard let self = self else { return }
            if body.hasPrefix("RAW|") {
                let rest = body.dropFirst(4)
                let parts = rest.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                let url = String(parts.first ?? "")
                let ua = parts.count > 1 ? String(parts[1]) : ""
                self.fetchRaw(url: url, userAgent: ua)
            } else {
                self.fetchAPI(path: body)
            }
        }
    }

    // MARK: - 加密接口

    private func fetchAPI(path: String) {
        guard let url = URL(string: base + path) else { return fail("bad url") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("1.7.0", forHTTPHeaderField: "v")
        req.setValue("ios", forHTTPHeaderField: "p")
        req.setValue("com.fei.sdf.hdhsj", forHTTPHeaderField: "pkg")
        req.setValue("prince/1.7.0", forHTTPHeaderField: "User-Agent")

        guard let body = sendSync(req, wait: 18), !body.isEmpty else { return fail("network") }
        guard let text = String(data: body, encoding: .utf8) else { return fail("empty") }
        guard let plain = Crypto.decrypt(base64: text, path: path), !plain.isEmpty else {
            return fail("decrypt")
        }
        deliver(plain)
    }

    // MARK: - 明文直取（播放地址解析）

    private func fetchRaw(url: String, userAgent: String) {
        guard let target = URL(string: url) else { return fail("bad url") }
        var req = URLRequest(url: target)
        req.timeoutInterval = 6                 // 解析服务器连不上时快速放弃，交给备用线路
        if !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        guard let body = sendSync(req, wait: 8) else {
            Bridge.log("raw timeout: " + (URL(string: url)?.host ?? "?"))
            return fail("timeout")
        }
        // 只有查询参数里带 id/url 的解析接口才有意义，这里不关心具体内容
        deliver(body)
    }

    /// 同步请求（后台队列里调用）：超时用信号量硬切，避免死等
    private func sendSync(_ req: URLRequest, wait: Double) -> Data? {
        let sem = DispatchSemaphore(value: 0)
        var result: Data?
        var status = -1
        var errText = ""
        let task = session.dataTask(with: req) { data, resp, err in
            result = data
            status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            errText = err?.localizedDescription ?? ""
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + wait) == .timedOut {
            task.cancel()
            Bridge.log("net timeout host=" + (req.url?.host ?? "?"))
            return nil
        }
        if result == nil {
            Bridge.log("net err host=" + (req.url?.host ?? "?") + " status=\(status) err=\(errText)")
        }
        return result
    }

    // MARK: - 封面回传

    private func imgDone(id: String, dataUrl: String) {
        let js = "window.__nn_img('\(id)','\(dataUrl)')"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // MARK: - 回传给 JS

    private func deliver(_ data: Data) {
        let b64 = data.base64EncodedString()
        let js = "window.__nn_done('\(b64)')"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func fail(_ why: String) {
        let js = "window.__nn_fail('\(why)')"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}