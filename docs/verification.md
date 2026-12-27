# 潮信 · DSH-Tide 0.6.0 验证记录

## G3「摇尾」图标

- Android 14 ARM64 隔离模拟器从 0.5.1（2010）覆盖安装 0.6.0（2011），应用标识和签名相同。
- [图标](branding/tide.png)和 [SVG](branding/tide.svg)使用选定的 G3 原稿。iOS 的 1024 × 1024 无透明通道 PNG 与选稿逐字节一致，SHA-256 为 `2ed0c62abb9e672083cff1f806de970096612da4ecb6afc1448757fdefad639d`。
- 在工程根目录运行 `swift tools/icons.swift --check`，比对 33 个生成目标。覆盖 Flutter、iOS 和 Android 启动资源、Android 单色和自适应图层、插件列表和管理页。
- [Flutter 图标测试](../app/test/tide_mark_test.dart)检查 26、35 和 80 逻辑像素下的鲸身、尾鳍、眼睛、笑容、两滴水花所在区域、白浪和透明圆角。Android 的圆形遮罩保留五官，鲸头和尾巴按构图延伸到边缘。
- 管理页使用完整图标，列表使用透明[鲸浪图形](../plugin/icon.svg)。单元测试比对这两处的矢量路径和颜色，并核实内嵌标志与原图文件相符。实际 DSH 窗口中的显示未做目视核对。

## 开屏与连接

[开屏测试](../app/test/entrance_test.dart)覆盖快速恢复、慢连接、首次同步、手动重试、前台确认窗口与系统减少动效。Flutter 测试画布按 390 × 844 的逻辑尺寸取样，普通模式记录 317 帧，减少动效时选取 24 帧。测试信号控制[连接等待](screens/entrance.png)、同步、就绪、[下拉刷新](screens/refresh.png)和[会话加载](screens/loading.png)。该检查只验证动作和状态切换，未测量真机帧率。

- [重连测试](../app/test/recovery_test.dart)让旧请求一直等待，再建立下一条连接。工作区、未读和会话列表重新同步，旧结果晚到时被丢弃。在握手期间连续唤醒不会重复启动连接。
- [Remote 回环](../app/test/relay_test.dart)让控制通道保持连接，但故意不回应前台探测。客户端更换连接并重新收到阅读状态，文字、文件草稿仍在，发出的消息数量没有增加。[重连示例](screens/reconnect.png)展示持续断线时的单条提示。
- Android 14 的[浅色首页](screens/android-home.png)、[深色首页](screens/android-night.png)及[键盘弹出](screens/android-keyboard.png)均沿用页面底色。浅色与深色截图分别在状态栏、顶栏和底部导航区取样，三处均为 `#FCFDFD` 和 `#0D1B22`。系统状态栏和手势指示器保留。

## 附件收发

- Android 模拟器用[系统选择器](screens/android-picker.png)选取文件和照片。[待发列表](screens/android-staged.png)支持移除。测试了新会话一次发送三个文件、已有会话中文字与照片混发、选取照片后切到后台再回来。模拟器发送使用离线示例。实际发送协议通过 Remote 回环验证。[传输测试](../app/test/transfer_test.dart)覆盖模型明确拒收图片后改发文件，以及未收到确认时保留草稿、不自动重发。
- 从[消息卡片](screens/android-sent.png)打开[图片](screens/android-image.png)、[文本](screens/android-text.png)、[Markdown](screens/android-markdown.png)、[PDF 第一页](screens/android-pdf.png)和[第二页](screens/android-pdf-two.png)。经 Android 系统选择位置[保存文件](screens/android-saved.png)，读取副本后与 148 字节的原文件按 SHA-256 比对，一致。
- [隔离主机](../app/tool/host_smoke.dart)将文件写进新建测试会话。SDK 从真实历史和订阅读取相同引用，下载三段共 560,000 字节并核对全文。另用工作区接口读取测试文档。Remote 回环验证图片上传、普通文件暂存、1,700,000 字节工作区上传分成 26 段并检查各段内容与偏移、三种下载路径。
- [插件测试](../tools/plugin.test.mjs)覆盖越权、无对应消息、取消、传输中撤销、尾段校验失败、旧授权显式升级、拒绝未知权限及过时的操作。iOS 系统文件选择器、快速查看、拍照和不同第三方查看器的实际体验尚未在真机核对。

## 手机体验

| 检查项 | 证据 |
| --- | --- |
| 轻量首页 | [首页](screens/android-home.png)将待回复和待审批放在前面，下面是基于实际使用情况的一条建议。上滑后[会话列表展开](screens/android-scrolled.png)，保留状态和工作区。回滑和点选当前标签可找回输入框与草稿。 |
| 待回复 | 点首页[待回复](screens/android-home.png)直接打开[对应问题](screens/android-reply.png)。收起后保留[会话卡片](screens/android-chat.png)。[提交样例回答（沿用上一版截图）](screens/android-answered.png)后卡片消失。测试覆盖多任务、同会话多题、问题已撤回和分栏再次点选。 |
| 助手和模型 | [合并面板](screens/android-models.png)同时提供助手、默认模型和具体型号。可跨助手使用[收藏](screens/android-favorites.png)。切换标签只浏览目录。新会话点发送前不产生空对话。 |
| 长按 | [会话信息](screens/android-long-press.png)分行说明工作区、会话归属、执行助手。图标按可见图案对齐。两倍 Flutter 渲染下三者图案宽度均为 20 像素。测试覆盖 [DeepSeek Harness 自行执行](screens/android-long-press-dsh.png)、委托 Codex、独立 Codex 三种组合。 |
| 续聊 | 从[已有会话](screens/android-chat.png)底部选模型，不改首页输入和检索条件。[会话操作](screens/android-actions.png)提供置顶、未读并返回以及有 AI 计划时的计划入口。 |
| 执行过程 | [原地展开](screens/android-steps.png)查看单步详情。失败、拒绝与取消在折叠总览中不再标红，操作详情仍显示实际状态。 |
| 大屏 | Android 14 ARM64 模拟器调整逻辑尺寸检查[分栏](screens/fold-chat.png)、[分栏中的直接回复](screens/fold-reply.png)、[全屏阅读](screens/fold-full.png)和[折回窄屏](screens/phone-continued.png)。Flutter 测试同时覆盖折痕、输入法、大字和同一草稿在窄屏与分栏间保留。 |
| iOS | iPhone 17 Pro 模拟器核对[首次连接](screens/ios-welcome.png)、[离线首页](screens/ios-home.png)和[深色大字](screens/ios-dark-large.png)。交付的模拟器包默认进入连接流程，iOS 真机包未签名。 |

