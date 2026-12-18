import UIKit

/// 根容器：直接使用系统 UITabBarController。
/// iOS 26 上系统会自带液态玻璃 Dock 外观、按压缩放、按住划动切换与系统动效，
/// 和时钟 App 的底栏完全一致；老系统自动用系统毛玻璃。
final class RootTabController: UITabBarController {

    private var previousIndex = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        overrideUserInterfaceStyle = .dark
        delegate = self
        buildTabs()

        // 不自定义 appearance，交给系统原生材质（iOS 26 即液态玻璃）
        // 选中项用首页品牌绿，未选中用半透明白
        tabBar.tintColor = Theme.green
        tabBar.unselectedItemTintColor = UIColor(white: 1, alpha: 0.48)
        tabBar.isTranslucent = true
    }

    private func buildTabs() {
        let configs: [(UIViewController, String, String)] = [
            (MainViewController(), "首页", "house.fill"),
            (RankViewController(), "榜单", "flame.fill"),
            (MineViewController(), "我的", "person.crop.circle.fill")
        ]

        var stack: [UIViewController] = []
        for (i, cfg) in configs.enumerated() {
            let nav = AppNavController(rootViewController: cfg.0)
            nav.setNavigationBarHidden(true, animated: false)
            // 隐藏导航栏后系统会关掉边缘返回手势，这里打开
            nav.interactivePopGestureRecognizer?.isEnabled = true
            nav.interactivePopGestureRecognizer?.delegate = self
            nav.tabBarItem = UITabBarItem(title: cfg.1,
                                          image: UIImage(systemName: cfg.2),
                                          tag: i)
            if cfg.1 == "我的" {
                nav.tabBarItem.badgeValue = "10"
            }
            stack.append(nav)
        }
        viewControllers = stack
        selectedIndex = 0
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { return AppOrientation.current }
    override var shouldAutorotate: Bool { return true }
}

extension RootTabController: UITabBarControllerDelegate {

    func tabBarController(_ tabBarController: UITabBarController,
                          didSelect viewController: UIViewController) {
        // 再点一次当前 Tab：有二级页面就回根页，否则列表回顶部
        if selectedIndex == previousIndex {
            if let nav = viewController as? UINavigationController, nav.viewControllers.count > 1 {
                nav.popToRootViewController(animated: true)
            } else {
                NotificationCenter.default.post(name: .nnScrollToTop, object: nil)
            }
        } else {
            previousIndex = selectedIndex
        }
    }
}

/// 边缘滑动返回：只在有二级页面时允许
extension RootTabController: UIGestureRecognizerDelegate {

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let navs = viewControllers as? [UINavigationController] else { return true }
        for nav in navs where nav.interactivePopGestureRecognizer === g {
            return nav.viewControllers.count > 1
        }
        return true
    }
}
