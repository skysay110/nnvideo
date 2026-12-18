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
    /// 本地文件（mp4）或离线 HLS 资产目录（movpkg）
    var localPath: String = ""
    /// 离线 HLS 播放时用远端地址，系统会自动走本地缓存
    var playURL: String = ""
    /// 同一集的多个线路，第一个解析不出来就换下一个
    var candidates: [String] = []
    var candidateIndex: Int = 0

    var fileURL: URL { DownloadManager.storageDir.appendingPathComponent(fileName) }

    var title: String {
        if vodName.isEmpty { return episode.isEmpty ? "已缓存视频" : episode }
        if episode.isEmpty || episode == vodName { return vodName }
        return "\(vodName) · \(episode)"
    }
}

/// 离线缓存：
/// - mp4 直接存文件
/// - HLS(m3u8) 用系统 AVAssetDownloadURLSession 存成离线资产，播放时还走原地址即可离线看
final class DownloadManager: NSObject {

    static let shared = DownloadManager()

    private(set) var tasks: [DownloadTask] = []
    var onChange: (() -> Void)?

    private var httpSession: URLSession!
    private var hlsSession: AVAssetDownloadURLSession!
    private var assetTasks: [String: AVAssetDownloadTask] = [:]
    private var runningId: String?
    private var activeHLS: HLSDownloader?

