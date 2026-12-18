import Foundation
import WebKit

/// JS ↔ 原生 的桥：JS 发请求路径，原生取数、解密，再把 base64(UTF8) 回传
final class Bridge: NSObject, WKScriptMessageHandler {
    static let shared = Bridge()

    weak var webView: WKWebView?
    let base = "https://ccc.chaojichaojichanga.com:35620"
    private let queue = DispatchQueue(label: "nn.net", qos: .userInitiated)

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
        req.timeoutInterval = 25
        req.setValue("1.7.0", forHTTPHeaderField: "v")
        req.setValue("ios", forHTTPHeaderField: "p")
        req.setValue("com.fei.sdf.hdhsj", forHTTPHeaderField: "pkg")
        req.setValue("prince/1.7.0", forHTTPHeaderField: "User-Agent")

        guard let body = sendSync(req), !body.isEmpty else { return fail("network") }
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
        req.timeoutInterval = 20
        if !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        guard let body = sendSync(req) else { return fail("network") }
        deliver(body)
    }

    /// 同步请求（后台队列里调用）
    private func sendSync(_ req: URLRequest) -> Data? {
        let sem = DispatchSemaphore(value: 0)
        var result: Data?
        let task = URLSession.shared.dataTask(with: req) { data, _, _ in
            result = data
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 30)
        return result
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
