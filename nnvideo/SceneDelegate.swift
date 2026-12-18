import UIKit

/// 走 scene 生命周期，才能用 UIWindowScene.requestGeometryUpdate 真正转屏
/// （旧式 window 生命周期的 App 拿不到 windowScene，请求只会静默失败）
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: windowScene)
        w.backgroundColor = Theme.bg
        w.rootViewController = RootTabController()
        window = w
        w.makeKeyAndVisible()
    }
}
