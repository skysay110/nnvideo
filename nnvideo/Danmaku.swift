import UIKit

// MARK: - 模型

struct DanmakuItem: Codable {
    var text: String
    var hex: String
    var type: Int        // 0 滚动 / 1 顶部 / 2 底部
    var time: Double
    var local: Bool = false

    var color: UIColor {
        return DanmakuColor.of(hex)
    }
}

enum DanmakuColor {
    static let palette: [String] = ["#FFFFFF", "#FFD166", "#7CF7D2", "#7EC8FF", "#FF6B9A", "#C4A2FF"]

    static func of(_ raw: String) -> UIColor {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s = String(s.dropFirst()) }
        if s.hasPrefix("0X") { s = String(s.dropFirst(2)) }
        if s.count == 8 { s = String(s.dropFirst(2)) }
        if s.count == 3 {
            let chars = Array(s)
            s = "\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])"
        }
        guard s.count == 6, let v = UInt32(s, radix: 16) else {
            // 服务端偶尔给十进制色值
            if let n = UInt32(raw.trimmingCharacters(in: .whitespaces)) {
                return UIColor(red: CGFloat((n >> 16) & 0xFF) / 255.0,
                               green: CGFloat((n >> 8) & 0xFF) / 255.0,
                               blue: CGFloat(n & 0xFF) / 255.0,
                               alpha: 1)
            }
            return .white
        }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255.0,
                       green: CGFloat((v >> 8) & 0xFF) / 255.0,
                       blue: CGFloat(v & 0xFF) / 255.0,
                       alpha: 1)
    }
}

// MARK: - 本地弹幕存储（自己发的弹幕 + 播放过的弹幕缓存）

final class DanmakuStore {
    static let shared = DanmakuStore()

    private let key = "nn.danmaku.v1"
    private var cache: [String: [DanmakuItem]] = [:]

    private init() {
        load()
    }

    private func mapKey(_ vodId: String, _ episode: Int) -> String {
        return "\(vodId)#\(episode)"
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let obj = try? JSONDecoder().decode([String: [DanmakuItem]].self, from: data) else {
            return
        }
        cache = obj
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    func local(vodId: String, episode: Int) -> [DanmakuItem] {
        return cache[mapKey(vodId, episode)] ?? []
    }

    func add(vodId: String, episode: Int, item: DanmakuItem) {
        let k = mapKey(vodId, episode)
        var list = cache[k] ?? []
        list.append(item)
        if list.count > 400 {
            list = Array(list.suffix(400))
        }
        cache[k] = list
        persist()
    }

    func count(vodId: String, episode: Int) -> Int {
        return (cache[mapKey(vodId, episode)] ?? []).count
    }
}

// MARK: - 服务端弹幕拉取

enum DanmakuLoader {

    /// 服务端接口：/danmaku?vod_id=&episode_index=
    static func load(vodId: String, episode: Int, completion: @escaping ([DanmakuItem]) -> Void) {
        let path = "/danmaku?vod_id=\(Query.encode(vodId))&episode_index=\(episode)"
        API.shared.get(path) { obj in
            var out: [DanmakuItem] = []
            if let arr = obj?["data"] as? [[String: Any]] {
                for raw in arr {
                    let text = API.text(raw["content"])
                    if text.isEmpty { continue }
                    let hex = API.text(raw["color"])
                    let typeRaw = API.text(raw["type"]).lowercased()
                    var type = 0
                    if typeRaw == "top" { type = 1 }
                    if typeRaw == "bottom" { type = 2 }
                    if typeRaw == "1" { type = 1 }
                    if typeRaw == "2" { type = 2 }
                    var time: Double = 0
                    if let n = raw["time"] as? NSNumber { time = n.doubleValue }
                    if let s = raw["time"] as? String { time = Double(s) ?? 0 }
                    out.append(DanmakuItem(text: text,
                                           hex: hex.isEmpty ? "#FFFFFF" : hex,
                                           type: type,
                                           time: max(0, time),
                                           local: false))
                }
            }
            Log.write("danmaku remote vod=\(vodId) ep=\(episode) n=\(out.count)")
            let local = DanmakuStore.shared.local(vodId: vodId, episode: episode)
            let merged = (out + local).sorted { $0.time < $1.time }
            completion(merged)
        }
    }
}

// MARK: - 弹幕渲染层

final class DanmakuOverlayView: UIView {

