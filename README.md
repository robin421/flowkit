<p align="center"><img src="docs/icon.png" width="128" alt="Flowkit"></p>

<h1 align="center">Flowkit</h1>

<p align="center">原生 macOS / iOS 的 HTTP(S) 抓包与改包工具。SwiftUI + SwiftNIO，开源免费。<br>
A native macOS & iOS HTTP(S) debugging proxy: capture, inspect, rewrite, mock and replay.</p>

## 功能

**抓包**
- HTTPS 中间人解密（本机生成根证书，一键安装信任）、一键接管系统代理，退出时自动还原
- 按域名分组的侧边栏、类型快速过滤（JSON/XHR、文档、JS、CSS、图片、媒体、字体、WS）、可排序列、多选、收藏和颜色标记
- 请求/响应详情：头部、URL 参数、Cookie、表单表格，JSON 树 / 高亮文本 / Hex / 图片预览，正文内搜索（⌘F）
- 耗时分段（连接 / 等待 / 下载）、改写前后对比
- 保存 `.flowkit` 会话、导入/导出 HAR，拖拽打开
- 手机抓包：局域网代理 + 密码、扫码安装证书、iOS 客户端实时查看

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

## 从源码构建

```bash
brew install xcodegen
xcodegen generate
open Flowkit.xcodeproj        # 运行 FlowkitMac 或 FlowkitIOS
cd Packages/FlowCore && swift test
```

不接入网络查看界面：`open Flowkit.app --args -FlowkitDemo`（离线示例数据，不启动代理、不改系统设置）。

## 目录

| 路径 | 内容 |
| --- | --- |
| `Packages/FlowCore` | 代理核心：MITM、规则引擎、Map Local/Remote、HAR、代码导出、会话 |
| `Apps/FlowkitMac` | macOS 应用 |
| `Apps/FlowkitIOS` | iOS 查看端 |

## 限制

- 目前只解密 HTTP/1.1；HTTP/2、HTTP/3 暂不支持
- 做了证书固定（Pinning）的 App 无法解密，可加入「不解密」列表只转发

## 安全提示

根证书和私钥只保存在本机 `~/Library/Application Support/Flowkit/CA`。不需要时请在钥匙串中删除 Flowkit CA。只在你有权调试的设备和流量上使用。

## License

[MIT](LICENSE)
