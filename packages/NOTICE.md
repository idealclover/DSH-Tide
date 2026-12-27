# 协议库和图标

潮信使用 [dsh-Go](https://github.com/idealclover/dsh-Go) 的纯 Dart 通信代码子集，版本为 `9a2c6fe1f1323c2e1cf013cd44e453a0ef8190f2`。原项目为 [DSH Go](https://github.com/ccch1mneyyy/dsh-go)。保留 [GNU AGPL v3](LICENSE) 和[原始第三方说明](THIRD_PARTY_NOTICES.md)。上游的手机控制、语音、终端和游戏等模块没有包含在潮信中。

- [dsh_client](dsh_client/) 包含会话、消息和订阅等所需的依赖。通过 [protocol.py](../tools/protocol.py) 生成收窄的库入口，排除不需要的 SQLite 组件。为连接恢复加入 `retryWaitingConnection`，仅提前执行已经排期的重试。SDK 约束适配 Dart 3.9。
- [dsh_remote](dsh_remote/) 保留上游配对、凭据接口、握手、隧道及重连实现，为 DSH 0.3 增补 `sessionStatus/follow`、`sessionStatus/mark`、`tideMobile/page`、`tideMobile/models` 和 `tideMobile/attachment` 的本地分流声明，由主机执行授权检查。为原有工作区上传协议增加按文件偏移分段读取的入口，沿用原本的接收确认和中止逻辑。[ds-harness-remote 许可](dsh_remote/LICENSE-ds-harness-remote)。
- [WebRTC 数据通道适配](../app/lib/webrtc_peer.dart) 来自同一版本的 dsh-Go 移动端，使用 flutter_webrtc 1.6.3 和 [WebRTC SDK](../app/assets/WEBRTC_LICENSE)。格式与大括号按本项目规范调整。只收发二进制数据，不创建媒体轨道。
- [回环测试支持](../app/test/support/) 和 [配对测试](../app/test/device_pairing_flow_test.dart) 来自同一上游版本，后者改用 Flutter 测试入口。
- [引擎图标](../app/assets/agents/) 来自 [DSH Together](https://github.com/shkzhang/dsh-together) 版本 `d52e18880bc0b1950391ae926eeab04f66b5a4d8`。[许可](../app/assets/TOGETHER_LICENSE) 与[品牌署名](../app/assets/AGENT_NOTICES.md) 一并保留，商标仅用于识别各自产品。应用图标按 [原创矢量绘制脚本](../tools/icons.swift) 输出，海岸场景在 [coast.dart](../app/lib/coast.dart) 实时绘制。
- 使用上述 dsh-Go 版本执行 `python3 tools/protocol.py /路径/dsh-Go` 可以重建协议子集。Flutter 的实际依赖版本见 [pubspec.lock](../app/pubspec.lock)。


作者头像沿用 idealclover 的 Homepage-Breeze 个人主页资源。作者主页和打赏链接分别指向 [idealclover.cn](https://idealclover.cn/) 和 [donate.idealclover.cn](https://donate.idealclover.cn/)。
