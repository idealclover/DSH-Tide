# 潮信 · DSH-Tide

<img src="docs/branding/tide.png" width="86" height="86" alt="潮信 G3 摇尾小蓝鲸" />

为电脑上的 DeepSeek Harness 做的 Flutter 移动端。用 DSH Remote 连接电脑，用 Together 切换执行引擎。手机端负责看进度、回复和下达任务，不需要安装 DSH、Node 或 Agent CLI。

[连接电脑](docs/screens/ios-welcome.png) · [海浪刷新](docs/screens/refresh.png) · [重连状态](docs/screens/reconnect.png) · [附件收发](docs/screens/android-sent.png) · [会话列表](docs/screens/android-home.png) · [回复问题](docs/screens/android-reply.png) · [选择模型](docs/screens/android-model-picked.png) · [工具展开](docs/screens/android-steps.png) · [横滑筛选](docs/screens/android-filter.png) · [折叠屏分栏](docs/screens/fold-chat.png) · [全屏对话](docs/screens/fold-full.png) · [关于潮信](docs/screens/android-about.png)

## 连接电脑

1. 在电脑的 **DSH → 插件 → 添加插件** 选择 [plugin](plugin/) 本地目录。使用分发包时先解压插件 ZIP，再选包含 [package.json](plugin/package.json) 与 [cordis.patch.yml](plugin/cordis.patch.yml) 的文件夹。
2. 打开 **潮信 · DSH-Tide**。安装并启用 **DSH Remote**。要用 Codex、Antigravity CLI 等助手，再启用 **DSH Together** 并在电脑上配置这些 CLI。管理页逐项核对软件源和版本，确认后才安装。
3. 按 DSH 提示重启并在 Remote 中启用主机模式。在潮信的 **会话、模型与附件 → 允许手机读取** 授权。该操作向已经通过 Remote 连接的设备开放 `tideMobile/page`、`tideMobile/models` 和 `tideMobile/attachment`。原有两项授权的用户可以点 **允许读取附件** 升级，点 **撤销全部授权** 会关闭这组权限。已手动管理权限时，直接在 Remote 的插件权限中核对 `dsh-tide`。
4. 从管理页下载 Android ARM64 安装包并传到手机。也可使用解压后 downloads 文件夹中的 APK。iPhone 真机需签名，见下文。
5. 手机用同一 Remote 账号登录，或在电脑 Remote 的 **DSH Go** 配对页生成二维码。支持扫码、从相册导入或粘贴完整配对链接。首次配对请核对服务器、电脑和设备指纹，再将手机的八位验证码输入电脑。

电脑端与手机端使用同一版潮信协议。若提示等待授权，确认主机模式已开启，再回到手机点 **重新检查**。安装包不附带用户的配对数据或签名密钥。

## 首页

1. **待回复和待批准** 只收集电脑正在等待你处理的请求。第一行是状态和会话标题，第二行是问题或审批内容。点待回复可直接在原会话回答。切换工作区不隐藏待回复和待批准。
2. **接下来** 结合草稿、已置顶会话、近期打开或发送过消息的会话、未读和运行状态，给出一条可以直接执行的建议。点右侧换一条。建议可打开对应会话，或预填近期常用的助手和工作区。不会自动发送，也不会覆盖草稿。进入[未读](docs/screens/android-unread.png)和[进行中](docs/screens/android-running.png)时，建议只从当前范围挑选会话。没有合适的建议就隐藏。
3. **最近、未读和进行中** 支持按工作区和执行助手筛选。上滑后，列表占满可用区域，保留顶部标签和工作区。回滑显示输入框，点当前标签可回到顶部。左右分栏时右侧内容独立保留。

建议在手机本地生成，使用当前筛选下的近期摘要和少量置顶摘要。本次连接记录最近访问过的 24 个会话标识，断开并退出电脑后清空。不额外读取会话正文或调用模型。[长按会话](docs/screens/android-long-press.png)可分行查看工作区、会话归属和执行助手。例如会话由 DeepSeek Harness 管理，实际交给 Codex 执行。长按菜单和会话菜单都提供置顶操作。状态由电脑同步，列表继续按原有时间排序。

## 从手机处理会话

