import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Log.write("启动（原生 UI）")

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Theme.bg

        let nav = UINavigationController(rootViewController: MainViewController())
        nav.setNavigationBarHidden(true, animated: false)
        nav.view.backgroundColor = Theme.bg
        window.rootViewController = nav

        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
