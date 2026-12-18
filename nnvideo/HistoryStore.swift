import Foundation

/// 一条观看记录（同时用于「继续观看」和进度记忆）
struct WatchRecord: Codable {
    var vodId: String
    var vodName: String
    var pic: String
    var playerId: String
    var sourceIndex: Int
    var index: Int
    var episodeName: String
    var position: Double
    var duration: Double
    var updatedAt: Double
}

/// 本地观看历史（UserDefaults 持久化，最多 120 条）
final class HistoryStore {
    static let shared = HistoryStore()

    private let key = "nn.watch.history.v1"
    private var items: [WatchRecord] = []

    private init() {
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([WatchRecord].self, from: data) else {
            return
        }
        items = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    var all: [WatchRecord] {
        return items
    }

    var isEmpty: Bool {
        return items.isEmpty
    }

    func record(_ vodId: String) -> WatchRecord? {
        return items.first { $0.vodId == vodId }
    }

    func upsert(_ record: WatchRecord) {
        var value = record
        value.updatedAt = Date().timeIntervalSince1970
        items.removeAll { $0.vodId == value.vodId }
        items.insert(value, at: 0)
        if items.count > 120 {
            items = Array(items.prefix(120))
        }
        persist()
    }

    /// 只更新进度，不改变剧集结构
    func updatePosition(vodId: String, position: Double, duration: Double) {
        guard let idx = items.firstIndex(where: { $0.vodId == vodId }) else { return }
        items[idx].position = position
        items[idx].duration = duration
        items[idx].updatedAt = Date().timeIntervalSince1970
        if idx > 0 {
            let item = items.remove(at: idx)
            items.insert(item, at: 0)
        }
        persist()
    }

    func remove(_ vodId: String) {
        items.removeAll { $0.vodId == vodId }
        persist()
    }

    func clear() {
        items.removeAll()
        persist()
    }
}
