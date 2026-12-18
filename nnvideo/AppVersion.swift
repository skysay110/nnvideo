import Foundation

/// 版本号：短版本来自 Info.plist（CI 从 VERSION 文件写入），构建号来自 CI 运行序号
enum AppVersion {

    static var short: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }

    /// 例如 v1.1.0 (34)
    static var display: String { "v\(short) (\(build))" }
}