    static var storageDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Download", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static var manifestURL: URL {
        storageDir.appendingPathComponent("manifest.json")
    }

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 7200
        httpSession = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)

        let hcfg = URLSessionConfiguration.background(withIdentifier: "nnvideo.hls.offline")
        hcfg.timeoutIntervalForRequest = 20
        hcfg.timeoutIntervalForResource = 7200
        hlsSession = AVAssetDownloadURLSession(configuration: hcfg,
                                               assetDownloadDelegate: self,
                                               delegateQueue: OperationQueue.main)
        loadManifest()
        scanDisk()
    }

    // MARK: - 对外接口

    /// candidates: 同一集的多个线路（playerId|url），按顺序尝试
    @discardableResult
    func start(vodId: String, vodName: String, episode: String,
               candidates: [(playerId: String, url: String)],
               done: ((Bool, String) -> Void)? = nil) -> Bool {
        let name = DownloadManager.fileName(vod: vodName, ep: episode)
        if tasks.contains(where: { $0.fileName == name && ($0.state == .done || $0.state == .running) }) {
            done?(false, "这一集已经在缓存里了")
            return false
        }
        guard !candidates.isEmpty else {
            done?(false, "这一集没有可下载的地址")
            return false
        }
        var t = DownloadTask(id: name, vodId: vodId, vodName: vodName, episode: episode,
                             fileName: name, progress: 0, state: .waiting, note: "", byteSize: 0)
        t.candidates = candidates.map { "\($0.playerId)\u{1}\($0.url)" }
        t.candidateIndex = 0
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
            cleanLocal(t)
            try? FileManager.default.removeItem(at: t.fileURL)
            removeManifest(id: id)
        }
        tasks.removeAll { $0.id == id }
        notify()
    }

    /// 删掉本地内容：HLS 目录整目录删，mp4 删文件
    private func cleanLocal(_ t: DownloadTask) {
        guard !t.localPath.isEmpty else { return }
        let u = URL(fileURLWithPath: t.localPath)
        if u.lastPathComponent == "index.m3u8" {
            try? FileManager.default.removeItem(at: u.deletingLastPathComponent())
        } else {
            try? FileManager.default.removeItem(at: u)
        }
    }

    func removeAll() {
        cancelRunning()
        for t in tasks {
            cleanLocal(t)
            try? FileManager.default.removeItem(at: t.fileURL)
        }
        tasks.removeAll()
        try? FileManager.default.removeItem(at: DownloadManager.manifestURL)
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
        tryCandidate(id: t.id, index: t.candidateIndex)
    }

    /// 逐个线路试解析，解析不出来就换下一条
    private func tryCandidate(id: String, index: Int) {
        guard let t = task(id: id) else { next(); return }
        guard index < t.candidates.count else {
            fail(id: id, note: "所有线路都取不到播放地址")
            return
        }
        let parts = t.candidates[index].components(separatedBy: "\u{1}")
        let playerId = parts.first ?? ""
        let epUrl = parts.count > 1 ? parts[1] : ""
        if let i = tasks.firstIndex(where: { $0.id == id }) { tasks[i].candidateIndex = index }

        PlayResolver.shared.resolve(playerId: playerId, epUrl: epUrl) { [weak self] url, via in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard self.runningId == id else { return }
                guard let url = url else {
                    // 这条线路解析失败，换下一条
                    self.tryCandidate(id: id, index: index + 1)
                    return
                }
                if url.absoluteString.lowercased().contains(".mp4") {
                    self.downloadDirect(id: id, url: url)
                } else {
                    self.startHLSDownload(id: id, url: url)
                }
                _ = via
            }
        }
    }

    private func next() {
        runningId = nil
        pump()
    }

    // MARK: - mp4 直下

    private func downloadDirect(id: String, url: URL) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(DownloadManager.browserUA, forHTTPHeaderField: "User-Agent")
        if let scheme = url.scheme, let host = url.host {
            req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        let task = httpSession.downloadTask(with: req)
        task.taskDescription = id
        task.resume()
    }

    static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    // MARK: - HLS 离线资产

    private func startHLSDownload(id: String, url: URL) {
        guard task(id: id) != nil else { next(); return }
        let dir = DownloadManager.storageDir.appendingPathComponent("hls-\(abs(id.hashValue))", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        let referer = "\(url.scheme ?? "https")://\(url.host ?? "")/"
        let extra = Src24.shared.headers(for: url)
        let ua = extra["User-Agent"] ?? DownloadManager.browserUA
        let cookie = extra["Cookie"] ?? ""
        let signer = Src24.shared.signer(for: url)
        let downloader = HLSDownloader(userAgent: ua, referer: referer, cookie: cookie,
                                       sign: { real in signer?.signed(real) })
        activeHLS = downloader
        if let i = tasks.firstIndex(where: { $0.id == id }) {
            tasks[i].playURL = url.absoluteString
            tasks[i].localPath = dir.path
            tasks[i].note = ""
        }
        notify()
        Log.write("hls start host=\(url.host ?? "-")")

        downloader.run(playlistURL: url, outputDir: dir, progress: { [weak self] p in
            DispatchQueue.main.async { self?.update(id: id, progress: p) }
        }, completion: { [weak self] result in
            guard let self = self else { return }
            self.activeHLS = nil
            switch result {
            case .success(let listURL):
                Log.write("hls ok id=\(id)")
                self.finishHLS(id: id, localList: listURL, dir: dir)
            case .failure(let err):
                Log.write("hls fail id=\(id) msg=\(err.localizedDescription)")
                try? FileManager.default.removeItem(at: dir)
                self.fail(id: id, note: "缓存失败：\(err.localizedDescription)")
            }
        })
    }

    private func finishHLS(id: String, localList: URL, dir: URL) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { next(); return }
        let size = DownloadManager.directorySize(dir)
        guard size > 1024 else {
            try? FileManager.default.removeItem(at: dir)
            fail(id: id, note: "缓存下来是空的，换个线路试试")
            return
        }
        tasks[i].state = .done
        tasks[i].progress = 1
        tasks[i].byteSize = size
        tasks[i].note = ""
        tasks[i].localPath = localList.path
        tasks[i].playURL = ""
        saveManifest(tasks[i])
        notify()
        next()
    }

    // MARK: - 状态更新

    private func update(id: String, progress: Double?) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        if let p = progress, p.isFinite {
            tasks[i].progress = min(0.99, max(tasks[i].progress, p))
        }
        notify()
    }

    private func finishFile(id: String, url: URL) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { next(); return }
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size > 1024 else {
            try? FileManager.default.removeItem(at: url)
            fail(id: id, note: "下载下来是空文件，换个线路试试")
            return
        }
        tasks[i].state = .done
        tasks[i].progress = 1
        tasks[i].byteSize = size
        tasks[i].note = ""
        tasks[i].localPath = url.path
        notify()
        next()
    }

    private func finishAsset(id: String, location: URL, remote: String) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { next(); return }
        let size = DownloadManager.directorySize(location)
        tasks[i].state = .done
        tasks[i].progress = 1
        tasks[i].note = ""
        tasks[i].byteSize = size
        tasks[i].localPath = location.path
        tasks[i].playURL = remote
        saveManifest(tasks[i])
        notify()
        next()
    }

    private func fail(id: String, note: String) {
        if let i = tasks.firstIndex(where: { $0.id == id }) {
            tasks[i].state = .failed
            tasks[i].note = note
            tasks[i].progress = 0
            if !tasks[i].localPath.isEmpty {
                cleanLocal(tasks[i])
                tasks[i].localPath = ""
            }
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

    private func cancelRunning() {
        httpSession.getAllTasks { list in
            for t in list where t.state == .running { t.cancel() }
        }
        if let id = runningId {
            assetTasks[id]?.cancel()
            assetTasks[id] = nil
            if let i = tasks.firstIndex(where: { $0.id == id }) {
                tasks.remove(at: i)
            }
        }
        runningId = nil
    }

    // MARK: - 清单

    private func saveManifest(_ t: DownloadTask) {
        var list = (try? JSONSerialization.jsonObject(with: Data(contentsOf: DownloadManager.manifestURL))) as? [[String: Any]] ?? []
        list.removeAll { ($0["id"] as? String) == t.id }
        list.append([
            "id": t.id, "vodId": t.vodId, "vodName": t.vodName, "episode": t.episode,
            "fileName": t.fileName, "localPath": t.localPath, "playURL": t.playURL,
            "byteSize": t.byteSize, "title": t.title
        ])
        if let data = try? JSONSerialization.data(withJSONObject: list) {
            try? data.write(to: DownloadManager.manifestURL)
        }
    }

    private func removeManifest(id: String) {
        guard var list = (try? JSONSerialization.jsonObject(with: Data(contentsOf: DownloadManager.manifestURL))) as? [[String: Any]] else { return }
        list.removeAll { ($0["id"] as? String) == id }
        if let data = try? JSONSerialization.data(withJSONObject: list) {
            try? data.write(to: DownloadManager.manifestURL)
        }
    }

    private func loadManifest() {
        guard let list = (try? JSONSerialization.jsonObject(with: Data(contentsOf: DownloadManager.manifestURL))) as? [[String: Any]] else { return }
        for d in list {
            guard let id = d["id"] as? String,
                  let local = d["localPath"] as? String,
                  FileManager.default.fileExists(atPath: local) else { continue }
            var t = DownloadTask(id: id, vodId: d["vodId"] as? String ?? "",
                                 vodName: d["vodName"] as? String ?? "",
                                 episode: d["episode"] as? String ?? "",
                                 fileName: d["fileName"] as? String ?? id,
                                 progress: 1, state: .done, note: "",
                                 byteSize: (d["byteSize"] as? NSNumber)?.int64Value ?? 0)
            t.localPath = local
            t.playURL = d["playURL"] as? String ?? ""
            if t.vodName.isEmpty { t.vodName = d["title"] as? String ?? "" }
            tasks.append(t)
        }
    }

    // MARK: - 文件

    private func scanDisk() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: DownloadManager.storageDir,
                                                 includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for u in files where ["mp4", "mov"].contains(u.pathExtension.lowercased()) {
            if tasks.contains(where: { $0.localPath == u.path }) { continue }
            let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            guard size > 1024 else { continue }
            let base = u.deletingPathExtension().lastPathComponent
            var t = DownloadTask(id: u.lastPathComponent, vodId: "", vodName: base,
                                 episode: "", fileName: u.lastPathComponent,
                                 progress: 1, state: .done, note: "", byteSize: size)
            t.localPath = u.path
            tasks.append(t)
        }
    }

    private static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in en {
                total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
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
            self?.finishFile(id: id, url: dest)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let id = task.taskDescription else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        if task is AVAssetDownloadTask { return }  // HLS 走自己的回调
        DispatchQueue.main.async { [weak self] in
            self?.fail(id: id, note: error.localizedDescription)
        }
    }
}

// MARK: - HLS 离线资产下载

extension DownloadManager: AVAssetDownloadDelegate {

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didLoad timeRange: CMTimeRange,
                    totalTimeRangesLoaded loadedTimeRanges: [NSValue],
                    timeRangeExpectedToLoad: CMTimeRange) {
        guard let id = assetDownloadTask.taskDescription else { return }
        var loaded = 0.0
        for v in loadedTimeRanges {
            loaded += v.timeRangeValue.duration.seconds
        }
        let expect = timeRangeExpectedToLoad.duration.seconds
        let p = expect > 0 ? loaded / expect : 0
        DispatchQueue.main.async { [weak self] in
            self?.update(id: id, progress: p)
        }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let id = assetDownloadTask.taskDescription else { return }
        let remote = task(id: id)?.playURL ?? ""
        assetTasks[id] = nil
        DispatchQueue.main.async { [weak self] in
            self?.finishAsset(id: id, location: location, remote: remote)
        }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didCompleteWithError error: Error?) {
        guard let id = assetDownloadTask.taskDescription else { return }
        assetTasks[id] = nil
        guard let error = error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { [weak self] in
            self?.fail(id: id, note: "缓存中断：\(error.localizedDescription)")
        }
    }
}
