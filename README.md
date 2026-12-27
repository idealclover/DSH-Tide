<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/header-night.png">
    <img src="docs/readme/header-day.png" width="100%" alt="潮信 · DSH-Tide — 手机连 DSH，DSH 连一切。">
  </picture>
</h1>

<p align="center">
  <img src="docs/branding/tide.png" width="72" height="72" alt="潮信 · 摇尾小蓝鲸"><br>
  <strong>潮信 · DSH 轻量客户端</strong>
</p>

<p align="center">
  <a href="#快速上手">快速上手</a> ·
  <a href="docs/guide.md">使用指南</a> ·
  <a href="docs/architecture.md">工作原理</a> ·
  <a href="https://github.com/idealclover/DSH-Tide/releases">所有版本</a>
</p>

**潮信（DSH-Tide）** 支持 Android 和 iOS。通过 [DSH Remote](https://github.com/liguobao/ds-harness-remote) 连上电脑，就能在手机上打开 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（DSH）中的工作区，继续之前的对话。

- 在首页查看任务进度，回答 Agent 的问题，处理审批请求。
- 在手机上新建会话、收发图片和文件。已读状态与电脑同步。
- 在电脑上配置好 [DSH Together](https://github.com/shkzhang/dsh-together) 后，可在原会话里切换 Codex、Antigravity CLI 等 Agent，并选择对应的模型。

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
    <img width="31%" src="docs/readme/model-day.png" alt="在会话中选择 Agent 和模型">
  </picture>
  <br>
</p>

## 快速上手

下载：[电脑端插件](https://github.com/idealclover/DSH-Tide/releases/latest/download/dsh-tide-plugin.zip) · [Android ARM64 APK](https://github.com/idealclover/DSH-Tide/releases/latest/download/DSH-Tide-arm64.apk) · [iOS 未签名包](https://github.com/idealclover/DSH-Tide/releases/latest/download/DSH-Tide-iOS-unsigned.zip)（[真机安装说明](docs/guide.md#ios)）

下载链接将在首个正式版发布后生效，目前可[从源码运行](docs/guide.md#从源码运行)。

装好潮信后，点「离线体验」即可试用。要连接自己的电脑，按以下三步操作：

1. **安装插件**：在电脑上解压插件包，打开 DSH 的「插件 → 添加插件」，选择 `dsh-tide` 目录并启用潮信。再到潮信管理页安装并启用 DSH Remote。
2. **开启远程访问**：按提示重启 DSH，在 Remote 中开启主机模式。回到潮信管理页，核对[读取权限](docs/guide.md#2-确认手机读取权限)，点「允许手机读取」。这项授权适用于所有已连接的 Remote 设备。
3. **配对手机**：在电脑的「DSH Remote → DSH Go」页面生成二维码。用潮信扫码，核对服务器地址、电脑名称和设备指纹，再把手机显示的八位验证码填回电脑。也可以用同一个 Remote 账号登录潮信，选择这台电脑。

远程使用时，电脑需保持联网并运行 DSH，休眠后会断开连接。潮信暂不支持系统推送。[常见问题](docs/guide.md#常见问题)

## 为什么只连 DSH

![潮信通过 Remote 连接电脑上的 DSH。DSH 可直接调用模型，或通过 Together 调用外部 Agent。](docs/readme/architecture.svg)

- **数据优先**：不管用哪个 Agent，我都想在同一个地方找回对话。DSH 统一管理工作区、会话和阅读进度，换了设备也能接着聊。
- **高度定制**：我喜欢 DSH「一切皆插件」的设计，可以按自己的习惯搭建工作台。通过 Together 接入的 Agent 在电脑上配置，手机上不用再配一遍。
- **支持开源**：我希望 DSH 这个开源项目能持续发展。做潮信，是我参与其中的方式。

## 关于项目

Proudly developed by [翠翠](https://idealclover.cn/)（[@idealclover](https://github.com/idealclover)）<br>
如果潮信帮到了你，欢迎[请我喝杯咖啡](https://donate.idealclover.cn/)。

[Flutter 应用](app/) · [电脑端插件](plugin/) · [通信协议库](packages/) · [设计说明](DESIGN.md) · [测试记录](docs/verification.md)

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
