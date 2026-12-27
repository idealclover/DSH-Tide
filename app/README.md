# 潮信 · DSH-Tide 0.6.0

[应用入口](lib/main.dart) · [构建说明](../docs/guide.md#从源码运行) · [同级协议库](../packages/)

首页通过 [Desk](lib/desk.dart) 订阅主机事件。[分页目录](lib/catalog.dart) 每次获取最多 30 条会话。[模型面板](lib/models_sheet.dart) 按助手读取可用模型。[布局与助手筛选](lib/adaptive.dart) 根据可用宽度和铰链信息在单栏与左右分栏间切换。列表筛选只改变可见会话，输入框的助手选择才影响执行者。详情页通过 [tools_view.dart](lib/tools_view.dart) 汇总工具过程。

[收取文件](lib/files.dart)与[预览](lib/file_view.dart)按用户操作加载，使用主机的会话引用和工作区文件接口。[发送](lib/outgoing.dart)按目标会话暂存，附件选择和导出通过 Android 与 iOS 的系统文档选择器完成。[下拉刷新](lib/refresh.dart)共用系统刷新手势，重连状态见[连接提示](lib/recovery.dart)。

[开屏](lib/entrance.dart)随连接和首批会话更新，使用 [G3 分层绘制](lib/whale.dart)。[待回复](lib/pending.dart)在首页和详情页共用，只有明确点选的提问会进入答题面板。

[推荐](lib/next_step.dart)只使用本机已收到的摘要和连接内的使用轨迹。[列表](lib/feed.dart)上滑收起非必要内容。[新建和续聊](lib/composer.dart)共用一个 [助手与模型面板](lib/models_sheet.dart)，[收藏](lib/favorites.dart)只读同步自当前电脑的 Together。
