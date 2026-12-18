import Foundation
import UIKit

struct VodItem {
    let id: String
    let name: String
    let pic: String
    let remarks: String
    let score: String
}

struct Episode {
    let name: String
    let url: String
}

struct PlaySource {
    let playerId: String
    let prio: Int
    let episodes: [Episode]
}

struct Category {
    let id: String
    let name: String
    let ext: [String: String]
}

/// 加密接口客户端：base64 + AES-128-ECB，key 由「请求 path（已百分号编码）」派生
final class API {
    static let shared = API()

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    static func text(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return ""
    }

    static func int(_ any: Any?) -> Int {
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s) ?? 0 }
        return 0
    }

    // MARK: - 加密接口

    func get(_ path: String, completion: @escaping ([String: Any]?) -> Void) {
        guard let url = URL(string: Log.apiBase + path) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("1.7.0", forHTTPHeaderField: "v")
        req.setValue("ios", forHTTPHeaderField: "p")
        req.setValue("com.fei.sdf.hdhsj", forHTTPHeaderField: "pkg")
        req.setValue("prince/1.7.0", forHTTPHeaderField: "User-Agent")
        if let token = Session.token {
            req.setValue(token, forHTTPHeaderField: "token")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        session.dataTask(with: req) { data, _, err in
            guard let data = data,
                  let text = String(data: data, encoding: .utf8),
                  let plain = Crypto.decrypt(base64: text, path: path),
                  let obj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] else {
                Log.write("api fail path=\(path) err=\(err?.localizedDescription ?? "-")")
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(obj) }
        }.resume()
    }

    // MARK: - 明文接口（播放地址解析线路）

    func getText(_ urlString: String, userAgent: String, timeout: Double, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        if !userAgent.isEmpty { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        session.dataTask(with: req) { data, _, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }
            DispatchQueue.main.async { completion(text) }
        }.resume()
    }
}

/// 封面图缓存：走 PosterLoader 的「海报规则」下载 + 解密，再转 UIImage
final class ImageStore {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, UIImage>()

    func cached(_ url: String) -> UIImage? {
        guard !url.isEmpty else { return nil }
        return cache.object(forKey: url as NSString)
    }

    func image(for url: String, completion: @escaping (UIImage?) -> Void) {
        guard !url.isEmpty else { completion(nil); return }
        if let img = cache.object(forKey: url as NSString) {
            completion(img)
            return
        }
        PosterLoader.shared.load(urlString: url) { [weak self] data in
            guard let data = data, let img = UIImage(data: data) else {
                completion(nil)
                return
            }
            self?.cache.setObject(img, forKey: url as NSString)
            completion(img)
        }
    }
}
