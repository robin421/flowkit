<p align="center"><img src="docs/icon.png" width="128" alt="Flowkit"></p>

<h1 align="center">Flowkit</h1>

<p align="center">原生 macOS / iOS / Android 的 HTTP(S) 抓包与改包工具。SwiftUI + SwiftNIO，Android 端 Kotlin + Jetpack Compose，开源免费。<br>
A native macOS, iOS & Android HTTP(S) debugging proxy: capture, inspect, rewrite, mock and replay.</p>

## 功能

**抓包**
- HTTPS 中间人解密（本机生成根证书，一键安装信任）、一键接管系统代理，退出时自动还原
- 按域名分组的侧边栏、类型快速过滤（JSON/XHR、文档、JS、CSS、图片、媒体、字体、WS）、可排序列、多选、收藏和颜色标记
- 请求/响应详情：头部、URL 参数、Cookie、表单表格，JSON 树 / 高亮文本 / Hex / 图片预览，正文内搜索（⌘F）
- 耗时分段（连接 / 等待 / 下载）、改写前后对比
- 保存 `.flowkit` 会话、导入/导出 HAR，拖拽打开
- 手机抓包：Mac 上显示配对二维码，Android 版 Flowkit 扫码后自动把手机流量交给 Mac 抓取（本地 VPN 只设置系统代理，不转发数据），并引导安装证书；iOS 扫码配对后手动设置代理即可，不用再填密码。iOS / Android 客户端都能实时查看

**改包**
- 重写规则：请求/响应头、URL 参数、状态码、整段替换正文、文本或正则查找替换（自动处理 gzip/br），可按状态码过滤，支持正则匹配
- Map Local：用本地文件或内联内容当响应，不连服务器（右键一条请求即可生成）
- Map Remote：把请求转发到其他主机/端口/路径
- 断点：请求和响应都能暂停、编辑头部/正文/状态码后放行或丢弃
- API 调试器：表格化编辑参数和头部，可经过 Flowkit 让规则生效
- 复制为 cURL、fetch、Python requests、Swift URLSession、HTTPie

## 下载

到 [Releases](../../releases) 下载 `Flowkit-x.y.z.dmg`。应用未经 Apple 公证，首次打开请在「应用程序」里右键 Flowkit → 打开。

需要 macOS 14 或更新版本。

### App Store 版与 DMG 版的区别

iOS 版和 Mac App Store 版在 App Store 上的名称是「Flowkit - HTTPS 抓包助手」。Mac App Store 版运行在 App 沙盒里，所以：

| 功能 | DMG 版 | Mac App Store 版 |
| --- | --- | --- |
| 系统代理 | 一键接管，退出时自动还原 | 按引导在「系统设置 → 网络」里手动设置；Flowkit 实时检测是否已生效，退出前若代理仍指向 Flowkit 会提醒关闭 |
| 信任根证书 | 一键信任 | 先尝试一键信任；不行时引导在「钥匙串访问」里设为「始终信任」 |
| AI 规则助手与 MCP 接入 | 有（侧边栏「AI 规则助手」） | 没有（沙盒不能运行外部助手程序），侧边栏不显示这一项 |
| 抓包、改包、断点、手机抓包等其他功能 | 有 | 有 |

隐私政策：<https://sites.google.com/view/flowkit-privacy-policy>

## 从源码构建

```bash
brew install xcodegen
xcodegen generate
open Flowkit.xcodeproj        # 运行 FlowkitMac 或 FlowkitIOS
cd Packages/FlowCore && swift test
```

不接入网络查看界面：`open Flowkit.app --args -FlowkitDemo`（离线示例数据，不启动代理、不改系统设置）。

Android 查看端（需要 JDK 17+ 和 Android SDK 35）：

```bash
cd Apps/FlowkitAndroid
./gradlew testDebugUnitTest assembleDebug     # APK 在 app/build/outputs/apk/debug/
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n dev.flowkit.android/.MainActivity --ez demo true   # 离线示例数据
```

## 目录

| 路径 | 内容 |
| --- | --- |
| `Packages/FlowCore` | 代理核心：MITM、规则引擎、Map Local/Remote、HAR、代码导出、会话 |
| `Apps/FlowkitMac` | macOS 应用（`FlowkitMac` 目标出 DMG 版，`FlowkitMacStore` 目标出 App Store 沙盒版，两者共用源码，用 `APP_STORE` 编译条件区分） |
| `Apps/FlowkitIOS` | iOS 查看端 |
| `Apps/FlowkitAndroid` | Android 查看端（Kotlin + Compose，功能与 iOS 端一致） |

## 限制

- 目前只解密 HTTP/1.1；HTTP/2、HTTP/3 暂不支持
- 做了证书固定（Pinning）的 App 无法解密，可加入「不解密」列表只转发
- Android 自动抓包需要 Android 10 以上，只覆盖遵守系统代理的 App（浏览器、WebView、OkHttp 等）；Android 9 及更早需手动设置 Wi-Fi 代理
- Android 7 起 App 默认不信任用户安装的 CA，手动装的证书主要对浏览器和调试版 App 生效；Android 查看端暂不能预览 brotli 压缩的正文

## 安全提示

根证书和私钥只保存在本机 `~/Library/Application Support/Flowkit/CA`。不需要时请在钥匙串中删除 Flowkit CA。只在你有权调试的设备和流量上使用。

## License

[MIT](LICENSE)
