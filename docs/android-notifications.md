# 潮信 · 个人开发者的 Android 消息通知方案

调研日期为 2026 年 12 月 28 日。范围为个人开发者签名直装的 Android 版。厂商准入和消息分类会变化，接入前要用实际包名和实名主体复核控制台。

## 建议

潮信里执行任务的是电脑。**选中需要通知的事件后，让电脑发一条提醒，手机点开才重新连接读取内容。** 这比让每一台手机整天维持一条 DSH 连接更适合潮信。

当前客户端在前台显示轻提示，切到后台后可以通过现存连接收到事件并发出系统通知。系统挂起进程、断开网络或电脑休眠时，不能保证即时送达。本次没有新增后台服务、自启动、忽略电量优化、厂商 SDK 或远程推送凭据。

个人使用可以先选两条路。

- **有 Google 服务的设备**优先试用 FCM。先用一个自有 Firebase 项目跑通注册、令牌轮换、后台通知点击和退出解绑。Android 客户端依赖 Google Play 服务环境，网络还得实际可达。国内无 GMS 的手机不应以此作为唯一通道。[Firebase Android 接入条件](https://firebase.google.com/docs/cloud-messaging/android/get-started)和[后台通知行为](https://firebase.google.com/docs/cloud-messaging/android/receive-messages)
- **无 GMS、暂时不上架的设备**优先做可选的电脑端通知出口。如果自己愿意装 ntfy，先用电脑端向有访问控制的私有主题发通知，手机端用 ntfy 接收。若希望通知点开直接进入潮信的指定会话，再实现 UnifiedPush 客户端注册和通知路由。手机需要可用的分发器，分发器也受网络和后台限制。自建服务不等于系统级免保活。[UnifiedPush 分发器](https://unifiedpush.org/users/distributors/)、[ntfy 手机端说明](https://docs.ntfy.sh/subscribe/phone/)和[发布与认证](https://docs.ntfy.sh/publish/)

## 厂商通道准入

下表是对主流渠道公开接入资料的交叉核对，侧重面向普通用户的生产权限。开通测试权限不等于可以发正式消息。涉及的开发者身份与上架要求可对照[极光厂商通道参数申请指南](https://docs.jiguang.cn/jpush/client/Android/android_3rd_param)、[阿里云厂商上架要求参考](https://help.aliyun.com/zh/document_detail/2874047.html)和[腾讯云移动推送 FAQ](https://cloud.tencent.com.cn/document/faq/548/36674)。

| 通道 | 个人直装版的可行性 | 开发者实际要做的事 |
| --- | --- | --- |
| FCM | 个人可以使用，无需上架 Google Play | 创建自己的 Firebase 项目，给 Android 应用注册对应包名。在受信服务端发送，客户端维护令牌并取得用户的通知授权。 |
| 华为 HMS Push Kit | 个人可尝试，无需公开上架 | 在华为开发者联盟实名，创建 Android 应用，上传签名 APK 和证书指纹，申请开通 Push Kit。官方 FAQ 说明仅启用推送可先将 APK 存为草稿。还要核对具体消息分类和额度。[华为 FAQ](https://developer.huawei.com/consumer/en/doc/hms-guides/push-faq-v4/) |
| 魅族 | 接入指南列为支持个人，无需上架 | 在 Flyme 侧创建应用，核对可用的推送权限及机型覆盖。有实际设备需求再做。 |
| 荣耀 | 综合接入指南要求企业账号，通常无需公开上架 | 个人认证的应用管理范围受限，不建议把它放在第一期。[荣耀实名认证说明](https://developer.honor.com/cn/doc/guides/100619) |
| 小米 | 普通生产通道要求企业账号和上架 | 小米已明确关停未上架应用的推送权限。非公开分发另有企业资格条件，普通个人直装不适用。[小米公告](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=2057) |
| OPPO | 生产通知栏推送通常要求企业账号和软件商店上架 | 未上架的测试权限有设备与消息类型限制。[OPPO 接入说明](https://cloud.tencent.com.cn/document/product/548/36658)和[测试权限说明](https://help.aliyun.com/zh/document_detail/2860774.html) |
| vivo | 生产通道通常需要企业账号及上架 | 先有应用商店资质，再申请正式消息通道和消息分类。参见上方厂商准入资料。 |

聚合服务可以统一接入和发送，但厂商通道仍需在各家平台申请并配置凭据。第三方自建长连接在无厂商通道时，仍依赖进程能运行。腾讯云 [TPNS 价格页](https://cloud.tencent.com/document/product/548/36648)注明已停止向新用户售卖。现有 COS 和 EdgeOne 只负责静态更新文件，不需要为通知再开通它们。

## 哪些保活方式合适

| 方法 | 适合潮信的用途 | 边界 |
| --- | --- | --- |
| 现有 Remote 连接 + 本地通知 | 前台、短暂切出、设备仍允许网络时 | [Doze](https://developer.android.com/training/monitoring-device-state/doze-standby) 会限制网络。不能承诺锁屏后一直实时。 |
| 用户主动启动的限时前台服务 | 例如点「关注本轮」，显示持续通知，任务完成、断连超时或用户点停止就结束 | 需要单独论证前台服务类型和用户可感知的任务。不应仅为保活而冒用其他类型。[前台服务使用原则](https://developer.android.com/develop/background-work/services/fgs)和[服务类型](https://developer.android.com/develop/background-work/services/fgs/service-types) |
| WorkManager | 可选的低频补漏、重试解绑、令牌同步 | [周期任务](https://developer.android.com/reference/androidx/work/PeriodicWorkRequest)最小间隔 15 分钟，实际可能更晚，不适合即时审批。 |
| 厂商系统通道 | 进程不在时，发送用户明确订阅的待回复或任务完成提醒 | 取决于设备、网络、分类、额度及系统设置。[Android 13 起](https://developer.android.com/develop/ui/compose/notifications/notification-permission)新安装应用需要申请通知权限。 |

Android 14 起需要正确声明相应前台服务类型。`remoteMessaging` 用于跨设备的文本消息连续性，不能把任何长连接都当作这类服务。面向 Android 15 及以上时，`dataSync` 前台服务在后台还有[每 24 小时合计 6 小时的上限](https://developer.android.com/develop/background-work/services/fgs/timeout)。用户[强行停止应用](https://developer.android.com/about/versions/15/behavior-changes-all)后应尊重停用意图，不尝试偷偷复活。滑掉最近任务、系统回收进程和强行停止应分别测试。

## 后续接入设计

1. 用户主动选择通知渠道、电脑和事件类型。建议优先开放「需要我回复」「需要我批准」，完成与失败可独立开关。提供测试通知、免打扰和一键关闭。未授权时不进行设备注册。
2. 复用 DSH 的会话状态和待处理请求，在电脑上判断是否仍未读、是否已由其他设备回答。电脑离线时不承诺产生事件。本机 Remote 0.6.12 已有 `attention.signal.v1` 摘要信号，不能据此假定现有服务端具备替潮信投递的应用凭据。
3. 如需统一发送，可用受控的 HTTPS 服务管理设备注册、换机、密钥和解绑。服务端凭据不进 APK，推送消息只携带短时有效的随机事件标识、类型和过期时间。账号、电脑、工作区路径、文件名和消息正文不进入通知负载。提醒点开后通过已配对的 Remote 会话重新鉴权，不允许从通知直接批准工具调用。
4. 同一事件只提醒一次。手机端让本地通知和远程通知共享去重键，在已读、审批结束或切换账号时撤回或作废。无 GMS 设备默认不加载 Google 通道。禁止空白通知、无声播放、自动申请电池白名单、隐藏式自启动和心跳闹钟。
5. 上线前至少覆盖屏幕点亮、锁屏、Doze、省电模式、后台回收、用户强停、网络切换、关闭通知、电脑断开、双设备同时阅读和注销重绑。以实际送达率、延迟和 8 小时待机耗电决定是否值得增加某个 SDK。