- **新会话** 在输入框下方点「沿用电脑」一次选定助手和模型，旁边可指定工作区。点发送才会创建会话。
- **等你处理** 只出现电脑正在等待的提问和审批。点首页的待回复，原会话会直接展开所选问题。只点会话列表里的标题时，问题卡保持收起。关闭面板后可以在会话中再次点开。同一会话有多条请求时，点卡片右侧的序号切换。控制系统的权限仍需在电脑端确认。工具缺少参数时不提供单次批准。AI 自己的工作清单在会话右上角 **会话操作 → 查看 AI 计划**。
- **阅读进度** 来自 DSH 读状态流。查看最新消息后自动确认，向上翻历史或切到后台不会代读新回复。会话列表左滑或长按切换阅读状态。详情页的更多菜单提供 **标为未读并返回**。
- **执行过程** 每组默认收起。点「几次工具调用」在当前消息下方查看，长记录每次展开六步。再点次数就收起。失败、取消和拒绝只在展开后标出，等待批准时仍有提醒。点具体步骤查看文件、命令、参数和结果。原始参数只在手动展开时出现。
- **连接与关于** 点左上角「潮信」查看电脑名称与连接状态。连接信息中可以重新检查、切换电脑或注销本机。开源许可在 **关于潮信**。轻触海景切换昼夜。作者卡片提供主页、博客、GitHub、邮箱和自愿打赏，致谢项目可分别打开。登录前可点左上角图标打开关于，右上角可离线体验。体验数据仅在内存中。

## 图片和文件

- 在新会话或已有会话的输入框旁点[回形针](docs/screens/android-picker.png)，选照片、拍照或从系统文件选择器多选。点发送前可以[移除附件](docs/screens/android-staged.png)，也可以只发附件。图片优先以图片消息发送。模型明确不接收图片时，改用文件。普通文件优先暂存为会话附件，当前 Remote 需要经工作区上传时会将文件放在目标工作区，并把相对路径写进消息。
- 轻触[附件卡片](docs/screens/android-sent.png)或对话中的本地文件链接打开文件。点下载箭头选择保存位置。手机只在点开或保存时接收文件。应用内可缩放图片、查看 UTF-8 文本和 Markdown（预览上限 512 KiB）。Android 支持[逐页预览 PDF](docs/screens/android-pdf.png)，其他文档使用系统可用的查看器。iOS 可使用系统快速查看或文件选择器。
- 助手交付文件读取电脑上的当前版本。普通上传文件按会话、原消息和文件引用读取。没有读取权限时，在电脑端潮信管理页检查授权。发送失败后，文字和所选文件留在当前草稿里。先确认电脑是否收到，再决定是否重发。

## 助手、模型与收藏

- 先同步更新电脑插件和手机，再下拉刷新。更新管理插件后重启 DSH。已有的会话和模型授权不会自动扩大，下载普通上传文件需要点一次「允许读取附件」。
- **筛选** 和 **选模型** 均按 DeepSeek Harness、Codex、Antigravity CLI 和其余助手的顺序排列。外部助手只列 Together 确认在本地检测到、已注册且设置允许的项目。历史会话保留实际执行者标志。筛选不会改动当前的模型。
- 新会话和已有的 DSH 会话共用底部[选择面板](docs/screens/android-codex-models.png)。横滑切换标签只查看目录。点具体模型或默认项才应用选择。新会话还可以保留「沿用电脑」。已有会话会直接切换，不新建对话。请等正在执行的一轮结束再切换。独立客户端会话仍由原客户端管理。
- **收藏** 只显示当前电脑在 Together 收藏且可用的模型。请在电脑上增删收藏，手机刷新后同步。使用收藏时重新核对模型，发现已失效或有歧义时保留草稿。
- DeepSeek Harness 模型来自电脑的 `models/catalog`。外部助手的目录由 Together 提供。模型多时可搜索，可在面板顶部刷新。电脑可能把选择记为下次新会话的默认值。
- 潮信通过 DSH 的 `session/selectModel` 或 Together 的 `/harness` 应用选择。发送前核对执行助手和已选模型。若电脑端已改变选择，手机会暂停发送，保留草稿供确认。

## 大列表与连接方式

- [电脑端分页](plugin/mobile.js) 用更新时间和会话 ID 作为游标。最近列表首次请求最多 30 条摘要，附带最多 4 条未在当前页出现的可见置顶摘要，距列表底端约 430 逻辑像素时继续获取。搜索、未读、运行中、工作区和助手条件在分页之前应用，翻页失败可以原地重试。搜索范围为标题、工作区和助手。
- 当前 DSH 核心读取本机摘要时仍使用完整目录。潮信在电脑内存保留精简索引，翻页和筛选时最多复用 30 秒。下拉刷新会重建索引。工作区成员、已读状态以及活动会话的实时状态仍有独立同步流。正文只在进入会话后加载。
- [客户端](app/lib/catalog.dart) 不回退到全量列表。授权关闭时，首页提供设置路径。已有 Remote 的其他功能权限仍由电脑控制。
- 首页左上角和连接设置显示当前数据链路。局域网直连、P2P 直连及 TURN 中继使用 WebRTC 数据通道，Relay 中继使用 WebSocket。可用路径由 Remote 协商，断线时显示重连状态。离线体验没有真实线路。

