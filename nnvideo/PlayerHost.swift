import UIKit
import AVFoundation

/// 一次播放会话：详情页把剧集列表 + 当前集交给播放器，播放器负责连播和进度记忆
struct PlaySession {
    var vodId: String
    var vodName: String
    var pic: String
    var playerId: String
    var sourceIndex: Int
    var episodes: [Episode]
    var index: Int

    var episodeName: String {
        guard index >= 0, index < episodes.count else { return "" }
        return episodes[index].name
    }
}

/// 播放调度：统一管理播放器的呈现、换集与复用
final class PlayerHost {

    static let shared = PlayerHost()

    private weak var current: PlayerViewController?

    func play(session: PlaySession, startAt: Double = 0) {
        DispatchQueue.main.async {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                Log.write("audio session err: \(error.localizedDescription)")
            }

            if let cur = self.current, cur.presentingViewController != nil {
                cur.load(session: session, startAt: startAt)
                return
            }

            guard let root = PlayerHost.topViewController() else {
                Log.write("player: no root vc")
                return
            }
            let vc = PlayerViewController(session: session, startAt: startAt)
            vc.showsOwnClose = true
            vc.modalPresentationStyle = .fullScreen
            vc.modalTransitionStyle = .crossDissolve
            self.current = vc
            root.present(vc, animated: true, completion: nil)
            Log.write("player present vod=\(session.vodId) ep=\(session.index)")
        }
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            if presented is UIAlertController { break }
            top = presented
        }
        return top
    }
}
