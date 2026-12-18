import Foundation
import AVFoundation

enum DownloadState: String {
    case waiting, running, done, failed

    var text: String {
        switch self {
        case .waiting: return "排队中"
        case .running: return "下载中"
        case .done: return "已完成"
        case .failed: return "失败"
        }
    }
}

/// 一条离线缓存记录
struct DownloadTask {
    var id: String
    var vodId: String
    var vodName: String
    var episode: String
    var fileName: String
    var progress: Double
    var state: DownloadState
    var note: String
    var byteSize: Int64
    /// 待下载时留着原始信息，真正开始时再解析
    var playerId: String = ""
    var epUrl: String = ""

    var fileURL: URL { DownloadManager.storageDir.appendingPathComponent(fileName) }

    var title: String {
        if vodName.isEmpty { return episode.isEmpty ? "已缓存视频" : episode }
        if episode.isEmpty || episode == vodName { return vodName }
        return "\(vodName) · \(episode)"
    }
}

/// 离线缓存：解析出真实地址后，mp4 直接下载，m3u8 转存成本地 mp4
final class DownloadManager: NSObject {

    static let shared = DownloadManager()

    private(set) var tasks: [DownloadTask] = []
    /// 列表有变化就回调，界面自己刷新
    var onChange: (() -> Void)?

    private var session: URLSession!
    private var runningId: String?
    private var exporting: AVAssetExportSession?
    private var pollTimer: Timer?

