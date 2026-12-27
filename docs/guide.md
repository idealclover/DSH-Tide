# 潮信使用与构建指南

[返回首页](../README.md) · [连接电脑](#连接电脑) · [日常使用](#日常使用) · [常见问题](#常见问题) · [从源码运行](#从源码运行)

## 安装潮信

从[快速上手](../README.md#快速上手)下载电脑端插件和手机安装包。正式版发布前可[从源码运行](#从源码运行)。

- **Android**：安装 ARM64 APK。完整插件包的 `downloads/` 目录里也有一份。
- **iPhone**：未签名包不能直接安装。可在 Mac 上用 Xcode [从源码签名并运行](#ios)。
- **只想试用**：打开潮信，点欢迎页右上角的[「离线体验」](screens/ios-welcome.png)，无需登录或连接电脑。

## 连接电脑

### 1. 安装电脑端插件

在电脑上打开 **DSH → 插件 → 添加插件**，选择解压后的 `dsh-tide` 目录。如果从源码安装，选择仓库里的 [plugin/](../plugin/)。目录中应有 [package.json](../plugin/package.json) 和 [cordis.patch.yml](../plugin/cordis.patch.yml)。

启用「潮信 · DSH-Tide」，在管理页核对来源和版本，安装所需插件：

- **必需**：[DSH Remote](https://github.com/liguobao/ds-harness-remote)（`ds-harness-remote`）。启用后按提示重启 DSH，在 Remote 中开启主机模式。
- **可选**：[DSH Together](https://github.com/shkzhang/dsh-together)（`dsh-harness-together`）。要用 Codex、Antigravity CLI 等外部 Agent，先在电脑上安装并登录相应的命令行工具，再在 Together 中启用。

### 2. 确认手机读取权限

在潮信管理页的「会话、模型与附件」下点「允许手机读取」。授权范围包括**所有已连接的 Remote 设备**，不只当前手机。

| 只读接口 | 允许读取的内容 |
| --- | --- |
| `tideMobile/page` | 可见会话的摘要、未读数、置顶、可用 Agent 和模型收藏。 |
| `tideMobile/models` | 所选外部 Agent 的可用模型。 |
| `tideMobile/attachment` | 用户在可见会话中上传的普通文件。电脑核对原消息和附件引用，不接受任意文件路径。 |

已授权前两项的用户需另点「允许读取附件」。检查状态不会自动增加权限。点「撤销全部授权」会关闭这三项，手机刷新后将无法加载列表。若曾手动配置，请在 Remote 的插件权限中核对 `dsh-tide`。

Remote 单独管理消息收发、图片和工作区文件的权限。

### 3. 配对手机

1. 在电脑的 **DSH Remote → DSH Go** 页面生成二维码。
2. 打开潮信，点「扫描配对码」。也可点「从相册导入」或「粘贴链接」。
3. 核对服务器地址、电脑名称和设备指纹，再把手机显示的八位验证码填回电脑。不要转发配对链接或验证码。

不方便扫码时，点「使用 Remote 账号登录」。使用与电脑相同的服务器地址和账号，登录后选择这台电脑。

连接后，点首页左上角的「潮信」打开[连接与设置](screens/android-settings.png)，可查看连接方式、切换电脑或退出账号。

## 日常使用

### 找会话、回消息

| 操作 | 方法 |
| --- | --- |
| 回答问题 | 点首页[「待回复」](readme/answer-day.png)直接打开问题。同一会话有多个问题时，点卡片右侧的序号切换。 |
| 处理审批 | 点「待批准」，核对工具和参数。看不到完整参数时，手机不提供「仅允许这一次」。部分系统控制权限须在电脑上确认。 |
| 筛选会话 | 切换「最近」、[「未读」](screens/android-unread.png)或[「进行中」](screens/android-running.png)。右侧选工作区，横滑选 Agent。搜索匹配标题、工作区和 Agent。 |
| 浏览列表 | [上滑展开](screens/android-scrolled.png)，滑到底部附近自动加载下一页。点当前标签回到顶部，下拉刷新。 |
| 置顶或标为未读 | 长按会话查看[详情和操作](screens/android-long-press.png)，左滑切换已读状态。会话内也可选「标为未读并返回」。 |
| 查看执行过程 | 点[工具调用次数](screens/android-steps.png)展开，每次显示六步。点某一步看[命令、工作目录和结果](screens/android-command.png)。有 AI 计划时，在「会话操作 → 查看 AI 计划」中查看。 |

「待回复」和「待批准」跨工作区显示，只按 Agent 筛选。读到最新消息后，已读状态同步到电脑。翻看历史或切到后台时，新回复仍保留未读。

「接下来」根据置顶、草稿和近期活动推荐会话或常用组合。点双箭头换一条。选择常用组合只会填入工作区和 Agent，不会发送消息或覆盖草稿。

### 新建会话与切换 Agent

- **新建**：在首页底部输入，点文件夹选工作区，点「沿用电脑」选 Agent 和模型。工作区默认跟随列表筛选，发送前可以另选。首次发送时才创建会话。
- **续聊**：等本轮结束，点输入框下方的模型名。切换标签只浏览模型列表，点具体型号或「默认模型」才生效。草稿会保留。独立会话的模型由原客户端管理。
- **收藏**：在[收藏](screens/android-favorites.png)中跨 Agent 选模型。增删收藏请在电脑上的 Together 中完成，再回手机刷新。
- **重复记录**：在「连接与设置」中关闭「合并重复会话」，可查看外部 Agent 的关联副本。设置按电脑分别保存。[合并规则](architecture.md#会话列表)

### 收发附件

点发送键左侧的[回形针](readme/attach.png)选照片、拍照或选文件。可以多选、移除，也可以只发附件。模型明确拒收图片且电脑支持文件上传时，潮信会改发文件。

点[文件卡片](screens/android-sent.png)或本地文件链接预览，点下载箭头另存。工作区文件以电脑上的当前版本为准，移动或删除后可能打不开。普通网页链接点按复制。

图片可缩放。UTF-8 文本和 Markdown 的应用内预览上限为 512 KiB。PDF 在 Android 上可[逐页查看](screens/android-pdf.png)，iOS 使用系统快速查看。其他格式可用手机上支持该格式的应用打开。

### 折叠屏与外观

窗口宽度达到 640 个逻辑像素时通常可以[左右分栏](readme/wide-day.png)。有铰链时取决于两侧可用宽度。点右上角切换到[全屏](screens/fold-full.png)，折回窄屏会保留对话和草稿。

开屏动画在连接就绪后可点按跳过，切回前台不重播。开启系统「减少动态效果」后改为静态显示。「连接与设置 → 关于潮信」中可查看开源许可、作者和致谢，点海港图可切换昼夜。

## 常见问题

**必须在同一个局域网吗？**

不必。电脑需要联网、运行 DSH 且不能休眠。Remote 会根据网络情况选择直连或中继。首页左上角和「连接与设置」显示当前连接方式。

**已连接，但列表是空的？**

检查 Remote 主机模式和[读取权限](#2-确认手机读取权限)。升级插件后按提示重启 DSH，在手机上点「重新检查连接」或下拉刷新。仍为空时，清除搜索词，切回「最近」「全部工作区」和「全部」Agent。

**为什么有些 Agent 只出现在历史会话里？**

会话图标只说明任务由谁执行，不代表这个 Agent 现在可用。先检查电脑上的命令行工具是否已安装、已登录，再确认 Together 已启用该 Agent，最后刷新手机上的模型列表。

**断线前的消息要重发吗？**

先查看原会话，确认消息没发出去再重发。潮信切回前台时会检查连接，不会自动重发。短暂断线时草稿还在，退出、切换电脑或结束进程后不恢复。目前不支持后台常驻或系统推送。

## 从源码运行

开发时使用 Flutter 3.35.8 系列、Dart 3.9.2、JDK 17、Android SDK 36、Xcode 27.2 和 Node.js 24。依赖版本见 [pubspec.lock](../app/pubspec.lock)。连接设备或启动模拟器后，在仓库根目录执行：

```sh
cd app
flutter pub get
dart analyze
flutter test
flutter run
```

Git 仓库不含安装包。直接从源码安装电脑端插件时，管理页的下载按钮可能不可用，不影响配对和会话功能。

### Android 和完整插件包

准备好 Android 构建环境、Node.js 和 Python 3，回到仓库根目录执行：

```sh
./tools/signing.sh
(cd app && TIDE_ARM64_ONLY=1 flutter build apk --release --target-platform android-arm64 --split-per-abi)
node --test tools/plugin.test.mjs
python3 tools/package.py
TIDE_DISTRIBUTION=1 node --test tools/plugin.test.mjs
```

[签名脚本](../tools/signing.sh)首次运行会在 `.signing/` 创建密钥。请私下备份，不要提交。签名不同的 APK 不能覆盖安装。

[打包脚本](../tools/package.py)将 APK 和配套源码写入 `plugin/downloads/`，再生成 `dist/dsh-tide-plugin.zip`。管理页通过 DSH 的认证服务提供这两项下载，不另开端口。

### iOS

真机需要 iOS 15.5 或更高版本。在 Mac 上安装 Flutter、CocoaPods 和 Xcode，从仓库根目录执行：

```sh
cd app
flutter pub get
(cd ios && pod install)
open ios/Runner.xcworkspace
```

在 [Runner.xcworkspace](../app/ios/Runner.xcworkspace/) 的 **Signing & Capabilities** 中选开发团队，填写可用的 Bundle Identifier，选择 iPhone 运行。

已有 Apple Silicon 模拟器包时，先启动模拟器。解压后在 `Runner.app` 所在目录执行：

```sh
xcrun simctl install booted Runner.app
xcrun simctl launch booted cn.idealclover.kite
```

### 图标与测试

在 macOS 上从仓库根目录运行 `swift tools/icons.swift` 生成[应用图标](branding/tide.png)、[SVG 标识](branding/tide.svg)和各端资源。运行 `swift tools/icons.swift --check` 检查一致性。

[工作原理](architecture.md) · [测试记录](verification.md) · [设计说明](../DESIGN.md) · [协议来源与许可](../packages/NOTICE.md)