## 同一个任务只显示一次

[管理插件](plugin/links.js) 用执行助手和原生会话 ID 的摘要标记关联关系，在分页之前折叠确认匹配的副本。保留 DeepSeek Harness 作为会话入口，图标仍表示实际执行者。缺少关联标记的同名记录保持可见。关闭[连接与设置](docs/screens/android-settings.png)中的「合并重复会话」可以查看两条记录，偏好按电脑保存。折叠不会修改或删除会话。

## 折叠屏和大屏

[布局规则](app/lib/adaptive.dart) 按窗口宽度和实际铰链位置决定是否可分栏。一般窗口至少 640 逻辑像素可分栏。左栏选会话，右栏读写，右上角切换全屏和分栏。也可以在连接设置中使用「左右分栏」。折叠后自动收为单栏，保留当前会话和未发草稿，再展开会恢复之前选择。物理铰链有空隙时，全屏使用较大的连续区域。

开屏的小鲸会探头、轻摆尾巴，涟漪持续到就绪。在首页下拉列表时，帆船会随潮线出现。连接和首批会话同步期间，页面只显示当前阶段。就绪后轻触可以跳过退场。开启「减少动态效果」后显示静态图标和连接状态，切回前台不会重复播放。

## 数据和使用边界

手机复用已有的 Remote 加密通道，回到前台或切换网络会主动探测。短暂断线时仅更新标题栏，等待较久后才显示一条操作提示。重连后重新接收会话、工作区、请求和已读记录。无后台常驻服务和系统推送。设备凭据与指纹由系统安全存储维护。文字和待发文件引用只在当前登录的内存中保留。退出、切换电脑或进程结束时，草稿不再恢复。预览和待发文件使用应用缓存，关闭预览、移除或发出后清理临时副本，交给系统查看器的临时副本会延后清理。普通网页链接点按复制。

桌面端插件借用 DSH 现有的认证服务提供两个固定下载地址，不另开端口。软件源和依赖版本在确认安装前可见。当前核对的 DSH 版本把阅读状态保存在主机内存里，重启主机后可能重置。

## iOS 和开发

真机目标 iOS 15.5 及以上。请在 macOS 上安装 Flutter、CocoaPods 和 Xcode，按下面的命令配置依赖。打开 [Runner.xcworkspace](app/ios/Runner.xcworkspace/)，在 Signing & Capabilities 选择自己的开发团队和可用的 Bundle Identifier，在自己的 iPhone 运行。未签名真机包不能直接安装。

Apple Silicon 模拟器包解压后可以执行 `xcrun simctl install booted /路径/Runner.app` 与 `xcrun simctl launch booted cn.idealclover.kite`。模拟器不支持相机和相册扫码，请使用链接或账号。

本地环境为 Flutter 3.35.8 系列、Dart 3.9.2、JDK 17、Android SDK 36、Xcode 27.2 和 Node 24。保留 [依赖锁定文件](app/pubspec.lock)。以下命令从工程根目录执行。

```sh
cd app
flutter pub get
dart analyze
flutter test
flutter run
(cd ios && pod install)
open ios/Runner.xcworkspace
../tools/signing.sh
TIDE_ARM64_ONLY=1 flutter build apk --release --target-platform android-arm64 --split-per-abi
cd ..
node --test tools/plugin.test.mjs
python3 tools/package.py
```

[签名脚本](tools/signing.sh) 只在首次构建时创建本机密钥。请私下备份，切勿上传。源码包不包含签名和递归下载文件。[打包工具](tools/package.py) 会把 APK 和相同版本的源码放进管理插件。

[应用图标](docs/branding/tide.png) 和 [SVG 矢量标识](docs/branding/tide.svg) 由 [icons.swift](tools/icons.swift) 生成。在 macOS 项目根目录运行 `swift tools/icons.swift`，可同时更新移动端和插件资源。运行 `swift tools/icons.swift --check` 检查各端是否同步。

[协议来源与许可](packages/NOTICE.md) · [设计说明](DESIGN.md) · [验证与限制](docs/verification.md)

