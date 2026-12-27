# 潮信 0.6.0 测试记录

[返回首页](../README.md) · [使用与构建](guide.md) · [工作原理](architecture.md) · [复现方法](#复现方法)

客户端 `0.6.0+12` 通过静态分析和 84 项 Flutter 测试。电脑端通过 16 项插件测试，33 项图标资源与生成结果一致。

主机测试使用隔离的 DSH `0.3.0-rc.4`、Remote `0.6.12` 和 Together `0.1.28-beta.1+custom.1`。手机界面在 Android 14 ARM64 和 iPhone 17 Pro 模拟器上检查，截图和视频使用测试数据。

**尚未验证**：个人账号公网连接、跨 NAT 直连、真实 TURN 中继、实体折叠屏和 iPhone 真机。未在日常 DSH 窗口操作授权按钮或核对管理页的深浅色外观。iOS 真机包未签名。

## 连接与会话

| 项目 | 测试结果 |
| --- | --- |
| [隔离主机](../app/tool/host_smoke.dart) | 分别测试只装潮信、同时启用 Remote 和 Together 的环境。Remote 正确识别潮信的[三个只读接口](guide.md#2-确认手机读取权限)。工作区、标题、已读状态、会话订阅、绑定和下载均通过检查。 |
| [分页与搜索](../tools/plugin.test.mjs) | 用 10,000 条合成摘要检查同时间排序、插入新会话后翻页、跨页去重、归档和访问权限。每页最多 30 条，额外的置顶摘要不超过 4 条，不影响翻页。 |
| [手机列表](../app/test/protocol_test.dart) | 滚动后从 30 条增至 60 条，能搜到第 9,877 条。并发请求、重试和过期响应处理符合预期。手机不请求 `session/list`，电脑仍需建立索引。此测试不衡量真实万条会话的加载速度。 |
| [Agent 与模型](../app/test/selection_test.dart) | 测试环境注册了 9 个外部 Agent，手机只列出电脑检测可用的 4 个。已验证 DSH、Codex、Antigravity CLI 间的切换、模型 ID 回读、恢复默认、置顶和取消置顶。 |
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

Android 模拟器从 `0.5.1`（2010）升级至 `0.6.0`（2011），再覆盖安装构建号 2012。应用标识和签名一致。构建号 2012 将[附件按钮](readme/attach.png)移至发送键左侧，早期截图中的位置不同。

| 界面 | 检查内容 |
| --- | --- |
| 首页 | [待处理请求和建议](screens/android-home.png)、[上滑展开](screens/android-scrolled.png)、返回顶部后恢复输入和草稿。 |
| 待回复 | 直达[指定问题](screens/android-reply.png)，收起后保留[会话卡片](screens/android-chat.png)，[提交后](screens/android-answered.png)卡片消失。覆盖同会话多题、撤回和分栏重开。提交后截图沿用上一版。 |
| 会话 | [选择 Agent 和模型](screens/android-models.png)、[跨 Agent 收藏](screens/android-favorites.png)、[会话操作](screens/android-actions.png)、[原地展开工具详情](screens/android-steps.png)。新会话首次发送前不创建记录，续聊不改变首页筛选。 |
| 长按 | [工作区、会话归属和执行助手](screens/android-long-press.png)分行显示。覆盖 [DSH 直接执行](screens/android-long-press-dsh.png)、委托 Codex 和独立 Codex 会话。 |
| 折叠屏布局 | 调整模拟器窗口检查[分栏](screens/fold-chat.png)、[直接回复](screens/fold-reply.png)、[全屏](screens/fold-full.png)和[折回窄屏](screens/phone-continued.png)。Flutter 测试覆盖折痕、输入法、大字和草稿保留。 |
| Android | [浅色](screens/android-home.png)、[深色](screens/android-night.png)和[键盘弹出](screens/android-keyboard.png)时检查系统栏。状态栏、顶栏与底部导航区底色一致，浅色为 `#FCFDFD`，深色为 `#0D1B22`。 |
| iOS | 检查[首次连接](screens/ios-welcome.png)、[离线首页](screens/ios-home.png)和[深色大字](screens/ios-dark-large.png)。模拟器包默认进入连接流程。 |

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
4. 在独立模拟器上测试 WebRTC：在 `app/` 下执行 `flutter run -t tool/rtc_smoke.dart`。正式应用入口仍是 [lib/main.dart](../app/lib/main.dart)。
