import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Bridge.log("启动")

        let frame = UIScreen.main.bounds
        let window = UIWindow(frame: frame)
        self.window = window

        let config = WKWebViewConfiguration()
        config.userContentController.add(Bridge.shared, name: "nn")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: frame, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        Bridge.shared.webView = webView

        let vc = UIViewController()
        vc.view = webView
        window.rootViewController = vc
        window.makeKeyAndVisible()

        if let file = Bundle.main.url(forResource: "ui", withExtension: "html"),
           let html = try? String(contentsOf: file, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: nil)
            Bridge.log("已加载内置页面")
        } else {
            Bridge.log("找不到 ui.html")
        }
        return true
    }
}
