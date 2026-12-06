# 云间 CloudMusic

面向 iPhone 和 iPad 的原生网易云音乐客户端，使用 SwiftUI、AVFoundation 和 SF Symbols。最低系统版本为 iOS / iPadOS 18.0。应用名称和图标为首版暂定设计。

## 已实现

- iPhone 底部导航，iPad 宽窗口侧边栏，窄分屏自动切换为紧凑布局。
- 网易云推荐歌单、歌单歌曲、分页歌曲搜索。
- 首次打开直接连接网易云。扫码登录、短信验证码登录，钥匙串按连接方式隔离凭证。
- 登录后读取用户歌单、喜欢列表，支持喜欢和取消喜欢歌曲。
- AVPlayer 在线播放、暂停、切歌、进度拖动、随机、单曲或列表循环。
- 音频后台播放配置、锁屏媒体信息与控制、AirPlay、系统音量。
- LRC 时间轴滚动歌词，点击歌词跳转，兼容重复时间戳和 offset。
- 小播放器和全屏共享封面，顶部手柄可以向下拖动收起。歌词与队列在同一播放页内切换，iPad 宽屏可并排查看。支持系统“减弱动态效果”设置。

账号与连接设置中可切换到播放器预览。预览包含本地示例歌单、封面、歌词和进度条。实际可播放歌曲与音质由网易云账号权益、版权和接口响应决定。

## 打开 iOS 工程

直接用 Xcode 打开 `CloudMusic.xcodeproj`。已包含生成的工程，无需安装 XcodeGen。

1. 在 Signing & Capabilities 中选择自己的 Apple 开发团队，并修改 Bundle Identifier 为自己可签名的标识。
2. 选择 iPhone 或 iPad 模拟器即可运行。真机运行需要 Apple 签名与设备授权。
3. 打开应用右上角的账号按钮，扫码或使用短信验证码登录，以同步个人歌单并播放账号允许访问的歌曲。

新版默认使用内置的 Swift 网络层。升级时会沿用之前保存的服务地址。在“账号与连接 → 音乐来源”选“使用网易云直连”即可切换，直连会单独登录。需要自建服务时，在同一设置页展开“自定义 API 服务”。

可以用另一台设备上的网易云 App 扫码。同设备可以截图，在网易云「扫一扫」中从相册选取并确认，再切回云间。也可以选择短信验证码登录。网易云要求滑块或安全验证时，应用会显示接口错误，需改用可用的登录方式或稍后重试。

## 可选的自建 API 服务

需要 Node.js 22 或更新版本。

```sh
cd Server
npm ci --ignore-scripts
npm start
```

默认监听 `127.0.0.1:3000`，同一台 Mac 上的 iOS 模拟器填写 `http://127.0.0.1:3000`。

要让同一局域网的真机连接，在 macOS / Linux 上运行以下命令，然后在 App 中填写这台电脑的局域网地址，例如 `http://192.168.1.20:3000`。

```sh
HOST=0.0.0.0 npm start
```

Windows PowerShell 中可用以下命令启动局域网服务。

```powershell
$env:HOST = "0.0.0.0"
npm start
```

外网使用需要自行部署带 HTTPS 的 API。App 仅接受 HTTPS 公网地址或 HTTP 本机／私有 IPv4／`.local` 地址。API 也可放在 URL 的子路径。凭证通过 POST 请求体传递，使用自己部署或信任的 API 服务。

配套服务固定使用 `@neteasecloudmusicapienhanced/api` 4.41.1，锁文件包含依赖版本。`basic-ftp` 覆盖为修复安全问题的 6.2.6。服务仅开放客户端使用的接口。音频来自网易云返回的播放地址。

## 验证

```sh
xcodebuild -project CloudMusic.xcodeproj -scheme CloudMusic \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

swiftc CloudMusic/Models/MusicModels.swift CloudMusic/Services/NetEaseSDK/*.swift \
  CloudMusic/Services/APIClient.swift CloudMusic/Services/NativeNetEase.swift \
  Checks/CoreChecks.swift -o build/CoreChecks
build/CoreChecks
```

运行 `build/CoreChecks --live --qr` 验证直连的推荐、搜索、歌单、歌词及二维码等待状态。`--stream <歌曲 ID>` 检查游客可访问歌曲的 AVFoundation 加载。启动自建 API 后，可以用 `--gateway` 切换为检查本机服务。

最低部署目标为 18.0。使用 Xcode 26.6 编译了模拟器和真机目标，并已在 iPhone 16 和 iPad Air 11 英寸的 iOS / iPadOS 18.0 模拟器上安装并启动。真实账号授权、真机分屏交互和后台播放需要进一步设备验证。

## 图片来源

界面预览图片来自 Unsplash，随项目附带用于展示界面。连接服务后的封面来自网易云接口。

- https://images.unsplash.com/photo-1475924156734-496f6cac6ec1
- https://images.unsplash.com/photo-1472120435266-53107fd0c44a
- https://images.unsplash.com/photo-1448375240586-882707db888b
- https://images.unsplash.com/photo-1519608487953-e999c86e7455
- https://images.unsplash.com/photo-1441974231531-c6227db76b6e
- https://images.unsplash.com/photo-1490750967868-88aa4486c946

## 依赖

- [NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced)，MIT，独立运行的配套 Node.js 服务。
- 内置网络层基于 [NeteaseCloudMusicAPI-Swift](https://github.com/Lincb522/NeteaseCloudMusicAPI-Swift/tree/8626b8fe628144e051dd9e07180850d253c808f2) 的 MIT 源码，仅嵌入请求、会话与协议加密部分。iOS App 使用 Apple 系统框架。

## Android

`Android/` 是 Jetpack Compose 写的安卓版云间，直接连接网易云（不需要自建服务）。支持 Android 13 及以上，液态玻璃使用 [Kyant0/AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)（Apache 2.0）。

```sh
cd Android
./gradlew assembleRelease   # 生成 app/build/outputs/apk/release/app-release.apk
./gradlew testDebugUnitTest # 歌词解析和游客接口检查（需要网络）
```

发布版暂用调试密钥签名，可直接安装；上架应用商店前需要换成自己的签名。
