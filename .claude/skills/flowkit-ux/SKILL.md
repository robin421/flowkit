---
name: flowkit-ux
description: Flowkit 的 UI/UX 与交互规范（Mac · iOS · Android 三端）。在修改任一端界面、新增按钮/菜单/手势/弹窗/状态提示、改文案、做新功能的交互设计，或检查三端一致性与可用性时使用。包含功能可见性、反馈、一致性、防错、用户控制等底层交互原则，以及三端动作对照表。视觉 token 以 .stitch/DESIGN.md 为准，通用 UI 知识用 ui-ux-pro-max 补充。
---

# Flowkit UX

Flowkit 是一个产品、三个客户端。用户在 Mac 上学会的东西，拿起手机时应该还成立。这个 skill 规定**交互**层面怎么做；**视觉**（颜色、圆角、徽标、字体）以 `.stitch/DESIGN.md` 第 7 节为准，不在这里重复。

## 何时读什么

| 任务 | 读 |
|---|---|
| 任何界面改动 | 本文件 §1 原则 + §3 检查清单 |
| 新增/修改一个用户动作（按钮、菜单项、手势、快捷键） | `references/interaction-parity.md`，改完同步更新它 |
| 颜色、徽标、筛选顺序、圆角 | `.stitch/DESIGN.md` §7 |
| 某个具体的通用 UI 问题（表单、焦点、动效、无障碍） | ui-ux-pro-max：`python3 ~/.claude/skills/ui-ux-pro-max/scripts/search.py "<2-5 个词>" --stack swiftui`（或 `jetpack-compose`、`--domain ux`） |

各端代码位置：Mac `Apps/FlowkitMac`（参考实现），iOS `Apps/FlowkitIOS`，Android `Apps/FlowkitAndroid/app/src/main/java/dev/flowkit/android/ui`。

## §1 底层交互原则

每条原则后面是它在 Flowkit 里的具体要求。拿不准时，以 Mac 端现有做法为准。

### 1. 功能可见性（Visibility & Discoverability）
用户看不见的功能等于不存在。
- **系统状态始终在屏**：是否在抓包、系统代理、证书是否信任、手机是否连上，各端都有固定的状态位置：Mac 顶栏，iOS `ProxyStatusStrip`，Android `CaptureCard`。新的全局状态放进这些位置，不要藏到设置或二级页。
- **隐藏操作必须有可见入口**：滑动、长按、右键、快捷键都只是快捷方式。同一个动作必须还能在一个看得见的菜单或按钮里找到（例如收藏：滑动 + 长按菜单 + 详情页菜单）。
- **Mac 快捷键必须出现在菜单栏**（`CommandMenu`）里，只绑在视图上的快捷键用户发现不了。
- **图标说的就是它做的（Signifier）**：分享图标只用于打开系统分享；打开一组操作的入口用“更多”图标（`ellipsis.circle` / `MoreVert`）。
- **不可用时显示为禁用，而不是消失**：保持布局稳定，并让用户知道条件（例如 Mac 菜单里“重放所选”在未选中时为灰）。只有在该平台永远不适用时才隐藏（例如 QX 导入只在 iOS 有）。
- **空状态要告诉下一步**：说明为什么是空的、该做什么（“在手机上打开网页或 App……”），筛选导致的空要提示“换个分类或清除搜索”。

### 2. 反馈（Feedback）
每一次操作都要有回应。
- 100ms 内给出可感知的反馈（按下态、选中态、触感）。
- 超过约 1 秒的操作：按钮禁用 + 进度指示 + 进行时文案（“正在配对 Mac…”“正在连接…”“检测中…”），三端用同一套措辞。
- 失败要在触发位置附近说明原因和出路（行内错误条），不要只弹一个“失败”。
- **复制必须确认**，并且每端只走一个复制方法：Mac 用 `AppModel.copy(_:note:)`（状态栏消息），iOS 用 `IOSModel.copy(_:note:)`（触感 + 底部提示 + 读屏播报），Android 用 `copyText()`（13+ 用系统剪贴板提示，更早版本用 Toast）。不要在视图里直接写剪贴板。
- 状态要基于**实测**，不能靠假设：例如 `captureVerified` / `proxyProbe` 确认流量真的经过 Mac 后才显示绿色。

### 3. 一致性（Consistency）
- **内部一致**：同一个动作在三端用同一个名字、同一个图标语义、同一个颜色、在菜单里处于同一个相对位置。词表和顺序见 `references/interaction-parity.md`。
- **外部一致**：遵守各平台习惯。Mac 用右键菜单、菜单栏和快捷键；iOS 用 `contextMenu`、左滑操作、sheet 右上角“完成”；Android 用长按菜单、系统返回键、TopAppBar 溢出菜单。内部一致和平台习惯冲突时，**动作和文案保持一致，触发方式跟平台走**。
- **菜单顺序**：复制类 → 导出/分享 → 状态切换（收藏、标记）→ 分隔线 → 破坏性操作（红色、`role: .destructive`、放最后）。
- **默认行为一致**：例如详情页有响应正文时默认打开“响应”，否则打开“概览”，三端相同。

