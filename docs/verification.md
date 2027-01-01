# 潮信 0.10.15 测试记录

[返回首页](../README.md) · [使用与构建](guide.md) · [工作原理](architecture.md) · [复现方法](#复现方法)

## 0.10.15 · 全文搜索

- [临时 DSH 主机](../app/tool/host_smoke.dart)使用空的 DSH_HOME，在 0.4.0-rc.1 写入测试提问和包含表情的助手回复，分别查「海边」和「松阴溪」。校验来源、标题、片段、高亮范围和下一页排除已见会话。未调用真实模型。按下方完整联调步骤配置 Remote 和 Together 路径后，在 app 目录运行 `dart tool/host_smoke.dart --plugin --search` 即可复现。
- [回环 Relay](../app/test/search_relay_test.dart)用模拟主机验证手机端发出的搜索请求、流式结果、索引状态、翻页参数与取消消息。真实主机联调和回环传输分开验证。
- [搜索测试](../app/test/session_search_test.dart)覆盖连续输入、断线重查、索引未完成、未提供搜索、半途断流、续页重试、高亮边界、后台任务过滤、首页未加载的会话、工作区范围及返回列表。只查看搜索片段时保留未读。
- [会话定位](../app/test/detail_open_test.dart)用 420 条合成消息验证。首次打开不额外取页，向前查找一次后定位到第 187 条。第 421 条到达后，阅读位置变化不超过 1 个逻辑像素。
- 静态分析通过，Flutter 全量 313 项、插件 22 项、发布工具 6 项通过。调整片段操作区后，再跑搜索、Relay 与详情 35 项通过。[手机](screens/tide-v1015-search.png)、[深色](screens/tide-v1015-search-dark.png)与[分栏](screens/tide-v1015-search-split.png)截图来自 Flutter 离线示例。另测窄屏大字号、iOS 样式及横屏，共 7 组布局。
- Android 14 临时模拟器从 2032 覆盖安装 2033，首次安装时间一致。签名版离线示例搜索 `flowchart` 命中「整理 NAS 里的相片备份」的助手回复。模拟器系统界面曾无响应，切换标签和进入原文另用 Flutter 测试完成。在同一份示例数据下，0.10.14 归档源码和新版「会话」均无命中，新版「全文」能进入对应回复，返回后保留搜索词和结果。未用用户手机或真实聊天内容测试。
- ARM64 包签名与 0.10.14 一致，权限清单无变化，16 KB 对齐通过。

## 0.10.14 · 网页与本机地址

- 在 Android 14 隔离模拟器使用临时会话，点 [本机预览](screens/tide-v1014-link.png) 弹出确认提示，取消后仍在会话。点示例网页后，系统将 `ACTION_VIEW` 交给 Chrome。用保留域名 `example.invalid` 验证浏览器交接，没有访问用户的真实链接。
- [链接与选字测试](../app/test/copy_selection_test.dart)覆盖普通网页、中文标点、查询参数、锚点、局域网、IPv4 和 IPv6 回环、非网页协议、Markdown 附件、工作区文件和长按复制。浏览器返回失败或抛出异常时，只有明确点「复制链接」才写剪贴板。
- 静态分析、301 项 Flutter 测试、22 项插件测试、6 项发布测试通过。7 组 Flutter 提示渲染覆盖 Android 和 iOS 样式、深色、大字号、横屏和宽屏。ARM64 正式包 `0.10.14+32`（2032）从 0.10.13 覆盖安装并启动，验签和 16 KiB 对齐通过，权限未增加。未在实体手机或鸿蒙设备验证，也未上传线上更新。

## 0.10.13 · 连续阅读历史

- [会话测试](../app/test/detail_open_test.dart)用 420 条消息验证自动补页。最早序号依次为 409、289、169、49，随后无须点击即可看到第 1 条。每个位置只请求一次。上翻期间收到新回复和旧分页时，被观察的消息位置误差不超过 1 个逻辑像素。
- 在临时 DSH 0.4.0-rc.1 主机用合成数据验证，首批 12 条，5 次分页请求共读到 275 条，没有跳页、重复或乱序。没有向真实模型发送测试消息。
- [模拟带宽回放](../app/tool/detail_benchmark_test.dart)包含 96 条正文和 96 组工具记录。原来中继下首次只取 12 条正文，新版在后台补齐其余 84 条。256 KiB/s、往返 100 毫秒时，两版均在 180 毫秒显示首条正文，1900 毫秒发起已读同步。新版将后续阅读所需的约 129 KiB 请求提前到了页面打开后。以上是受控回放，不能预测公网速度。
- 验证了工具密集记录的预取上限、慢预览与订阅合并、后台暂停、旧连接晚到的错误、失败重试及输入保留。四组 Flutter 窗口验证了加载与重试入口，覆盖深色、窄屏、大字号和宽屏。
- 静态分析、286 项 Flutter 测试、22 项插件测试、6 项发布测试通过。Android ARM64 本地构建 `0.10.13+31`（2031）通过签名验证、16 KiB 对齐检查和升级前后的权限比对。家庭网络上的 Remote 端口适配独立于此 APK，未验证实体手机在外网重新连到电脑。

## 0.10.12 · 设置页行距

「消息通知」原先把问号的 48 像素点击区和标题上下的留白叠加，单行高度达到 64 个逻辑像素。现在只为文字留白，问号的点击区保持 48 × 48。「关于潮信」的鲸鱼图标与其他图标共用 24 像素宽的起始栏。

| 修改前 · 中心距 58 和 52 | 修改后 · 中心距均为 52 |
| --- | --- |
| ![原设置面板](screens/tide-v1012-before.png) | ![调整后的设置面板](screens/tide-v1012-after.png) |

两图是同尺寸 Flutter 组件渲染，使用离线样例和测试通知开关。按 Android 和 iOS 两种平台样式检查了 12 组布局，覆盖横屏、窄屏、折叠屏分栏和深色模式。1.8 倍字号下，单行中心距均为 58 个逻辑像素。320 宽、两倍字号时允许标签换行。[回归测试](../app/test/effort_test.dart)核对文字起点、行距、问号点击区、说明展开与收起和权限提示。

同样的 12 组尺寸与平台样式还用模拟已连接主机验证了一遍。静态分析及 274 项 Flutter 测试通过。Android ARM64 直装包 `0.10.12+30`（2030）验签、权限比对和 16 KiB 对齐检查通过。以上布局数据来自 Flutter 组件测试，本轮未在真机上测量，未发布线上更新。

## 0.10.11 · 后台任务通知

- [通知测试](../app/test/alerts_test.dart)先在旧版复现 Mnemon 后台任务混进提醒、归档和子会话仍然提醒等问题。新版覆盖完整任务 ID、重连重放、晚到的子会话和归档事件、点击过期通知，以及正常回复和需要用户批准的请求。标题与 Mnemon 相似、尚未翻到对应页面的普通会话仍能提醒。
- Android 14 隔离模拟器通过临时测试入口注入事件，在后台检查系统通知列表。四类 Mnemon 任务单独完成时，潮信通知为 0 条。加入普通会话回复及后台任务失败事件后，只有 1 条「有新回复」。归档该普通会话后，通知回到 0 条。未连接个人会话，未更改电脑上的阅读状态。
- 签名直装版 `0.10.11+29` 在同一 Android 14 模拟器上从 0.10.10 覆盖升级，构建号从 2028 升到 2029。签名证书、权限列表与上一版一致，16 KiB 对齐检查通过。
- 静态分析、272 项 Flutter 测试、20 项插件测试和 6 项发布测试通过。未更改电脑端插件或发布线上更新。

## 0.10.10 · Together 正常结束提示

- [专项测试](../app/test/together_turn_test.dart)覆盖 Codex 和 Antigravity 的实时回复、精简历史、分页补齐、旧记录被替换、不同轮次与步骤、工具调用、中止、错误和真实阻止。完整页面测试确认正常回复后没有多余提示，后一轮的真实阻止仍有中文提示。
- 用一条会话中 73 个已结束轮次的脱敏结构回放，正文替换为测试文本。完整事件和去掉 `replayState` 的精简事件均消除了 59 条多余提示，保留 4 次错误和 4 次中止。另 6 轮是原生正常完成。[判断条件](architecture.md#together-完成一轮回复)
- [隔离主机测试](../app/tool/host_smoke.dart)在临时 DSH 中写入合成的 Together 回复，分别校验 `session/page` 和 `session/follow`。未调用真实模型或向用户的会话写入测试消息。

### 签名包与启动

- iPhone 17 模拟器运行 iOS 27.2 时，旧启动方式在创建窗口时退出，系统报告指向 `NoSceneLifecycleAdoption`。改用 [FlutterSceneDelegate](../app/ios/Runner/Info.plist)，由 [AppDelegate](../app/ios/Runner/AppDelegate.swift) 在 Flutter 创建窗口并注册插件时连接原生通道。重新安装后能进入[连接页](screens/tide-v1010-ios.png)，切换到系统设置再返回时仍为同一进程。
- 独立的 iOS 调试入口核对版本号、网络首次回调与通知状态读取，检查 [Quick Look 显示本地文本附件](screens/tide-v1010-ios-file.png)。没有请求通知权限或发送通知。最终 IPA 使用正常应用入口，`Info.plist` 中的窗口配置和源码一致。Apple Distribution 发行签名、ARM64 架构、原应用标识和签名团队已核对。
- 鸿蒙 APP 和 HAP 分别通过 DevEco 的 `verify-app` 校验，使用同一份 ARM64 程序和匹配包名的发行 Profile。Android ARM64 直装 APK 验签及 16 KiB 对齐检查通过，与上一版签名和权限一致。
- 静态分析、268 项 Flutter 测试、20 项插件测试、6 项发布测试通过。本轮为本地构建，没有上传 TestFlight、应用商店或更新服务器。模拟器验证使用调试构建，未在实体 iPhone 或鸿蒙手机上安装本版。

## 0.10.9 · 会话首屏、线路恢复与阅读位置

Android ARM64 直装版 `0.10.9+27`，构建号 2027。[打开会话](architecture.md#打开会话与阅读位置) · [线路记忆](architecture.md#从中继恢复直连)

### 阅读与操作

下图来自 Android 14 隔离模拟器。用签名 APK 从 0.10.8 覆盖安装后，在离线示例中操作。展开前、展开后、收起后，「执行过程」按钮中心均在屏幕像素坐标 (216, 457)。在运行中的示例里点「知道了」可立即收起提示。再次触发提示，无需先关闭，直接点回形针就能打开附件菜单。

| 展开前 | 展开后 | 收起后 | 底栏提示 | 直接点附件 |
| --- | --- | --- | --- | --- |
| ![展开前](screens/tide-v109-step-start.png) | ![展开后](screens/tide-v109-step-open.png) | ![收起后](screens/tide-v109-step-fold.png) | ![知道了](screens/tide-v109-notice.png) | ![附件菜单](screens/tide-v109-under.png) |

- [执行过程回归测试](../app/test/work_anchor_test.dart)通过测试主机推送运行中的会话。旧版在 36 条历史消息和 14 次调用的用例中，收起后滚动偏移从 0 变成 2031 个逻辑像素。新版 5 个用例均通过。覆盖停在底部、阅读历史、展开时追加调用、长短会话，以及分三批展开后手动换位置。收起后的第一帧和动画结束后都校验位置，误差上限 1 个逻辑像素。
- [会话与提示测试](../app/test/detail_open_test.dart)覆盖不使用预览发送或标已读、前后台状态保护、迟到响应、跨页拼接、线路显示、预览撤权、分栏提示只出现一次、多行草稿、横屏键盘、手动关闭和自动消失。70 组布局及 30 项点击区域或无障碍标签检查通过。

### 同一长会话的受控对照

把同一份[回放脚本](../app/tool/detail_benchmark_test.dart)放到两个版本的 `app/tool`，分别在 `app` 下运行 `flutter test -r expanded tool/detail_benchmark_test.dart`。模拟 96 组消息和 4007 项历史路由记录。用 Flutter 测试时钟和串行传输的 JSON 长度计时，每 10 毫秒检查一次正文是否出现。

| 模拟链路 | 0.10.8 首次正文 | 0.10.9 首次正文 | 0.10.9 实时快照就绪，开始请求已读 |
| --- | ---: | ---: | ---: |
| Relay，256 KiB/s，往返 100 ms | 3770 ms | 180 ms | 1900 ms |
| Relay，1 MiB/s，往返 100 ms | 1020 ms | 120 ms | 630 ms |
| P2P，10 MiB/s，往返 30 ms | 130 ms | 90 ms | 90 ms |

慢速中继在出现正文前接收的模拟 JSON 从 961,318 字节降到 19,099 字节。打开过程中相关响应合计从 1,368,154 字节降到 443,282 字节。相同电脑立即重开时，首帧已能显示内存里的正文，仍需等待实时状态。这里没有计入公网变化、加密开销和设备实际渲染耗时。真实主机的会话规模与记录构成会影响结果。

### 连接与构建

- 在隔离的 DSH、Remote 和 Together 环境验证短页读取、首次订阅同时激活和路由数据读取。没有向真实 Agent 发送测试消息。
- 108 项线路回放及保护测试通过。仅允许 Relay 时不创建直连探测。换网、手动重试、切后台、慢握手、Wi-Fi 与受限网络之间往返和切换失败都在测试范围内。[线路切换测试](../app/test/direct_recovery_test.dart)核对响应时间不会沿用上一条线路。
- [Android 原生回环](../app/tool/direct_smoke.dart)在独立调试入口使用模拟中继与本机两端的 WebRTC 连接。Relay 升级为 LAN，192 KiB 消息仅提交一次，在 26、51、56、65 秒均能继续读取。只握手一次，没有续租已退出的中继。交付 APK 使用正式入口。
- 应用和协议库静态分析、260 项 Flutter 测试、20 项插件测试和 6 项发布测试通过。用锁定的 dsh-Go 版本重建协议子集，78 个 Dart 文件逐字节一致。APK 签名与上版一致，权限未变，16 KiB 对齐和许可资源检查通过。
- 本轮只生成本地 Android 安装包。没有替换电脑插件的下载文件或更新线上清单。未在个人公网链路、真实 5G、实体折叠屏、iPhone 或鸿蒙设备上验证本版。

## 0.10.8 · Mermaid 流程图

Android ARM64 直装版 `0.10.8+26`，构建号 2026。[使用说明](guide.md#查看流程图) · [渲染边界](architecture.md#流程图) · [连接策略图](screens/tide-v108-routes.png)

| 会话预览 | 全屏查看 | 深色模式 | 源码 |
| --- | --- | --- | --- |
| ![离线示例回复](screens/tide-v108-inline.png) | ![流程图查看器](screens/tide-v108-viewer.png) | ![深色查看器](screens/tide-v108-night.png) | ![查看源码](screens/tide-v108-source.png) |

- 在 Android 14 隔离模拟器中从 0.10.7 覆盖升级，验证离线会话「整理 NAS 里的相片备份」。点图放大至 206%，切到「源码」再返回时保持缩放比例，点「全图」恢复概览。复制后粘贴至会话输入框，回读的 93 个字符与原稿完全相同。横屏和分栏均可打开全屏，返回后保留原会话位置。
- [图表测试](../app/test/flowchart_test.dart)使用连接策略图的原始 Mermaid 文本核对 11 个节点、15 条连线、中文分支和最后的回环。覆盖声明方向、代码围栏、子图、条件与文件节点、源码复制、正文流式追加、缩放平移、文字放大与无动画、非流程图代码保留和异常输入回退。Markdown 和独立 Mermaid 附件通过临时文件验证。
- 静态分析、239 项 Flutter 测试、20 项插件测试和 6 项发布测试通过。APK 验签、16 KiB 对齐、权限及签名证书比对通过，开源许可已打入安装包。仅本地构建 Android 安装包。iOS 手势差异通过 Flutter 平台变体检查，未在 iPhone、鸿蒙或实体折叠屏上验证。未更新线上清单，未修改电脑插件。

## 0.10.7 · 八项审查修复

Android ARM64 直装版 `0.10.7+25`，构建号 2025。审查时的复现条件见 [0.10.6 报告](review-0.10.6.md)。

| 原问题 | 修复与复测 |
|---|---|
| 重进会话后可以重复发送，旧回执清掉新草稿 | [发送测试](../app/test/outbox_test.dart)延迟模拟回执，退出重进后第二次点击没有产生请求。回执成功只释放原附件。回执未知时保留下一条文字、附件和原稿，确认合并前两份互不覆盖。成功后主动再发相同文字得到新编号。 |
| 还有待回复，提醒已消失 | [通知测试](../app/test/alerts_test.dart)交换审批、提问与普通回复的顺序，逐项解决，提醒始终指向剩余请求。系统通道模拟验证替换沿用相同匿名标记，并请求静默更新。 |
| 键盘盖住发送键 | [输入测试](../app/test/compact_composer_test.dart)覆盖首页、会话、全屏和分栏。784 × 360 窗口中键盘占 236、顶部安全区 24 时，保留焦点、光标、正文和附件。待回复、排队、文件可以同时存在。正文暂时不可见期间不会提前标记已读。 |
| 新搜索等待旧分页 | [分页测试](../app/test/outbox_test.dart)悬挂一万条会话的第二页，在 220 毫秒防抖期内两次修改关键词。只发最后一次查询。旧分页返回前已经显示正确结果，旧回执不改结果和游标。 |
| 多个会话同时更新只显示最后一个 | [前台汇总测试](../app/test/alerts_test.dart)点开聚合卡，电脑端已读一个会话后列表同步减为一个，点入正确会话。 |
| 多图超限后才报错 | [附件测试](../app/test/transfer_test.dart)只提供 11 张各 20 MiB 的文件元数据，不提供真实文件。预检拦截并保留原稿，发送请求数为零。验证刚好达到上限、超过一个字节及用户确认改作文件。 |
| 两处点击范围过小 | [触控检查](../app/test/compact_composer_test.dart)覆盖首页连接入口、关于页和各鸣谢链接，按 Android 48 和 iOS 44 的语义点击范围检查。 |
| 流式输出反复整理历史 | [时间线测试](../app/test/chat_timeline_test.dart)逐步比对缓存与完整重算，覆盖工具分组、未完成片段、助手切换、附件、队列、历史前插、乱序替换和快照重置。 |

### 验证结果与边界

- 静态分析通过。222 项 Flutter 测试、20 项插件测试、6 项发布测试通过。前后两个构建的 Android 权限和签名证书一致，APK 验签和 16 KiB 对齐检查通过。
- 额外运行 70 个布局场景，未记录布局异常。常规、窄屏放大、横屏、折叠宽窗、大字号、深色、高对比度加减少动画分别覆盖 10 个界面或输入状态。常规尺寸 10 个场景的 Android、iOS 点击范围和可访问标签检验共 30 项通过。
- Android 14 隔离模拟器上从构建 2024 覆盖到 2025，用离线体验和 Gboard 核对分栏、切到全屏、保留草稿、展开菜单与实际发送。应用背景延伸到摄像头安全区，文字和控件保留边距。查看[分栏](screens/tide-v107-split.png)、[全屏](screens/tide-v107-full.png)、[更多操作](screens/tide-v107-actions.png)和[深色分栏](screens/tide-v107-night.png)。
- 多会话提醒使用本地模拟事件，三条同时到达时审批在首位。查看[常规字号](screens/tide-v107-group.png)及[深色大字号](screens/tide-v107-group-night.png)。已解析 iOS 原生通知桥的 Swift 语法。未在实际厂商系统验证铃声、推送或后台存活，未构建 iOS、鸿蒙版本。
- 长会话[微基准](../app/tool/timeline_benchmark_test.dart)在本机 Flutter 测试进程比较同一输入下两条列表整理路径。交替生成 10,000 条用户和助手消息，依次追加文本片段。预热 15 次后测量 81 次，中位数从 1,572 微秒降至 5 微秒，第 95 百分位从 1,953 微秒降至 14 微秒。仅包含列表处理，不含网络、完整 UI 布局或绘制，手机实际帧耗时仍需真机采样。可在 app 目录运行 `flutter test --no-pub -r expanded tool/timeline_benchmark_test.dart` 复测。

本次仅交付本地签名 APK，未更新线上清单。未改变电脑端插件和权限配置。

此前构建 17 使用隔离的 DSH `0.3.0-rc.4`、Remote `0.6.12` 和 Together `0.1.28+quota.1`，只打包 Android。截图和视频使用测试数据。

**尚未验证**：个人账号公网连接、跨 NAT 直连、真实 TURN 中继、实体折叠屏和 iPhone 真机。未在日常 DSH 窗口操作授权按钮或核对管理页的深浅色外观。下文其他平台的记录对应各自的历史构建。

## 跨段复制 · 构建 24

客户端 `0.10.6+24` 通过应用静态分析、204 项 Flutter 测试、20 项插件测试和 6 项发布测试。

- 在 Android 14 独立模拟器上从构建 2023 覆盖安装 2024。签名证书、权限列表一致，通过 APK 验签和 16 KiB 对齐检查。未上传公开更新。
- 在「周末的松阳骑行路线」使用相同的长按和移动坐标。[旧版](screens/tide-v106-copy-before.png)只选中第一段余下的正文，[新版](screens/tide-v106-copy.png)能选到第三段。通过系统菜单复制并粘贴到输入框，83 个字符逐字相符，包含两处段落分隔。没有发送消息。
- [20 项选区回归](../app/test/copy_selection_test.dart)覆盖双向拖选、长文滚动、列表、表格、代码、链接、文件卡片、流式正文、消息边界和复制原文。Android 与 iOS 交互差异在 Flutter 平台变体中验证。用模拟 Remote 事件验证选中第 3 轮时第 4 轮到达，选区解除前未发送已读，解除后才确认到第 4 轮。

## 升级直连与切换网络 · 构建 23

客户端 `0.10.5+23` 通过应用及 Remote 静态分析、184 项 Flutter 测试、20 项插件测试和 6 项发布测试。重建通信库后的 78 个 Dart 文件与工程一致。

- **中继租约对照**。两版使用相同的本机回环环境。模拟服务端只在原中继数据通道已关闭且客户端仍请求续租该中继时返回 `CONNECTION_NOT_FOUND`，没有预设断开时刻。分别在第 3 秒和第 28 秒发起 Relay → P2P 后，旧版连接分别在第 25.017 秒、第 49.996 秒断开。新版两组都没有续租旧中继，原连接保持到第 65 秒，读请求正常。初始直连和只支持中继的对照组都保留了续租。这验证了客户端对上述条件的处理，托管服务端的内部判断和用户实际网络仍需观察。
- **[Android 14 原生 WebRTC 回环](screens/tide-v105-recovery.png)**。使用[独立测试入口](../app/tool/direct_smoke.dart)和模拟服务端。Relay → LAN 后第 26、51、56、65 秒读取成功，连接实例与订阅代次相同，测试消息 192 KiB 原样回传一次。
- **[网络切换](../app/test/network_handover_test.dart)**。覆盖清除旧网络冷却、健康线路不重建、等待身份确认、原生握手卡住、能力查询卡住、等待就绪信号、手动重试和丢弃迟到响应。另用[测试时钟](../app/test/recovery_timing_test.dart)核对前台事件合并和后台换网只处理一次。
- **[会话反馈](../app/test/chat_connection_test.dart)**。短暂读取错误静默恢复，重读成功清除提示，真实业务错误保留。发送前校验期间切换连接不会提交原稿，已发送但回执丢失则提示核对，重连后不会自动重发。

## 下载帆船 · 构建 22

- 附件与更新面板共用[下载进度](../app/lib/download_progress.dart)。[绘制测试](../app/test/download_progress_test.dart)检查普通和紧凑两种高度下前帆的起点、中点和终点，未知总量时保持居中。普通、紧凑、深色大字、总量未知和减少动画共 55 帧。减少动画时，相同进度的画面逐字节一致。
- Android 14 模拟器用分块传输样例验证[手机](screens/tide-v104-download.png)和[展开尺寸的深色大字界面](screens/tide-v104-wide.png)。中途取消后没有残留半成品。未测实体设备的帧率。

## 附件复用与下载 · 构建 21

- 在 Android 14 模拟器上用正式签名 APK 从 0.10.2 覆盖升级到 0.10.3。离线体验中打开 Markdown 附件，预览没有写入公共文件。点「另存为」后取消能返回预览。两次点下载箭头后，系统下载目录只保留一个 228 字节的同名 Markdown 文件，第二次[提示已有副本](screens/tide-v103-saved.png)。从「关于潮信 → 连接与隐私」清除缓存后该文件仍在。
- [缓存测试](../app/test/attachment_cache_test.dart)覆盖重建缓存实例、隔离不同电脑和会话、重复打开、过期和损坏、并发读取、取消、额度清理、保护草稿和读取中的文件。工作区的版本变化、失去访问权限与缺少版本分别处理。[本地中继回环](../app/test/relay_test.dart)在模拟主机上分别读取工作区文件、上传附件和图片，连续打开两次，每项只传输一次正文。重新生成通信库后，78 个 Dart 文件与工作区相同。
- 独立 Android 14 模拟器使用测试文件和实际 Android 文件接口。仅预览不产生公共文件。重复保存只产生一个文件。清除私有缓存、禁用测试主机的正文传输后，仍能恢复原文件。修改公共副本但保留长度后，客户端拒绝复用。恢复传输再保存，原修改保留，新文件由系统命名。取消 25.42 MB 的模拟传输后，无残留临时目录。
- [进度测试](../app/test/download_progress_test.dart)覆盖小数、已收字节上限、未知总量和减少动画。[手机](screens/tide-v103-download.png)及[深色大字展开屏](screens/tide-v103-wide.png)截图来自 Android 14 模拟器和测试数据。另用 Flutter 测试时钟检查五组共 55 帧，不代表物理设备上的实际帧率。

## 工作区与重连过渡 · 构建 20

- Android 14 独立模拟器从正式版 0.10.1 打开「检查更新」，经腾讯云 CDN 下载 0.10.2。首次允许安装来源后点「继续安装」，在系统确认页覆盖安装。设备上的 APK 和签名清单摘要一致。[再次检查](screens/tide-v102-current.png)显示已是最新版本。安装后的离线体验里，从输入消息到[选择工作区并发送](screens/tide-v102-android.png)再进入对应对话，消息只出现一次。
- [工作区测试](../app/test/workspace_test.dart)覆盖首次选定、取消、连点、重启、各电脑和账号隔离、仅在首次发送成功后记忆、写入失败、文字或附件草稿、目标删除和选择面板内的实时变化。模拟通信层检查 `session/create` 只发出一次，包含指定 `workspaceId`，第一条消息也只提交一次。用 Flutter 渲染[选择面板](screens/tide-v102-workspace.png)，检查普通屏和深色窄屏大字号。
- 在临时 DSH 主机上创建工作区和会话，检查列表、工作区归属和订阅。删除另一个临时工作区后用原 ID 创建会话，主机返回 `workspace/not-found`。未修改日常工作区或调用真实模型。
- [重连测试](../app/test/recovery_test.dart)暂停连接握手，模拟后台停留 5 分钟、返回前台、等待 3 秒和 12 秒、手动重试与恢复。确认只有一次握手，保留草稿且未自动发送。[界面测试](../app/test/transfer_test.dart)覆盖[恢复进度](screens/tide-v102-recovering.png)、[等待较久](screens/tide-v102-slow.png)以及终止状态立即显示登录入口。时序来自 Flutter 测试时钟，不代表真实网络恢复所需的时间。

## Android 更新与会话稳定性 · 构建 18 和 19

- Android 14 模拟器上使用同一签名的测试客户端（0.10.0-rc.3，版本码 2017）。首次按系统指引允许安装来源，并在安装确认页取消。未配对时从「关于潮信」检查 [CDN 正式清单](https://cdn.idealclover.cn/projects/dsh-tide/production/android.json)，[发现 0.10.1](screens/tide-v10-available.png)，点击「下载并安装」。下载和校验完成后自动进入[系统确认页](screens/tide-v10-installer.png)，确认后安装 0.10.1（版本码 2019）。设备上的 APK、发布产物和 CDN 清单三者的 SHA-256 一致，重启应用后[再次检查](screens/tide-v10-current.png)显示已是最新版本。旧版没有这个入口的用户需要手动安装本次更新。
- [6 项离线发布测试](../tools/test_publish_android.py)覆盖新旧版本切换、重复执行、文件改动、并发发布、CDN 校验失败后保留旧清单，以及拒绝降级或替换同一版本。
- [版本测试](../app/test/updates_test.dart)验证错误签名、错误包名、URL 越界、过大的清单、错误文件大小和摘要、取消下载、手动检查、一天一次的自动检查、跳过当前版本、拒绝来源授权和后台完成后等待操作。界面检查覆盖[普通屏](screens/tide-v10-update.png)和[深色窄屏](screens/tide-v10-update-dark.png)。
- [连接测试](../app/test/direct_recovery_test.dart)覆盖前台 LAN 快速重试、抖动时限流、慢探测期间持续收到消息、后台停止探测，以及交接失败不重发。[中继测试](../app/test/relay_test.dart)验证连接真正停止响应时恢复会话和附件草稿。重建通信库的 78 个 Dart 文件与工作区相同。
- [会话回放](../app/test/session_flow_test.dart)模拟持续增加消息和拉长回复，检查阅读中的消息坐标不变，返回后显示最新内容。另测插队消息不会同时显示为下一轮排队，主动重复发送相同文字仍是两条，以及附件和切换记录在没有后续用户消息时的排序。[窄屏预览](screens/tide-v10-steer.png)
- 仅打包 Android 直装版，签名证书与上版相同，新增权限仅请求系统安装。发布脚本从腾讯云 CDN 读回 APK 和 JSON 并核对摘要。[通知渠道调研](android-notifications.md)不涉及额外权限或后台保活实现。

## 思考等级同步 · 构建 17

- [跨端测试](../app/test/desktop_effort_test.dart)使用 Remote 客户端和模拟主机。从电脑切换同一模型的档位，打开的面板从[最高](screens/tide-v91-effort.png)切至[低](screens/tide-v91-effort-updated.png)，草稿保留。覆盖清除档位、延迟返回的旧设置、后台期间漏收事件和未指定模型的外部助手。检查了[窄屏运行中输入栏](screens/tide-v91-narrow.png)。
- [模型偏好](../app/test/effort_test.dart)覆盖原生服务商区分、禁用档位、模型默认值、明确重置和发送前校验。首页「沿用电脑」只预览电脑上次选择，不会因打开面板而自动切换助手或写入设置。
- [隔离主机联调](../app/tool/host_smoke.dart)用真实 Together 读取临时模型偏好，通过 `session/control` 收到同一 Codex 模型的高强度与清除强度事件。没有调用实际模型或修改个人会话。

## 思考强度与直连恢复 · 构建 16

- [思考强度](../app/test/effort_test.dart)覆盖原生模型、新建与已有会话、默认档位、失效选项和发送前的跨端变更。隔离 DSH 主机用本地 Codex 测试程序公布三个档位，通过 Together 在同一会话选择高强度、读回并恢复默认。测试没有向实际模型发送消息。
- [设置](screens/tide-v9-notifications.png)中的问号可以独立展开、收起说明，不请求系统权限。权限拒绝后仍显示处理办法。检查了 [390 像素浅色](screens/tide-v9-effort.png)和 [320 像素深色大字号](screens/tide-v9-effort-dark.png)的模型面板。
- [原生回环](screens/tide-v9-recovery.png)使用 Android 临时模拟器和隔离测试入口。主动丢弃手机端的候选回调后，客户端能从当前连接的本地描述补取候选，从 Relay 切至 LAN。保持同一个连接会话，192 KiB 数据完整回传一次。该实验不代表所有网络环境都能直连。
- [候选补取测试](../app/test/local_ice_test.dart)验证候选去重、延迟回调和关闭后的清理。[恢复测试](../app/test/direct_recovery_test.dart)覆盖无可用候选时释放探测连接、保留中继并再次升级。重新生成通信库后，78 个 Dart 文件与工程逐字节相同。

## 会话和通知 · 构建 15

- [会话测试](../app/test/session_flow_test.dart)按电脑记录的顺序，用示例文字回放 Codex 切换到 DeepSeek Harness、消息入队、取走、上下文压缩和写入历史的过程。客户端在 `session/follow` 收到取走事件后展示正文，测试时钟前进 125 秒后仍能看到。正式消息到达后，临时气泡消失，只留一条正文。
- [隔离主机脚本](../app/tool/host_smoke.dart)在临时 DSH 会话中切换 Codex、Antigravity CLI 和 DeepSeek Harness，再订阅会话。首次快照恢复三次切换，实时订阅收到随后两次切换。重置 Codex 的模型没有生成多余记录。此步骤没有发送模型请求。
- [队列操作](screens/tide-v8-queue.png)覆盖下一轮发送、本轮插队、修改、取消和另一台设备抢先改写，检查请求的会话和消息 ID，确保不发送停止本轮的指令。独立会话隐藏队列入口。窄屏布局沿用[附件键间距测试](../app/test/transfer_test.dart)。
- [通知测试](../app/test/alerts_test.dart)覆盖默认关闭、权限被拒绝、首次同步、手动标未读、重复事件、当前会话静默、读后撤回、跨电脑隔离和点击跳转。[前台提醒](screens/tide-v8-alert.png)可以上滑收起。在 Android 14 临时模拟器，用本地测试入口验证原生授权、系统通知和点击进入目标会话。iOS 模拟器检查了启动页。未在 iOS、鸿蒙真机验证系统通知，也没有验证长时间后台保活。
- Android 14 ARM64 临时模拟器从 2014 覆盖安装到 2015，两版发布签名证书一致。HarmonyOS 发行 HAP 和 APP 均通过 DevEco 的 `verify-app` 签名校验。
- 海浪动效以 390 × 844 逻辑像素、每步 40 毫秒采样，普通与减少动效各 129 帧。减少动效模式的连接等待画面保持不变，随后直接切到首页。该项检查不测量真机帧率。

## 直连恢复 · 构建 14

- 在 Android 14 ARM64 模拟器上，从 2013 覆盖安装到 2014，校验发布签名、启动页和离线首页。
- [连接测试](../app/test/direct_recovery_test.dart)模拟 P2P 失败后走 Relay、前台探测、TURN 回升、迟到的候选和取消、主机拒绝、不支持升级和异常回执。跨线路传输时核对握手次数、连接实例、订阅事件顺序、待确认消息的实际执行次数和草稿内容。丢失交接回执时，排队的消息不会自动重发。
- [调度测试](../app/test/recovery_timing_test.dart)检查后台停止、手动提前、前台重试和成功后停止。使用测试时钟，独立于真实套接字测试。
- [Android 原生回环](screens/android-direct-recovery.png)和 [iOS 联调](screens/ios-direct-recovery.png)均在同一个会话中从 Relay 切到 LAN，并完整回传 192 KiB。iOS 另用已安装的 Remote 0.6.12 主机连接组件与临时账号、回环网关和测试回显端点验证，主机确认了换线。跨公网 P2P 和 TURN 的线路状态使用模拟数据，没有用用户账号跨运营商实测。

## 连接与会话

| 项目 | 测试结果 |
| --- | --- |
| [隔离主机](../app/tool/host_smoke.dart) | 分别测试只装潮信、同时启用 Remote 和 Together 的环境。Remote 正确识别潮信的[三个只读接口](guide.md#2-确认手机读取权限)。工作区、标题、已读状态、会话订阅、绑定和下载均通过检查。 |
| [分页与搜索](../tools/plugin.test.mjs) | 用 10,000 条合成摘要检查同时间排序、插入新会话后翻页、跨页去重、归档和访问权限。每页最多 30 条，「接下来」候选最多 12 条近期与 4 条额外置顶。已在列表的会话只引用 ID，不改变游标。 |
| [手机列表](../app/test/protocol_test.dart) | 滚动后从 30 条增至 60 条，能搜到第 9,877 条。并发请求、重试和过期响应处理符合预期。手机不请求 `session/list`，电脑仍需建立索引。此测试不衡量真实万条会话的加载速度。 |
| [Agent 与模型](../app/test/selection_test.dart) | 测试环境注册了 9 个外部 Agent，手机只列出电脑检测可用的 4 个。已验证 DSH、Codex、Antigravity CLI 间的切换、模型 ID 回读、恢复默认、置顶和取消置顶。 |
| [慢速模型和额度请求](../app/test/model_latency_test.dart) | 在目录返回前切换助手、额度返回前选定模型，以及切换后才收到前一助手的额度。标题位置不变，迟到的结果不会覆盖当前面板或重新打开它。 |
| [额度与安全存储](../app/test/platform_test.dart) | 检查过期和异常数据、主额度优先、凭据重启读取和被替换的记录无法通过认证。隔离主机启动 Together 和测试 CLI，核对 5 小时与 7 天窗口以及余额过滤。 |
| [收藏](../tools/plugin.test.mjs) | 区分不同服务商的同名模型，排除重复和已禁用项。手机只收到可用模型的标识、显示名和必要的服务商信息，不能修改收藏。 |
| [断线恢复](../app/test/recovery_test.dart) | 重连后重新同步工作区、未读和列表，忽略迟到的旧响应。握手时连续唤醒不会重复连接。持续断线只显示[一条提示](screens/reconnect.png)。 |
| [加密回环](../app/test/relay_test.dart) | 模拟 Remote 服务和主机，检查 Relay 连接、模型选择和首条消息的顺序。故意不响应前台探测后，客户端重连并收到阅读状态，文字和附件草稿仍在，未重复发送。 |
| [WebRTC](../app/tool/rtc_smoke.dart) | 在 Android 和 [iOS 模拟器](screens/ios-rtc.png)内分别用两个节点收发二进制数据，均识别为 `lan`。P2P、TURN 和未知线路只检查了状态文案。 |

模型目录由测试 CLI 提供一条可见模型和一条隐藏模型。Together 读取后，潮信只收到可见项。DSH 多服务商选择由协议测试覆盖。测试未登录个人 CLI，也未向真实模型发送请求。

## 附件与授权

- **传输**：[隔离主机](../app/tool/host_smoke.dart)从会话历史和实时订阅中读到同一附件引用，分三段下载 560,000 字节，内容一致。另行验证了工作区文件读取。[回环测试](../app/test/relay_test.dart)将 1,700,000 字节分 26 段上传，逐段核对内容和偏移量。
- **权限**：[插件测试](../tools/plugin.test.mjs)覆盖越权读取、找不到原消息、取消、传输中撤权和末段校验失败。升级已有授权需要明确确认，检查状态不会修改设置。遇到额外权限或过时的授权请求时拒绝操作。
- **发送**：Android 模拟器通过[系统选择器](screens/android-picker.png)选取照片和文件，可从[待发列表](screens/android-staged.png)移除。离线检查了多文件、图文混发和前后台切换。[传输测试](../app/test/transfer_test.dart)另行验证模型拒收图片后改发文件、未确认送达时保留草稿。
- **预览和保存**：从[文件卡片](screens/android-sent.png)打开[图片](screens/android-image.png)、[文本](screens/android-text.png)、[Markdown](screens/android-markdown.png)和 PDF 的[第一页](screens/android-pdf.png)、[第二页](screens/android-pdf-two.png)。[另存](screens/android-saved.png)后，148 字节的副本与原文件的 SHA-256 一致。iOS 文件选择、快速查看、拍照和第三方应用打开文件未做真机验证。

## 界面与设备

在 HarmonyOS 6.0 手机模拟器上安装了签名 HAP，验证[首次连接](screens/harmony-welcome.jpeg)、离线首页、选择 Codex、[原地展开两个额度窗口](screens/harmony-quota.jpeg)。通过系统文件选择器添加一份 10,820 字节的 PDF，在[离线会话](screens/harmony-attachment.jpeg)发送并另存到 Documents，两个文件的 SHA-256 一致。HAP 和 APP 均通过 DevEco `verify-app`。尚未在鸿蒙真机验证扫码配对、实拍、系统登录和远程中继。

在 390 × 844 的 Flutter 画面中逐帧复核了模型面板。切换前后标题、默认模型文字、分隔线位置相同。运行状态在 51 帧中呈现 40 种波形，减少动效时保持静止。切换列表状态保留手动选过的建议。额度样例只用于离线体验。

Android 模拟器从 `0.5.1`（2010）升级至 `0.6.0`（2011），再覆盖安装构建号 2012。本次从 2012 覆盖安装到 `0.7.0`（2013），应用标识和签名一致。用[深色模式](screens/tide-v7-running.png)检查三个状态标签、保留当前建议、[展开额度](screens/tide-v7-quota.png)和切换助手。构建号 2012 将[附件按钮](readme/attach.png)移至发送键左侧，早期截图中的位置不同。

| 界面 | 检查内容 |
| --- | --- |
| 首页 | [待处理请求和建议](screens/android-home.png)、[上滑展开](screens/android-scrolled.png)、返回顶部后恢复输入和草稿。 |
| 待回复 | 直达[指定问题](screens/android-reply.png)，收起后保留[会话卡片](screens/android-chat.png)，[提交后](screens/android-answered.png)卡片消失。覆盖同会话多题、撤回和分栏重开。提交后截图沿用上一版。 |
| 会话 | [选择 Agent 和模型](screens/android-models.png)、[跨 Agent 收藏](screens/android-favorites.png)、[会话操作](screens/android-actions.png)、[原地展开工具详情](screens/android-steps.png)。新会话首次发送前不创建记录，续聊不改变首页筛选。 |
| 长按 | [工作区、会话归属和执行助手](screens/android-long-press.png)分行显示。覆盖 [DSH 直接执行](screens/android-long-press-dsh.png)、委托 Codex 和独立 Codex 会话。 |
| 折叠屏布局 | 调整模拟器窗口检查[分栏](screens/fold-chat.png)、[直接回复](screens/fold-reply.png)、[全屏](screens/fold-full.png)和[折回窄屏](screens/phone-continued.png)。Flutter 测试覆盖折痕、输入法、大字和草稿保留。 |
| Android | [浅色](screens/android-home.png)、[深色](screens/android-night.png)和[键盘弹出](screens/android-keyboard.png)时检查系统栏。状态栏、顶栏与底部导航区底色一致，浅色为 `#FCFDFD`，深色为 `#0D1B22`。 |
| iOS | 用 iPhone 17 Pro 模拟器确认新版可[冷启动进入欢迎页](screens/tide-v7-ios.png)。此前已检查[首次连接](screens/ios-welcome.png)、[离线首页](screens/ios-home.png)和[深色大字](screens/ios-dark-large.png)。模拟器包默认进入连接流程。 |

<details>
<summary>动效、配色与图标检查</summary>

- [开屏测试](../app/test/entrance_test.dart)覆盖快速恢复、慢连接、首次同步和重试。用测试信号控制[连接等待](screens/entrance.png)、[下拉刷新](screens/refresh.png)和[会话加载](screens/loading.png)。390 × 844 逻辑像素画布在普通模式记录 317 帧，减少动效时取样 24 帧，不代表真机帧率。
- 普通模式下，深潮青按钮与白字对比度约 5.50∶1，浅薄荷选中态约 4.67∶1。长按面板的三枚图标在两倍渲染时，可见图案宽度均为 20 像素。
- [应用图标](branding/tide.png)和 [SVG](branding/tide.svg)采用 G3「摇尾」。iOS 的 1024 × 1024 不透明 PNG 与选稿逐字节一致，SHA-256 为 `2ed0c62abb9e672083cff1f806de970096612da4ecb6afc1448757fdefad639d`。
- [图标测试](../app/test/tide_mark_test.dart)检查 26、35、80 逻辑像素下的鲸身、五官、水花、白浪与圆角。Android 圆形遮罩保留五官。管理页使用完整图标，插件列表使用[透明图形](../plugin/icon.svg)，单元测试核对两者的路径和颜色。

</details>

## 复现方法

1. 在 [app](../app/) 下执行 `flutter pub get`、`dart analyze` 和 `flutter test`。
2. 按[构建说明](guide.md#android-和完整插件包)打包，在仓库根目录执行 `TIDE_DISTRIBUTION=1 node --test tools/plugin.test.mjs`。在 macOS 上执行 `swift tools/icons.swift --check` 比对图标资源。
3. 在 macOS 上使用 DSH Desktop 提供的 `dsh` 启动器。打包后，在 `app/` 下执行 `dart tool/host_smoke.dart --plugin`。完整联调需将 `TIDE_TEST_TOGETHER` 和 `TIDE_TEST_REMOTE` 分别指向已安装的插件目录。脚本使用临时存储和本机回环地址，结束后清理。
4. 在独立模拟器的 `app/` 工程中执行 `flutter run -t tool/rtc_smoke.dart` 检查 WebRTC，再执行 [直连恢复测试](../app/tool/direct_smoke.dart) `flutter run -t tool/direct_smoke.dart`。后者使用临时账号和两端原生 WebRTC，不连接个人电脑。正常应用入口是 [lib/main.dart](../app/lib/main.dart)。
