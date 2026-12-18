import UIKit
import AVFoundation
import AVKit

/// 系统原生播放器（AVPlayer / AVPlayerViewController）
/// 和原版 App 一样直接用 iOS 自带的 HLS 解码（含 AES-128 加密流），不依赖 WKWebView 的 <video>
final class PlayerHost: NSObject {
    static let shared = PlayerHost()
    private var player: AVPlayer?
    private var vc: AVPlayerViewController?

    func play(url: URL, title: String) {
        DispatchQueue.main.async {
            // 静音键打开也能出声
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                Bridge.log("audio session err: \(error.localizedDescription)")
            }
            guard let root = PlayerHost.topViewController() else {
                Bridge.log("player: no root vc")
                return
            }
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.automaticallyWaitsToMinimizeStalling = true
            self.player = p
            let c = AVPlayerViewController()
            c.player = p
            c.title = title
            c.modalPresentationStyle = .fullScreen
            self.vc = c

            NotificationCenter.default.addObserver(self,
                selector: #selector(self.itemFailed(_:)),
                name: .AVPlayerItemFailedToPlayToEndTime, object: item)
            NotificationCenter.default.addObserver(self,
                selector: #selector(self.itemStalled(_:)),
                name: .AVPlayerItemPlaybackStalled, object: item)

            root.present(c, animated: true) {
                p.play()
                Bridge.log("native player start")
            }
        }
    }

    @objc private func itemFailed(_ note: Notification) {
        let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
        Bridge.log("player failed: \(err?.localizedDescription ?? "unknown")")
    }

    @objc private func itemStalled(_ note: Notification) {
        Bridge.log("player stalled")
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let win = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
        var t = win?.rootViewController
        while let p = t?.presentedViewController { t = p }
        return t
    }
}