    static var storageDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Download", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 7200
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        scanDisk()
    }

    // MARK: - 对外接口

    @discardableResult
    func start(vodId: String, vodName: String, playerId: String,
               epUrl: String, episode: String,
               done: ((Bool, String) -> Void)? = nil) -> Bool {
        let name = DownloadManager.fileName(vod: vodName, ep: episode)
        if tasks.contains(where: { $0.fileName == name && $0.state != .failed }) {
            done?(false, "这一集已经在缓存里了")
            return false
        }
        var t = DownloadTask(id: name, vodId: vodId, vodName: vodName, episode: episode,
                             fileName: name, progress: 0, state: .waiting, note: "", byteSize: 0)
        t.playerId = playerId
        t.epUrl = epUrl
        // 同一个视频重下一遍时，把之前失败的那条替换掉
        tasks.removeAll { $0.fileName == name }
        tasks.insert(t, at: 0)
        notify()
        done?(true, "已加入缓存，进度在「我的 → 我的下载」里看")
        pump()
        return true
    }

    func task(id: String) -> DownloadTask? {
        return tasks.first { $0.id == id }
    }

    func remove(id: String) {
        if let t = task(id: id) {
            if t.state == .running { cancelRunning() }
            try? FileManager.default.removeItem(at: t.fileURL)
        }
        tasks.removeAll { $0.id == id }
        notify()
    }

    func removeAll() {
        cancelRunning()
        for t in tasks {
            try? FileManager.default.removeItem(at: t.fileURL)
        }
        tasks.removeAll()
        notify()
    }

    // MARK: - 队列

    private func pump() {
        guard runningId == nil else { return }
        guard let idx = tasks.firstIndex(where: { $0.state == .waiting }) else { return }
        let t = tasks[idx]
        runningId = t.id
        tasks[idx].state = .running
        tasks[idx].progress = 0.01
        notify()

        PlayResolver.shared.resolve(playerId: t.playerId, epUrl: t.epUrl) { [weak self] url, via in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard self.runningId == t.id else { return }
                guard let url = url else {
                    self.fail(id: t.id, note: "线路解析失败：\(via)")
                    return
                }
                let lower = url.absoluteString.lowercased()
                if lower.contains(".mp4") {
                    self.downloadDirect(id: t.id, url: url)
                } else {
                    self.exportHLS(id: t.id, url: url)
                }
            }
        }
    }

    private func next() {
        runningId = nil
        exporting = nil
        stopPoll()
        pump()
    }

    private func downloadDirect(id: String, url: URL) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(DownloadManager.browserUA, forHTTPHeaderField: "User-Agent")
        if let scheme = url.scheme, let host = url.host {
            req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        let task = session.downloadTask(with: req)
        task.taskDescription = id
        task.resume()
    }

    static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private func exportHLS(id: String, url: URL) {
        guard let t = task(id: id) else { next(); return }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": DownloadManager.browserUA]])
        asset.loadValuesAsynchronously(forKeys: ["exportable", "tracks"]) { [weak self] in
            DispatchQueue.main.async {
                guard let self = self, self.runningId == id else { return }
                var err: NSError?
                let st = asset.statusOfValue(forKey: "exportable", error: &err)
                guard st == .loaded else {
                    self.fail(id: id, note: "这个源不支持缓存（加密流或防盗链）")
                    return
                }
                // 挑一个这个资源真正支持的预设
                let presets = AVAssetExportSession.exportPresets(compatibleWith: asset)
                let order = [AVAssetExportPresetHighestQuality, AVAssetExportPresetMediumQuality,
                             AVAssetExportPresetLowQuality, AVAssetExportPresetPassthrough]
                guard let presetName = order.first(where: { presets.contains($0) }) ?? presets.first else {
                    self.fail(id: id, note: "这个源转不了，换条线路试试")
                    return
                }
                guard let ex = AVAssetExportSession(asset: asset, presetName: presetName) else {
                    self.fail(id: id, note: "这个源转不了，换条线路试试")
                    return
                }
                // 按它支持的封装来（有的源只能写 mov）
                let ext = ex.supportedFileTypes.contains(.mp4) ? "mp4"
                        : (ex.supportedFileTypes.contains(.mov) ? "mov" : "mp4")
                var name = t.fileName
                if ext != "mp4" {
                    name = (name as NSString).deletingPathExtension + "." + ext
                }
                if let i = self.tasks.firstIndex(where: { $0.id == id }) {
                    self.tasks[i].fileName = name
                }
                let out = DownloadManager.storageDir.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: out)

                ex.outputURL = out
                ex.outputFileType = ext == "mp4" ? .mp4 : .mov
                ex.shouldOptimizeForNetworkUse = true
                self.exporting = ex
                self.startPoll(id: id)

                ex.exportAsynchronously { [weak self] in
                    DispatchQueue.main.async {
                        guard let self = self, self.runningId == id else { return }
                        self.stopPoll()
                        if ex.status == .completed {
                            self.finish(id: id, url: out)
                        } else if ex.status == .cancelled {
                            self.next()
                        } else {
                            let e = ex.error as NSError?
                            let code = e.map { "(\($0.domain) \($0.code))" } ?? ""
                            self.fail(id: id, note: "转存失败 \(code) 换条线路试试")
                        }
                    }
                }
            }
        }
    }

    private func startPoll(id: String) {
        stopPoll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self = self, let ex = self.exporting else { return }
            self.update(id: id, progress: Double(ex.progress))
        }
    }

    private func stopPoll() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func cancelRunning() {
        session.getAllTasks { list in
            for t in list where t.state == .running { t.cancel() }
        }
        exporting?.cancelExport()
        stopPoll()
        if let id = runningId, let i = tasks.firstIndex(where: { $0.id == id }) {
            tasks.remove(at: i)
        }
        runningId = nil
        exporting = nil
    }

    // MARK: - 状态更新

    private func update(id: String, progress: Double?) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        if let p = progress, p.isFinite {
            tasks[i].progress = min(0.99, max(tasks[i].progress, p))
        }
        notify()
    }

    private func finish(id: String, url: URL) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { next(); return }
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size > 1024 else {
            try? FileManager.default.removeItem(at: url)
            fail(id: id, note: "转存出来的文件是空的")
            return
        }
        tasks[i].state = .done
        tasks[i].progress = 1
        tasks[i].byteSize = size
        tasks[i].note = ""
        notify()
        next()
    }

    private func fail(id: String, note: String) {
        if let i = tasks.firstIndex(where: { $0.id == id }) {
            tasks[i].state = .failed
            tasks[i].note = note
            tasks[i].progress = 0
            try? FileManager.default.removeItem(at: tasks[i].fileURL)
        }
        notify()
        next()
    }

    private func notify() {
        if Thread.isMainThread {
            onChange?()
        } else {
            DispatchQueue.main.async { [weak self] in self?.onChange?() }
        }
    }

    // MARK: - 文件

    /// 已经存在磁盘上的缓存，启动时读回来
    private func scanDisk() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: DownloadManager.storageDir,
                                                 includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for u in files where ["mp4", "mov"].contains(u.pathExtension.lowercased()) {
            let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            guard size > 1024 else { continue }
            let base = u.deletingPathExtension().lastPathComponent
            tasks.append(DownloadTask(id: u.lastPathComponent, vodId: "", vodName: base,
                                      episode: "", fileName: u.lastPathComponent,
                                      progress: 1, state: .done, note: "", byteSize: size))
        }
    }

    private static func fileName(vod: String, ep: String) -> String {
        var base = "\(vod)_\(ep)"
        base = base.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
        if base.count > 60 { base = String(base.prefix(60)) }
        if base.isEmpty { base = "video_\(Int(Date().timeIntervalSince1970))" }
        return base + ".mp4"
    }

    static func sizeText(_ bytes: Int64) -> String {
        if bytes <= 0 { return "" }
        let mb = Double(bytes) / 1024 / 1024
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024) }
        return String(format: "%.1f MB", mb)
    }
}

// MARK: - mp4 直接下载

extension DownloadManager: URLSessionDownloadDelegate {

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription else { return }
        let p = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        DispatchQueue.main.async { [weak self] in
            self?.update(id: id, progress: p)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription, let t = task(id: id) else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            DispatchQueue.main.async { [weak self] in
                self?.fail(id: id, note: "服务器拒绝下载（\(http.statusCode)）")
            }
            return
        }
        let dest = t.fileURL
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.fail(id: id, note: "保存失败：\(error.localizedDescription)")
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.finish(id: id, url: dest)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let id = task.taskDescription else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { [weak self] in
            self?.fail(id: id, note: error.localizedDescription)
        }
    }
}
