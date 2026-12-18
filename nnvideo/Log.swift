import Foundation

/// 全局配置与本地日志（日志写到 App 的 Documents/nn.log）
enum Log {
    static let apiBase = "https://ccc.chaojichaojichanga.com:35620"

    static func write(_ text: String) {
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
}

/// URL 查询值编码：与接口端一致（中文百分号编码）
enum Query {
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
