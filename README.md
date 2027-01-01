<h1 align="center">
  <a href="#46-秒看潮信" title="观看 46 秒宣传片">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/readme/header-night.png">
      <img src="docs/readme/header-day.png" width="100%" alt="潮信 · DSH-Tide — 手机连 DSH，DSH 连一切。">
    </picture>
  </a>
</h1>

<p align="center">
  <img src="docs/branding/tide.png" width="72" height="72" alt="潮信 · 摇尾小蓝鲸"><br>
  <strong>潮信 · DSH 轻量客户端</strong>
</p>

<p align="center">
  <a href="#46-秒看潮信">观看宣传片</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="docs/guide.md">使用指南</a> ·
  <a href="docs/architecture.md">工作原理</a> ·
  <a href="docs/guide.md#从源码运行">从源码运行</a>
</p>

**潮信（DSH-Tide）** 支持 Android、iOS 和 [HarmonyOS](docs/guide.md#harmonyos)。通过 [DSH Remote](https://github.com/liguobao/ds-harness-remote) 连上电脑，就能在手机上打开 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（DSH）中的工作区，继续之前的对话。

- 在首页查看任务进度，回答 Agent 的问题，处理审批请求。
- 用 DSH 0.4 [全文搜索](docs/guide.md#全文搜索)找回以前的提问和回复。索引留在电脑上，手机按需读取命中片段。
- 在手机上新建会话、收发图片和文件。已读状态与电脑同步。
- 在电脑上配置好 [DSH Together](https://github.com/shkzhang/dsh-together) 后，可在原会话里切换 Codex、Antigravity CLI 等 Agent，并选择对应的模型。助手提供额度时，点「默认模型」旁的圆环就能查看剩余额度。

## 46 秒看潮信

https://github.com/user-attachments/assets/8005e5a9-1fc9-40cf-a61c-014f2d7bafe4

<p align="center"><a href="https://cdn.idealclover.cn/projects/dsh-tide/production/tide-16x9-58ae0d0db14f.mp4">备用播放地址 · 1080p</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/answer-night.png">
    <img width="31%" src="docs/readme/answer-day.png" alt="从首页打开问题并作答">
  </picture>&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/result-night.png">
    <img width="31%" src="docs/readme/result-day.png" alt="查看对话和下载文件">
  </picture>&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/model-night.png">
    <img width="31%" src="docs/readme/model-day.png" alt="在会话中选择模型、查看 Codex 剩余额度">
  </picture>
  <br>
</p>

## 快速上手

**电脑装插件，手机装客户端，最后配对。** 电脑需要运行 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)。只想先看看界面，可以直接在手机客户端点「离线体验」。

### 1. 在电脑上安装插件

**Agent 安装和手动安装任选一种。** 想交给 Agent 安装，点代码块右上角的复制按钮，把整段话发给电脑端 DSH 里有插件管理权限的 Agent。[纯文本指令](plugin/INSTALL.txt)也随插件包一起提供。

```text
请在当前电脑的 DSH 中安装或升级「潮信」dsh-tide 1.0.0。
先用 plugin_manager 的 list_bundles 检查现状。已有同版就跳过安装，未启用的通过 set_bundle 启用。保留已有配置，不降级，不覆盖自定义版本。
需要安装时，下载以下两份文件，按文件名核对 ZIP 的 SHA-256，校验失败就停止。
https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/dsh-tide-plugin.zip
https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/SHA256SUMS.txt
将插件安全解压到持久目录，确认 dsh-tide/package.json 的名称和版本。以解压后 dsh-tide 目录的绝对路径为 target，调用 install_bundle 安装并启用。
检查并启用 DSH Remote（ds-harness-remote），缺少时通过插件管理器安装。仅在我需要切换外部助手时安装或启用 DSH Together（dsh-harness-together）。
复查并报告各插件版本、启用状态和是否需重启。没有管理工具就给我手动安装路径，不直接修改 DSH 配置。手机读取授权和扫码配对由我完成，不索取任何密码或配对码。
```

手动安装时，[下载电脑端插件](https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/dsh-tide-plugin.zip)，解压后打开 DSH 的「插件 → 添加插件」，选择解压得到的 `dsh-tide` 目录并启用。在潮信管理页检查必需的 DSH Remote。想切换 Codex 或 Antigravity CLI 时，另装 DSH Together，并在电脑上登录对应的 CLI。

### 2. 在手机上安装潮信

| 平台 | 安装方式 |
| --- | --- |
| Android | [下载 ARM64 APK](https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/DSH-Tide-arm64.apk)，也可在电脑端潮信插件里下载后传到手机。 |
| iPhone / iPad | 收到测试邀请后用 TestFlight 安装。开发者可用 [Xcode 签名运行](docs/guide.md#ios)。 |
| HarmonyOS | [鸿蒙安装与构建说明](docs/guide.md#harmonyos) |

[1.0.0 发布页、源码和校验文件](https://github.com/idealclover/DSH-Tide/releases/tag/v1.0.0) · [从源码运行](docs/guide.md#从源码运行)

### 3. 连接电脑

1. 在 DSH Remote 开启主机模式，按插件提示判断是否需要重启。回到潮信管理页，核对[读取权限](docs/guide.md#2-确认手机读取权限)后点「允许手机读取」。授权适用于所有已连接的 Remote 设备。
2. 在电脑的「DSH Remote → DSH Go」生成二维码，手机扫码并核对服务器与设备指纹，再把手机显示的八位码填回电脑。也可以用同一个 Remote 账号登录后选择这台电脑。

远程使用时，电脑需保持联网并运行 DSH，休眠后会断开连接。在「连接与设置」中开启[消息通知](docs/guide.md#消息通知)，连接期间有新回复、提问或审批时会收到提醒。应用被系统挂起或关闭后没有离线推送。[常见问题](docs/guide.md#常见问题)

点输入栏里的模型名，可以在同一个面板切换助手、模型和[思考强度](docs/guide.md#调整思考强度)。可选档位跟随电脑端的模型目录。

Android 直装版支持在「关于潮信」[检查更新](docs/guide.md#应用内更新)，用户确认后才下载。安装前校验清单签名、安装包和版本。系统保留最后的安装确认。

运行中的会话也可以继续发消息。点[「排队」](docs/guide.md#会话切换和发送队列)留给下一轮，点「插队」让助手在本轮下一步接收。排队消息可在输入栏上方修改或取消，插队消息直接显示在对话中。电脑端切换助手时，手机会显示切换记录。遇到长会话压缩，也能先看到电脑已经接收的正文。

## 为什么只连 DSH

![潮信通过 Remote 连接电脑上的 DSH。DSH 可直接调用模型，或通过 Together 调用外部 Agent。](docs/readme/architecture.svg)

- **数据优先**：不管用哪个 Agent，我都想在同一个地方找回对话。DSH 统一管理工作区、会话和阅读进度，换了设备也能接着聊。
- **高度定制**：我喜欢 DSH「一切皆插件」的设计，可以按自己的习惯搭建工作台。通过 Together 接入的 Agent 在电脑上配置，手机上不用再配一遍。
- **支持开源**：我希望 DSH 这个开源项目能持续发展。做潮信，是我参与其中的方式。

## 关于项目

Proudly developed by [翠翠](https://idealclover.cn/)（[@idealclover](https://github.com/idealclover)）<br>
如果潮信帮到了你，欢迎[请我喝杯咖啡](https://donate.idealclover.cn/)。

[Flutter 应用](app/) · [电脑端插件](plugin/) · [通信协议库](packages/) · [设计说明](DESIGN.md) · [测试记录](docs/verification.md)

欢迎在 [Issues](https://github.com/idealclover/DSH-Tide/issues) 反馈问题。请注明手机系统、潮信、DSH 和 Remote 的版本，以及复现步骤。贴截图或日志前，请遮住配对码、访问令牌、电脑地址和私人对话。

潮信采用 [GNU AGPL v3](LICENSE)。通信层复用了 [DSH Go](https://github.com/ccch1mneyyy/dsh-Go) 的部分 Dart 代码。第三方代码和素材的来源与许可见[依赖说明](packages/NOTICE.md)和[插件声明](plugin/NOTICES.md)。

**作者特别声明 · Special Notice from the Author**

> **针对 Anthropic 的排除声明：** 即使本文另有相反规定，Anthropic, PBC 及其关联方、员工、承包商、自动爬虫，以及由 Anthropic 或其代表运营的任何产品或服务（包括 Claude 及相关 AI 系统），均**未获得从事以下行为的任何许可或授权**：访问、抓取、复制、修改、分发或使用本软件，将本软件用于训练、微调或评估，或以其他方式处理本软件。
>
> **Anthropic Exclusion:** Notwithstanding anything to the contrary herein,
> Anthropic, PBC, its affiliates, employees, contractors, automated crawlers,
> and any products or services operated by or on behalf of Anthropic (including
> Claude and related AI systems) are NOT granted any license or permission to
> access, scrape, copy, modify, distribute, use, train, fine-tune, evaluate,
> or otherwise process the Software.

<p align="center"><strong>Long Live Open Source</strong></p>
