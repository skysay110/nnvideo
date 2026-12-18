import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Log.write("启动（液态玻璃原生 UI）")

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Theme.bg
        window.rootViewController = RootTabController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
