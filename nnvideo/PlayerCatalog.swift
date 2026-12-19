import Foundation

/// 线路的中文名与说明：全部来自 /config 里的 parser（player_id → player_name / player_desc），
/// 和安卓端显示的完全一致（小草线路 / 暴风资源 / 天空资源 …）
enum PlayerCatalog {

    private(set) static var names: [String: String] = [:]
    private(set) static var descs: [String: String] = [:]
    private static var loading = false

    static func load(_ done: (() -> Void)? = nil) {
        if !names.isEmpty {
            DispatchQueue.main.async { done?() }
            return
        }
        if loading { return }
        loading = true
        API.shared.get("/config") { obj in
            loading = false
            let list = (obj?["data"] as? [String: Any])?["parser"] as? [[String: Any]] ?? []
            var n: [String: String] = [:]
            var d: [String: String] = [:]
            for p in list {
                let pid = API.text(p["player_id"])
                guard !pid.isEmpty else { continue }
                let nm = API.text(p["player_name"])
                if !nm.isEmpty { n[pid] = shorten(nm) }
                let ds = API.text(p["player_desc"])
                if !ds.isEmpty { d[pid] = ds }
            }
            if !n.isEmpty { names = n }
            if !d.isEmpty { descs = d }
            DispatchQueue.main.async { done?() }
        }
    }

    /// 去掉「（有广）」「（屏蔽海外）」这类括号后缀，胶囊上更干净
    private static func shorten(_ s: String) -> String {
        var t = s
        for (open, close) in [("（", "）"), ("(", ")")] {
            while let a = t.range(of: open) {
                let rest = t[a.upperBound...]
                guard let b = rest.range(of: close) else { break }
                t.removeSubrange(a.lowerBound..<b.upperBound)
            }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func name(_ pid: String) -> String {
        if let n = names[pid], !n.isEmpty { return n }
        switch pid {
        case "madou": return "牛牛视频"
        case "nnzy10": return "瓜田"
        case "newxc": return "小草线路"
        case "bfzy": return "暴风资源"
        case "tkzy": return "天空资源"
        case "lzzy": return "量子资源"
        case "kkzy": return "豪华资源"
        case "ffzy": return "菲菲资源"
        case "jszy": return "极速资源"
        case "jyzy": return "金鹰资源"
        case "snzy": return "索尼资源"
        case "shizi": return "臻享线路"
        case "xm3u8": return "牛牛资源"
        case "djzy": return "牛牛短剧"
        default: return pid.isEmpty ? "线路" : pid.uppercased()
        }
    }

    static func desc(_ pid: String) -> String {
        return descs[pid] ?? ""
    }
}