    var speedFactor: CGFloat = 1.0 {
        didSet { speedFactor = min(2.0, max(0.6, speedFactor)) }
    }
    var fontSize: CGFloat = 15
    var contentAlpha: CGFloat = 0.95
    var showRatio: CGFloat = 1.0      // 弹幕占用屏高比例
    var playing = true {
        didSet {
            if !playing { lastTime = 0 }
        }
    }
    var timeProvider: (() -> Double)?

    private var queue: [DanmakuItem] = []
    private var cursor = 0
    private var lastVideoTime: Double = -1
    private var lastTime: CFTimeInterval = 0
    private var laneRelease: [Double] = []
    private var nodes: [DanmakuNode] = []
    private var link: CADisplayLink?
    private var topInset: CGFloat = 10

    private struct DanmakuNode {
        let label: UILabel
        var x: CGFloat
        let y: CGFloat
        let speed: CGFloat
        let width: CGFloat
        let type: Int
        var life: CGFloat
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = true
        startLink()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        link?.invalidate()
    }

    private func startLink() {
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    // MARK: 数据

    func load(_ items: [DanmakuItem]) {
        queue = items.sorted { $0.time < $1.time }
        cursor = 0
        lastVideoTime = -1
        clearNodes()
    }

    func clearNodes() {
        for n in nodes {
            n.label.removeFromSuperview()
        }
        nodes.removeAll()
        laneRelease.removeAll()
    }

    func resetCursor(to t: Double) {
        cursor = 0
        while cursor < queue.count && queue[cursor].time < t - 1.0 {
            cursor += 1
        }
    }

    func send(_ item: DanmakuItem) {
        spawn(item)
    }

    // MARK: 帧循环

    @objc private func tick(_ sender: CADisplayLink) {
        let now = sender.timestamp
        if lastTime == 0 {
            lastTime = now
            return
        }
        var dt = CGFloat(now - lastTime)
        lastTime = now
        if !playing {
            return
        }
        dt = min(dt, 0.12)
        guard bounds.width > 8, bounds.height > 8 else { return }

        let current = timeProvider?() ?? 0
        if lastVideoTime < 0 || abs(current - lastVideoTime) > 2.6 {
            resetCursor(to: current)
        }
        lastVideoTime = current

        while cursor < queue.count && queue[cursor].time <= current + 0.15 {
            spawn(queue[cursor])
            cursor += 1
        }

        var i = nodes.count - 1
        while i >= 0 {
            if nodes[i].type == 0 {
                nodes[i].x -= nodes[i].speed * dt
                nodes[i].label.frame.origin.x = nodes[i].x
                if nodes[i].x + nodes[i].width < -6 {
                    nodes[i].label.removeFromSuperview()
                    nodes.remove(at: i)
                }
            } else {
                nodes[i].life -= dt
                let life = nodes[i].life
                nodes[i].label.alpha = min(1.0, max(0.0, life)) * contentAlpha
                if life <= 0 {
                    nodes[i].label.removeFromSuperview()
                    nodes.remove(at: i)
                }
            }
            i -= 1
        }
    }

    // MARK: 投放

    private func spawn(_ item: DanmakuItem) {
        var text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        if text.count > 60 { text = String(text.prefix(60)) }

        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        label.textColor = item.color
        label.alpha = contentAlpha
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.55
        label.layer.shadowRadius = 2.5
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.sizeToFit()
        addSubview(label)

        let w = label.bounds.width
        let laneHeight = fontSize + 13
        let usable = max(laneHeight, bounds.height * showRatio - topInset)

        if item.type == 1 {
            label.center = CGPoint(x: bounds.midX, y: topInset + fontSize)
            nodes.append(DanmakuNode(label: label, x: label.frame.minX, y: label.frame.minY,
                                     speed: 0, width: w, type: 1, life: 3.2))
            return
        }
        if item.type == 2 {
            label.center = CGPoint(x: bounds.midX, y: bounds.height - fontSize - 30)
            nodes.append(DanmakuNode(label: label, x: label.frame.minX, y: label.frame.minY,
                                     speed: 0, width: w, type: 2, life: 3.2))
            return
        }

        let laneCount = max(1, Int(usable / laneHeight))
        if laneRelease.count != laneCount {
            laneRelease = Array(repeating: 0, count: laneCount)
        }
        let now = CACurrentMediaTime()
        var lane = -1
        for i in 0..<laneCount where laneRelease[i] <= now {
            lane = i
            break
        }
        if lane < 0 {
            lane = Int.random(in: 0..<laneCount)
        }
        let duration = 8.2 / Double(speedFactor)
        let speed = (bounds.width + w) / CGFloat(duration)
        laneRelease[lane] = now + Double((w + 40) / speed)

        let y = topInset + CGFloat(lane) * laneHeight
        label.frame.origin = CGPoint(x: bounds.width, y: y)
        nodes.append(DanmakuNode(label: label, x: bounds.width, y: y, speed: speed, width: w, type: 0, life: 0))

        if nodes.count > 90 {
            let first = nodes.removeFirst()
            first.label.removeFromSuperview()
        }
    }

    func setTopInset(_ v: CGFloat) {
        topInset = v
    }
}

// MARK: - 弹幕输入条

final class DanmakuInputBar: GlassView {

