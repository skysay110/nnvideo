# 牛牛视频 · 原生 Xcode 工程

用苹果官方工具链（Xcode + Swift + UIKit/WebKit + CommonCrypto）重写的最小可运行 App：
分类浏览、列表、详情、选播放源（默认「牛牛视频 / madou」）、点集播放 HLS。

- Bundle ID：`com.siamsadik.LocalDevVPN.U3FNUCNXZL`（在 `project.yml` 里改一行就能换）
- 最低系统：iOS 14
- 只有 4 个文件：`AppDelegate.swift`、`Bridge.swift`、`Crypto.swift`、`ui.html`

## 一、有 Mac（唯一能做到「苹果官方编译」的方式）

```bash
brew install xcodegen        # 只需装一次
cd nnvideo-xcode
xcodegen generate            # 生成 nnvideo.xcodeproj
open nnvideo.xcodeproj
```

然后在 Xcode 里：

1. 左侧点项目 `nnvideo` → TARGETS `nnvideo` → **Signing & Capabilities**：
   - 勾选 `Automatically manage signing`
   - Team 选你自己的 Apple ID（免费的也行，个人签 7 天有效；有开发者账号更久）
   - 如果 Bundle Identifier 报冲突，就改成 `com.你的名字.nniu`
2. 手机用数据线连上 Mac，Xcode 顶部设备选你的 iPhone → 按 **⌘R**
3. 手机上第一次运行会提示「不受信任的开发者」，去 **设置 → 通用 → VPN与设备管理** 里信任一下

命令行版本（同样官方）：

```bash
xcodebuild -project nnvideo.xcodeproj -scheme nnvideo \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/nnvideo.xcarchive archive
xcodebuild -exportArchive -archivePath build/nnvideo.xcarchive \
  -exportPath build/ipa -exportOptionsPlist Export.plist
```

## 二、不想装 xcodegen（纯手工，5 步）

1. Xcode → File → New → Project → **App**，名字 `nnvideo`，Interface 选 **Storyboard**，Language **Swift**
2. 把本工程 `nnvideo/` 下的 4 个文件拖进 Xcode（勾 Copy items if needed + 加进 target）
3. 删掉 Xcode 自动生成的 `ViewController.swift`、`Main.storyboard`、`Assets.xcassets` 里的 AppIcon 可保留
4. 打开 target 的 Info（或直接用本工程的 `Info.plist` 覆盖），确认有：
   - `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = YES`
   - `UILaunchScreen`（空字典即可，不然会黑边）
5. 同样设置 Team + Bundle ID，⌘R

## 三、没有 Mac 怎么办（推荐：GitHub 免费 Mac 机器编译）

工程里已经带好 `.github/workflows/build.yml`，它会在 GitHub 自己的 macOS 机器上跑真 Xcode 编译，
几分钟后给你一个未签名 IPA，你拿手机上的签签/全能签/Esign 签一次就能装。全程不需要你有苹果电脑。

1. 有 GitHub 账号就登录，没有就注册一个（免费）
2. 网页上 New repository → 名字随便（比如 `nnvideo`）→ 选 **Public**（私有仓库会消耗 Actions 免费额度）→ Create
3. 把本目录里**所有文件连同 `.github` 文件夹**一起拖进上传框（网页 Add file → Upload files），Commit
   - 注意：`project.yml`、`nnvideo/`、`.github/` 必须都在**仓库根目录**下
4. 点仓库顶部 **Actions** → 左边 `build-ipa` → 等 3～5 分钟变成绿色 ✅
5. 点进这次运行，页面底部 **Artifacts** 下载 `nnvideo-unsigned-ipa.zip`，解压得到 `nnvideo-unsigned.ipa`
6. 把 IPA 传到手机（AirDrop / 微信文件传输 / 网盘都行），用签签或 Esign 选你的证书签一次 → 安装

这个 IPA 是 Xcode 官方编译出来的真包，签名工具能正常识别，不会再出现之前那种“签了也秒退、连日志都没有”的情况。

### 备选：租一台云 Mac（有图形界面，最直观）

MacinCloud、MacStadium 之类按小时计费（约 ¥10～20/小时），远程桌面进去后按第一段步骤操作即可。
云 Mac 连不上你手里的 iPhone，所以最终还是导出未签名 IPA 回手机自签，和上面第 5、6 步一样。

### 不推荐：继续让我这边生成 IPA 盲试

没有 Mac 就没有官方编译，手搓二进制那套已经证明会撞系统加载器，而且每次闪退都拿不到日志，属于纯盲试。

## 四、出问题怎么看

- App 内 **双击屏幕** 会弹出底部日志面板（显示分类/列表/解析各步的错误）
- 「文件」App → 我的 iPhone → 牛牛视频 → `nn.log`（原生侧启动与网络日志）
- 真闪退看崩溃日志：设置 → 隐私与安全性 → 分析与改进 → 分析数据 → 找 `nnvideo-2026-...` 开头的那条，整段发我

## 五、播放源说明

吃瓜分类默认选 `madou`（界面显示「牛牛视频」），没有 madou 的条目退回 `prio` 最小的那个源；详情页顶部有下拉框可手动换源。
注意：`madou` 的解析服务器在部分网络（如天津家宽）TCP 直连不通，这种情况会提示「这个源暂时播不了」，换 `thzy` 等源即可。