视频包括 Flutter 测试画布的动效片段和 Android 模拟器的实际操作截图。会话内容使用离线示例，收发文件均为测试资料。

## 0.6.0 的数据与交互检查

- [专项测试](../app/test/selection_test.dart)覆盖可见助手、按模型供应商隔离收藏、只读收藏、失效收藏、跨助手选择、建议优先级、常用组合、滚动后恢复草稿、原会话换模型和工具状态。
- 隔离的 Together 环境返回的会话元数据中含 9 个已注册外部助手，主机检测结果只有 4 个。手机按检测结果提供可选项。切换使用测试 CLI 的唯一可见模型，核对模型 ID 回读及恢复默认。主机测试也核对临时设置中重复和已禁用的收藏，以及会话置顶和取消置顶。
- 列表首批至多 30 条。另附的可见置顶摘要上限为 4 条，不参与分页游标。测试验证跨页置顶、归档、无访问权及筛选约束。
- 手机只展示当前电脑返回的收藏，不读取或保存本机增删记录。电脑收藏从 Together 固定设置文件只读解析，手机只能收到通过筛选的模型标识、显示名与必要的供应商信息。收藏仍沿用原有列表权限。新权限只用于读取授权会话中已提交的普通文件附件。
- 普通模式下按钮白字和深潮青的对比度约 5.50∶1，浅薄荷选中态约 4.67∶1。深色强调色使用 G3 水面的颜色。浅色和深色页面保持同一个 G3 标识。

## 列表、连接与模型

- [电脑插件测试](../tools/plugin.test.mjs)用 10,000 条合成摘要验证每页上限、同时间排序、插入新会话后继续翻页、工作区和未读筛选、跨页去重以及不可见记录的排除。管理面板只接受精确匹配的三项授权。检查状态不写入设置。
- [手机协议和交互测试](../app/test/protocol_test.dart)在 Flutter 首页实际滚动，验证初始 30 条、一次预取后 60 条、并发去重、失败重试、搜索第 9,877 条和迟到响应的丢弃。手机不请求 `session/list`，筛选也不会逐条读取会话正文或助手。电脑 DSH 的基础目录和阅读状态仍有构建索引的成本。测试未对真实万条用户数据做耗时承诺。
- [隔离主机测试](../app/tool/host_smoke.dart)分别运行只有潮信的 DSH 和安装了 Remote、Together 的 DSH。核对 DSH 0.3.0-rc.4、Remote 0.6.12、Together 0.1.28-beta.1+custom.1。Remote 实际识别 `dsh-tide` 名下的 `tideMobile/page`、`tideMobile/models` 和 `tideMobile/attachment`。验证工作区、标题、未读状态、订阅、原生绑定、下载和三种执行助手切换。
- 模型目录使用隔离的 Codex 协议测试程序提供一条可见和一条隐藏模型。实际 Together 服务读取目录，潮信只收到可见项，按模型 ID 切换并回读执行助手和模型。DeepSeek Harness 的多供应商目录和选择确认另由手机协议测试覆盖。没有登录个人 CLI 或发送真实模型请求。
- [加密回环](../app/test/relay_test.dart)通过模拟 Remote 服务和主机核对 Relay 状态、列表、目录、模型选择和首条消息的顺序。[原生数据测试](../app/tool/rtc_smoke.dart)分别在 Android 和 [iOS 模拟器](screens/ios-rtc.png)内用两个 WebRTC 节点收发二进制消息，两端 SDK 均报告 `lan`。P2P、TURN、重连和未知线路的文案由状态测试覆盖。
- 未使用真实个人账号做公网、跨 NAT、TURN 或 iPhone 真机联网测试。未在用户的 DSH 窗口操作授权按钮，桌面管理页的实际渲染和深浅色仍需在运行实例中核对。授权流程已做代码审阅和行为测试。

## 复现

1. 在 [app](../app/) 执行 `flutter pub get`、`dart analyze`、`flutter test`。静态检查无问题，83 项测试通过。
2. 按[构建说明](guide.md#android-和完整插件包)打包。从工程根目录运行 `TIDE_DISTRIBUTION=1 node --test tools/plugin.test.mjs`。16 项测试包括分发文件比对。
3. 使用 macOS DSH Desktop 的 dsh 启动器时，在 app 中执行 `dart tool/host_smoke.dart --plugin`。如需核对完整接入，设置 `TIDE_TEST_TOGETHER` 和 `TIDE_TEST_REMOTE`，各自指向本机已安装的插件目录。脚本将 DSH 和 Remote 存储指向专用临时目录，使用本地回环地址，结束后清理。
4. 原生数据测试使用专门的测试入口 `flutter run -t tool/rtc_smoke.dart`，在独立模拟器执行。交付包使用 [lib/main.dart](../app/lib/main.dart)。