    var onSend: ((String, String) -> Void)?

    private let field = UITextField()
    private let sendButton = UIButton(type: .system)
    private let dots = UIStackView()
    private var pickedHex = "#FFFFFF"

    init() {
        super.init(tone: .dark, radius: 24)
        build()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func build() {
        dots.axis = .horizontal
        dots.spacing = 7
        dots.alignment = .center
        dots.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dots)

        var first = true
        for hex in DanmakuColor.palette {
            let b = UIButton(type: .custom)
            b.backgroundColor = DanmakuColor.of(hex)
            b.layer.cornerRadius = 7
            b.layer.borderWidth = 1.2
            b.layer.borderColor = UIColor(white: 1, alpha: first ? 0.85 : 0.20).cgColor
            b.widthAnchor.constraint(equalToConstant: 14).isActive = true
            b.heightAnchor.constraint(equalToConstant: 14).isActive = true
            b.addTarget(self, action: #selector(pickColor(_:)), for: .touchUpInside)
            dots.addArrangedSubview(b)
            first = false
        }

        field.attributedPlaceholder = NSAttributedString(string: "发一条弹幕…",
                                                         attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.42)])
        field.textColor = .white
        field.font = Theme.font(13)
        field.tintColor = Theme.accent
        field.returnKeyType = .send
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(field)

        sendButton.setTitle("发送", for: .normal)
        sendButton.titleLabel?.font = Theme.font(13, .semibold)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.backgroundColor = Theme.accent
        sendButton.layer.cornerRadius = 14
        sendButton.layer.cornerCurve = .continuous
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.addTarget(self, action: #selector(sendTap), for: .touchUpInside)
        content.addSubview(sendButton)

        NSLayoutConstraint.activate([
            dots.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            dots.centerYAnchor.constraint(equalTo: content.centerYAnchor),

            field.leadingAnchor.constraint(equalTo: dots.trailingAnchor, constant: 10),
            field.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: 34),

            sendButton.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 8),
            sendButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            sendButton.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 52),
            sendButton.heightAnchor.constraint(equalToConstant: 28),

            content.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    @objc private func pickColor(_ sender: UIButton) {
        for v in dots.arrangedSubviews {
            v.layer.borderColor = UIColor(white: 1, alpha: 0.20).cgColor
        }
        sender.layer.borderColor = UIColor(white: 1, alpha: 0.9).cgColor
        for (i, v) in dots.arrangedSubviews.enumerated() where v === sender {
            pickedHex = DanmakuColor.palette[min(i, DanmakuColor.palette.count - 1)]
        }
    }

    @objc private func sendTap() {
        submit()
    }

    private func submit() {
        guard let text = field.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        field.text = ""
        field.resignFirstResponder()
        onSend?(text, pickedHex)
    }

    func focus() {
        field.becomeFirstResponder()
    }
}

extension DanmakuInputBar: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        submit()
        return true
    }
}
