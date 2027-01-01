# 潮信 · Flutter 客户端

[运行与构建](../docs/guide.md#从源码运行) · [工作原理](../docs/architecture.md) · [测试记录](../docs/verification.md)

应用从 [main.dart](lib/main.dart) 启动。[Desk](lib/desk.dart) 通过 [Remote 协议库](../packages/) 连接电脑，订阅会话、工作区和阅读状态的变化。

| 功能 | 代码入口 |
| --- | --- |
| 连接与恢复 | [配对与登录](lib/connect.dart)、[前台恢复直连](lib/direct_recovery.dart)、[开屏](lib/entrance.dart)、[鲸鱼动画](lib/whale.dart)、[重连提示](lib/recovery.dart) |
| 首页 | [会话列表](lib/feed.dart)、[分页](lib/catalog.dart)、[下拉刷新](lib/refresh.dart)、[本机建议](lib/next_step.dart) |
| 会话 | [对话与审批](lib/chat.dart)、[待回复](lib/pending.dart)、[工具调用](lib/tools_view.dart) |
| Agent 与模型 | [输入栏](lib/composer.dart)、[选择面板](lib/models_sheet.dart)、[只读收藏](lib/favorites.dart)、[Together](lib/together.dart) |
| 附件 | [选择](lib/pick_files.dart)、[发送](lib/outgoing.dart)、[下载](lib/files.dart)、[预览](lib/file_view.dart) |
| 布局 | [窗口宽度与折痕判断](lib/adaptive.dart)、[单栏与分栏导航](lib/home.dart) |

首页按 Agent 筛选会话、待处理请求和建议，不会切换执行助手。新建会话和续聊都从输入栏打开同一个选择面板。切换状态标签保留「接下来」。[额度窗口](lib/quota.dart)只显示电脑实际提供的余量。

[鸿蒙构建](../docs/guide.md#harmonyos)复用本目录的页面和协议。[原生桥接](../platforms/harmony/ohos/entry/src/main/ets/entryability/EntryAbility.ets)处理扫码、文件、系统安全存储、网络变化和消息通知。