### 4. 约束与防错（Constraints & Error Prevention）
- 在输入阶段就约束：端口用数字键盘、主机名关掉自动大写和纠错、未填完不能提交。
- 校验错误显示在对应字段旁，提交失败后保留用户输入。
- **会丢掉用户投入的数据的操作**必须先确认（抓到的流量无法重新获取）。具体规则：清空或删除记录时，**只要会连带丢掉收藏或颜色标记就确认**，否则直接执行，保持 ⌘K 的效率；**规则是用户亲手写的，删除总是确认**。确认框写明会丢掉什么、有多少条，以及影响范围（例如“Mac 上的记录不受影响”）。实现入口见 `references/interaction-parity.md` §7。
- 破坏性按钮不能放在高频按钮旁边或主按钮位置。

### 5. 用户控制与可逆（User Control & Freedom）
- 每个正向操作旁边都有反向操作：开始/停止抓包、收藏/取消收藏、打开/关闭系统代理、连接/断开。
- 所有 sheet 和弹窗都能取消。Android 返回键先关闭详情、再退出页面，绝不能把用户困住。
- 改了系统设置的功能（系统代理）退出时自动还原，并在界面上说明会还原。

### 6. 映射（Mapping）
- 控件放在它影响的东西旁边：证书的操作放在证书卡片里，代理的操作放在代理卡片里。
- 步骤顺序与真实流程一致：配对 → Wi‑Fi 代理 → 证书。引导、状态条、配置页都按这个顺序。
- 开关和状态点反映的是真实状态，不是上次点击的结果。

### 7. 识别而非回忆（Recognition over Recall）
- 用户需要填写到别处的值（服务器地址、端口、证书地址）直接显示出来并配复制按钮，不让用户记。
- 当前生效的筛选要看得出来（筛选图标变实心、标签处于选中态）。
- 设置路径写全（“设置 → 无线局域网 → 当前 Wi‑Fi ⓘ → 配置代理”）。

### 8. 渐进披露与专注（Progressive Disclosure）
- 主路径只放一个主按钮（扫码配对），手动输入默认收起。
- 引导每一步只讲一个概念，不把多个复杂面板塞进同一个弹窗（见 DESIGN.md §6）。
- 高级动作（断点、Map Remote、API 调试器）留在 Mac 的右键菜单和菜单栏里；手机端是查看端，只保留查看、复制、收藏、导出。

### 9. 无障碍底线
- 只有图标的按钮必须有读屏名称（SwiftUI 用 `.accessibilityLabel`，Compose 用 `contentDescription`）。
- 点击区域 iOS 至少 44pt，Android 至少 48dp；视觉可以小，点击区域不能小。
- 选中态要暴露给读屏（`.isSelected` / `selected =`），列表行合并朗读。
- 状态不能只靠颜色表达：状态码文字始终和颜色一起出现。
- 文字字号尽量用系统文字样式，以支持动态字体。

## §2 工作流程

1. **确定影响范围**：一端的用户可见改动，默认要检查另外两端。手机端是查看端，Mac 专属的编辑能力不要求同步，但共有的动作必须一致。
2. **查对照表**：在 `references/interaction-parity.md` 找到这个动作。已有就照着做；没有就先在表里加一行，再写代码。
3. **按 §1 原则设计**，具体实现问题再查 ui-ux-pro-max。
4. **实现**：颜色、徽标、状态色只用 token（Mac `FlowColors`/`StatusMark`，iOS `IOSColors`/`IOSStatus`/`IOSFlowBadges`，Android `StatusColors`/`statusColor`/`FlowBadges`），不要在页面里写死颜色。
5. **验证**：只编译和跑测试，不动系统代理、局域网或钥匙串。
   - Mac/iOS：`xcodebuild -project Flowkit.xcodeproj -scheme FlowkitMac build`（iOS 加 `-scheme FlowkitIOS -sdk iphonesimulator`）
   - Android：`cd Apps/FlowkitAndroid && ./gradlew compileDebugKotlin testDebugUnitTest`
   - 看界面：Mac `--args -FlowkitDemo`，Android `--ez demo true`（离线示例数据）
6. **同步文档**：新增或修改动作就更新对照表；新的视觉规则写进 DESIGN.md §7。

## §3 提交前检查清单

- [ ] 新功能在三端都有可见入口（或者明确是某一端独有，并已写进对照表）
- [ ] 所有手势、长按、右键、快捷键操作都有可见的等价入口
- [ ] 每个操作都有反馈；耗时操作有进度提示和进行时文案；复制有确认
- [ ] 文案、图标、颜色、菜单顺序与对照表一致
- [ ] 破坏性操作是红色、放在最后，并且有确认或撤销
- [ ] 每个正向操作都有反向操作，弹窗可取消，返回键行为正确
- [ ] 只有图标的控件有读屏名称；点击区域达标；选中态可被读出
- [ ] 浅色和深色模式都检查过，没有写死的颜色
- [ ] 三端都编译通过，相关测试通过
