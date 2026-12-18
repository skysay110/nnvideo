import UIKit
import AVFoundation

/// 播放调度：统一管理自定义播放器的呈现与换集
final class PlayerHost: NSObject {
    static let shared = PlayerHost()

    private weak var current: PlayerViewController?

    func play(url: URL, title: String, onNext: (() -> Void)? = nil) {
        DispatchQueue.main.async {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                Log.write("audio session err: \(error.localizedDescription)")
            }

            if let cur = self.current, cur.presentingViewController != nil {
                cur.onNext = onNext
                cur.replace(url: url, title: title)
                return
            }

            guard let root = PlayerHost.topViewController() else {
                Log.write("player: no root vc")
                return
            }
            let vc = PlayerViewController(url: url, title: title)
            vc.onNext = onNext
            vc.modalPresentationStyle = .fullScreen
            vc.modalTransitionStyle = .crossDissolve
            self.current = vc
            root.present(vc, animated: true, completion: nil)
            Log.write("player present: \(url.host ?? "?")")
        }
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
