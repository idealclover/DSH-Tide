# 潮信使用与构建指南

[返回首页](../README.md) · [工作原理](architecture.md) · [验证记录](verification.md)

## 从哪里开始

| 你手上有什么 | 下一步 |
| --- | --- |
| 已经装好潮信 | 打开应用，点[离线体验](screens/ios-welcome.png)试用，或直接[连接电脑](#连接电脑)。 |
| `dsh-tide-plugin.zip` 完整插件包 | 解压后在 DSH 添加插件。可以从管理页下载 Android ARM64 安装包，也可以从解压目录的 `downloads/` 取出 APK。 |
| Git 仓库或源码 ZIP | 在 DSH 添加源码中的 [plugin/](../plugin/) 目录。客户端需要[从源码运行](#从源码运行)或自行构建。 |

仓库忽略了 `dist/` 和插件目录中的下载产物。直接从 Git 安装管理插件时，下载按钮可能不可用，配对和会话功能不需要这些安装包。

## 连接电脑

### 1. 安装管理插件

在电脑上的 **DSH → 插件 → 添加插件** 选择包含 [package.json](../plugin/package.json) 和 [cordis.patch.yml](../plugin/cordis.patch.yml) 的目录，启用「潮信 · DSH-Tide」。

管理页会检查以下插件。确认软件源和版本后再安装。

| 插件 | 用途 |
| --- | --- |
| [DSH Remote](https://github.com/liguobao/ds-harness-remote)（`ds-harness-remote`） | 负责手机与电脑连接。启用后打开主机模式。 |
| [DSH Together](https://github.com/shkzhang/dsh-together)（`dsh-harness-together`） | 可选。要从 DSH 调用 Codex、Antigravity CLI 等助手，先在电脑上安装、登录相应 CLI，并在 Together 中启用。 |

安装或升级后，按 DSH 提示重启。确认电脑在线、Remote 主机模式已开启。已验证的组合见[版本与测试记录](verification.md)。

### 2. 确认手机读取权限

在潮信管理页的 **会话、模型与附件** 区域，首次使用点「允许手机读取」。如果之前只开放了会话和模型，升级后可点「允许读取附件」。检查状态不会自动扩大授权。

| 潮信插件接口 | 已通过 Remote 连接的设备可以读取什么 |
| --- | --- |
| `tideMobile/page` | 有权查看的会话摘要、可用助手、未读数量、置顶摘要和可用的模型收藏。 |
| `tideMobile/models` | 选定外部助手的可用模型。 |
| `tideMobile/attachment` | 可访问会话中用户上传的普通文件。主机按原消息和附件引用核对，手机不能通过该接口指定任意电脑文件路径。 |

「撤销全部授权」会撤销潮信的这组权限，手机刷新后将无法加载会话列表。手动管理过权限时，请到 Remote 的插件权限里核对 `dsh-tide`。Remote 自身的消息、图片和工作区文件等权限由电脑另外管理。

### 3. 用手机配对

1. 在电脑的 **DSH Remote → DSH Go** 配对页生成二维码。
2. 打开潮信，点「扫描配对码」。已有二维码截图时选「从相册导入」，也可以粘贴完整配对链接。
3. 核对服务器地址、电脑名称和设备指纹。确认一致后，将手机显示的八位验证码输入电脑。不要转发配对链接或验证码。

也可以在欢迎页选择「使用 Remote 账号登录」，填写与电脑相同的服务器地址，登录同一账号后选择电脑。连接后，首页左上角显示当前链路。点「潮信」可查看设备名称、重新检查连接、切换电脑或退出账号。

## 日常使用

### 首页和会话

| 想做什么 | 在哪里操作 |
| --- | --- |
| 回答问题 | 点[待回复](readme/answer-day.png)直达对应问题。直接从列表进会话时，问题保持收起。多项请求用卡片右侧序号切换。 |
| 处理审批 | 先看工具和参数。缺少完整参数时，手机不会提供单次批准。部分系统控制权限需要回到电脑确认。 |
| 看助手自己的计划 | 会话右上角 **会话操作 → 查看 AI 计划**，有计划时才显示。 |
| 找回进度 | 「接下来」结合置顶、草稿和近期使用情况给出一条建议。点右侧双箭头换一条。常用组合只会预填助手和工作区，不会主动发送或覆盖草稿。 |
| 筛选与搜索 | 按最近、[未读](screens/android-unread.png)、[进行中](screens/android-running.png)查看。右侧切工作区，横滑选择执行助手。搜索范围包括标题、工作区和助手。 |
| 看更多会话 | [上滑展开列表](screens/android-scrolled.png)，回滑显示输入框。点当前标签回到顶部，下拉刷新。手机每次按页加载。 |
| 置顶或标为未读 | 长按列表项查看[会话信息](screens/android-long-press.png)和可用操作。左滑切换已读状态，详情页菜单也有「标为未读并返回」。 |
| 查看执行过程 | 点[工具调用次数](screens/android-steps.png)原地展开。每批六步，点某一步可查看[命令、工作目录和结果](screens/android-command.png)，原始参数需另行展开。 |

打开会话并读到最新消息后，手机向 DSH 确认阅读进度。翻看历史或切到后台时不会代读新回复。切换工作区不影响待回复和待批准，按执行助手筛选则会缩小请求范围。

### 发起会话或换助手

- **新会话**直接在首页输入。点「沿用电脑」选助手和模型，点文件夹指定工作区。列表切换工作区时会带入新会话目录，发送前可以在底栏另选。首次点击发送才创建会话。
- **已有的 DSH 会话**等当前轮次结束，再点输入框下方的模型名。横滑标签只浏览目录，点具体型号或「默认模型」才应用。切换后草稿保留。若电脑端已经改过选择，手机会暂停发送，供你核对。
- **模型和收藏**来自当前电脑。DeepSeek Harness 提供原生模型，Together 提供外部助手目录。点[收藏](screens/android-favorites.png)跨助手选择，在电脑端增删后刷新。历史记录上的图标不代表该助手现在可用。
- **合并重复会话**在[连接与设置](screens/android-settings.png)中按电脑保存。关闭后可查看已关联的原生副本，独立会话仍由原客户端管理。见[合并规则](architecture.md#为什么列表里只出现一次)。

### 收发附件

点发送键左边的[回形针](readme/attach.png)，从相册选择、拍照或打开系统文件选择器。可以多选、移除，也可以只发附件。图片优先按图片发送，模型明确拒收图片时再改发文件。普通文件优先暂存为会话附件，需要走工作区上传时，手机分段传输文件并把相对路径写进消息。

轻触[文件卡片](screens/android-sent.png)或会话里的本地文件链接预览。图片可以缩放，UTF-8 文本和 Markdown 的应用内预览上限为 512 KiB。Android 支持[逐页查看 PDF](screens/android-pdf.png)，iOS 使用系统快速查看。其他格式可交给设备上可用的应用。普通网页链接点按复制。

点卡片右侧的下载箭头可以直接选位置保存。手机在点开或保存时才接收文件。助手交付的文件读取电脑上的当前版本，原文件移动或删除后可能无法打开。

### 折叠屏与外观

窗口宽度通常达到 640 个逻辑像素时可以[左右分栏](readme/wide-day.png)，实际取决于铰链位置和可用空间。用右上角按钮切换到[全屏](screens/fold-full.png)。折回窄屏时保留当前对话和草稿，再展开恢复之前的布局。

开屏时小鲸会随连接和首次同步等待，就绪后可轻触跳过退场。切回前台不重播，系统开启「减少动态效果」时保留静态反馈。**连接与设置 → 关于潮信** 中有开源许可、作者、支持和致谢链接，点海港图可以切换昼夜。

## 常见问题

**连上了，为什么看不到会话？**

先检查 Remote 主机模式和潮信读取权限。升级插件后重启 DSH，在手机点「重新检查」或下拉刷新。仍然为空时，清除搜索词，切回「最近」「全部工作区」和「全部」助手。

**为什么有些助手不在选择面板？**

先确认电脑上的 CLI 已安装、已登录，并在 Together 启用。潮信只列出已检测到、已注册且配置允许的助手。电脑上的服务还未就绪时，可以在选择面板刷新目录。

**从其他 App 切回来，刚才那条消息发出去了吗？**

短暂断线时保留已有列表和草稿，潮信会主动检查连接。若没有收到发送确认，先查看原会话有没有这条消息，再决定是否重发。退出、切换电脑或进程结束后，未发送的草稿不会恢复。目前没有后台常驻服务或系统推送。

**一定要在同一个局域网吗？**

Remote 根据网络环境协商线路。局域网直连、P2P 直连和 TURN 中继使用 WebRTC 数据通道，Relay 中继使用 WebSocket。首页左上角和连接设置显示实际链路。电脑需要运行 DSH，保持联网并避免休眠。

## 从源码运行

工程使用 Flutter。开发环境记录为 Flutter 3.35.8 系列、Dart 3.9.2、JDK 17、Android SDK 36、Xcode 27.2、Node.js 24。依赖版本见 [pubspec.lock](../app/pubspec.lock)。以下命令从仓库根目录执行。

```sh
cd app
flutter pub get
dart analyze
flutter test
flutter run
```

启动后可以直接进离线体验。要连接自己的电脑，按[连接电脑](#连接电脑)配置主机。手机端不需要安装 DSH、Node.js 或 Agent CLI。

### Android 和完整插件包

回到仓库根目录，准备好 Android 构建环境、Node.js 和 Python 3。

```sh
./tools/signing.sh
(cd app && TIDE_ARM64_ONLY=1 flutter build apk --release --target-platform android-arm64 --split-per-abi)
node --test tools/plugin.test.mjs
python3 tools/package.py
TIDE_DISTRIBUTION=1 node --test tools/plugin.test.mjs
```

[签名脚本](../tools/signing.sh)首次运行会在仓库根目录的 `.signing/` 创建本机签名密钥。请私下备份，不要提交。自己签名的 APK 若与已有安装签名不同，就不能直接覆盖安装。

[打包脚本](../tools/package.py)把 Android ARM64 APK 和配套源码放进 `plugin/downloads/`，并在 `dist/` 生成完整管理插件 `dsh-tide-plugin.zip`。源码包排除签名和递归下载文件。电脑端通过 DSH 现有的认证服务提供两个固定下载地址，不另开端口。

### iOS

真机目标为 iOS 15.5 及以上。准备 macOS、Flutter、CocoaPods 和 Xcode，在仓库根目录运行以下命令。

```sh
cd app
flutter pub get
(cd ios && pod install)
open ios/Runner.xcworkspace
```

在 [Runner.xcworkspace](../app/ios/Runner.xcworkspace/) 的 Signing & Capabilities 中选择自己的开发团队和可用的 Bundle Identifier，再运行到 iPhone。未签名真机包不能直接安装。模拟器测试可使用配对链接或账号登录。

已有 Apple Silicon 模拟器包时，解压后在包含 `Runner.app` 的目录里执行以下命令，目标模拟器需处于启动状态。

```sh
xcrun simctl install booted Runner.app
xcrun simctl launch booted cn.idealclover.kite
```

### 图标与测试

[应用图标](branding/tide.png)和 [SVG 标识](branding/tide.svg)由 [icons.swift](../tools/icons.swift) 生成。在 macOS 上从仓库根目录运行 `swift tools/icons.swift` 同步各端资源，运行 `swift tools/icons.swift --check` 检查一致性。

[设计系统](../DESIGN.md) · [测试方法和已知限制](verification.md) · [协议来源与许可](../packages/NOTICE.md)
