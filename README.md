<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/header-night.png">
    <img src="docs/readme/header-day.png" width="100%" alt="潮信 · DSH-Tide — 手机连 DSH，DSH 连一切。">
  </picture>
</h1>

<p align="center">
  <strong>把正在做的事留在电脑上，把需要你的一刻带在身边。</strong>
</p>
<p align="center">
  <a href="#为什么只连-dsh">设计思路</a> ·
  <a href="#在手机上接着聊">界面预览</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="docs/guide.md">使用与构建</a> ·
  <a href="docs/architecture.md">工作原理</a> ·
  <a href="LICENSE">AGPL-3.0</a>
</p>

**潮信（DSH-Tide）** 是 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 的轻量移动客户端，用 Flutter 构建，支持 Android 和 iOS。打开手机就能看电脑上哪些任务还在跑、哪些问题等你回答，也能选工作区和模型，直接发起新会话。

手机通过 [DSH Remote](https://github.com/liguobao/ds-harness-remote) 连接已有的 DSH。装好 [DSH Together](https://github.com/shkzhang/dsh-together) 后，还能在原会话里换用 Codex、Antigravity CLI 等助手。手机上不用装 DSH、Node.js 或各家的命令行工具。

## 为什么只连 DSH

我想找回「给博客加一个相册页」那段对话时，只想搜「相册」。要是每个 Agent 各管一份历史，我还得先想起来，当时用的是 Codex 还是 Antigravity CLI。

所以，我希望把**工作区、会话、待回复和阅读进度集中在 DSH 里管理**。先找到这件事，再决定下一步交给谁。

我选 DSH，看中的是它的**插件扩展能力**。Remote 管连接，Together 管助手切换，潮信管理插件提供分页、模型列表和附件读取。以后要接入新的助手，优先在电脑上扩展，手机继续用同一个入口。

![潮信经 DSH Remote 双向连接电脑上的 DeepSeek Harness。DSH 可以使用原生模型，也可以通过选装的 Together 调用外部助手。](docs/readme/architecture.svg)

**一条会话可以换执行助手。** 比如会话归 DSH 管理，这一轮由 Codex 执行，列表就显示 Codex 图标。长按可分别查看[工作区、会话归属和执行助手](docs/screens/android-long-press.png)。外部助手可能保留自己的记录，潮信只折叠已确认关联的副本，同名会话不会被误合并。

[一条消息怎么走，数据分别存在哪儿？](docs/architecture.md)

## 在手机上接着聊

电脑上的 Codex 做到一半，问「相册首页用哪种布局？」这时候，人已经出门了。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/answer-night.png">
    <img width="31%" src="docs/readme/answer-day.png" alt="点首页待回复，直接选择按地点分组">
  </picture>&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/result-night.png">
    <img width="31%" src="docs/readme/result-day.png" alt="提交后，回答和助手交付的相册布局建议都在原会话">
  </picture>&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/model-night.png">
    <img width="31%" src="docs/readme/model-day.png" alt="从会话底栏打开模型面板，查看 Antigravity CLI 的可用模型">
  </picture>
</p>

1. **回答问题。** 点首页的「待回复」，直接选「按地点分组」。即使列表正在看另一个工作区，这个问题也不会被藏起来。
2. **查看结果。** 回答留在原会话里。点文件名看布局建议，点下载箭头保存。想看它改了什么，再[展开工具调用](docs/screens/android-steps.png)。
3. **换个助手继续。** 写下「接着看看手机上的布局」，从输入框下方换到 Antigravity CLI，选好模型再发送。会话和草稿都还在。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/readme/wide-night.png">
    <img width="88%" src="docs/readme/wide-day.png" alt="展开折叠屏，左边选会话，右边在相册会话里用新的助手接着写">
  </picture>
  <br>
  <sub>折叠屏和宽屏可以左右分栏，也可以全屏阅读。以上画面来自内置离线示例。</sub>
</p>

首页还可以按[未读](docs/screens/android-unread.png)、[进行中](docs/screens/android-running.png)、工作区和执行助手筛选。**「接下来」** 会从当前范围挑一条建议，参考置顶、草稿和近期活动，在手机上算出结果，不额外调用模型。上滑展开列表，下拉时[帆船随海浪浮起](docs/screens/refresh.png)。

## 快速上手

**先试试看。** 装好潮信后，点欢迎页右上角「离线体验」，就能试上面的相册会话。只有源码的话，准备好 Flutter 和一台 Android 或 iOS 设备，在仓库根目录运行以下命令。

```sh
cd app
flutter pub get
flutter run
```

**连接自己的电脑**

1. 在电脑的 **DSH → 插件 → 添加插件** 选择本仓库的 [plugin/](plugin/) 目录。若使用完整插件包，先解压，再选择包含 `package.json` 和 `cordis.patch.yml` 的目录。
2. 打开「潮信 · DSH-Tide」，按引导安装并启用 **DSH Remote**。要切换外部助手，再装 **DSH Together**，并在电脑上配置好对应的 CLI。
3. 按提示重启 DSH，在 Remote 开启主机模式。回到潮信管理页，在「会话、模型与附件」确认读取范围，点「允许手机读取」。
4. 在 Remote 的 **DSH Go** 配对页生成二维码。用潮信扫码，核对服务器、电脑名称和设备指纹，再把手机显示的八位验证码填回电脑。也可以用同一个 Remote 账号登录。

> 从 Git 克隆的项目不含安装包。使用完整插件包时，可以在管理页下载 Android ARM64 安装包和配套源码。iPhone 真机需要自行签名。见[安装、构建和常见问题](docs/guide.md)。

电脑需要保持开机、联网并运行 DSH。潮信切回前台时会[检查连接](docs/screens/reconnect.png)，目前没有后台常驻服务或系统推送。

## 项目与许可

- [Flutter 应用](app/) · [电脑管理插件](plugin/) · [通信协议库](packages/) · [设计说明](DESIGN.md) · [验证记录](docs/verification.md)
- 潮信当前采用 [GNU AGPL v3](LICENSE)。通信层复用了 [DSH Go](https://github.com/ccch1mneyyy/dsh-Go) 的部分 Dart 代码。各组件、图标和第三方素材的来源与许可见[依赖说明](packages/NOTICE.md)和[插件声明](plugin/NOTICES.md)。
- 感谢 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)、[DSH Remote](https://github.com/liguobao/ds-harness-remote)、[DSH Together](https://github.com/shkzhang/dsh-together) 和 [DSH Go](https://github.com/ccch1mneyyy/dsh-Go) 的开发者。

<p align="center">
  <a href="https://idealclover.cn/">翠翠</a> ·
  <a href="https://github.com/idealclover">@idealclover</a> ·
  <a href="https://donate.idealclover.cn/">请我喝杯咖啡</a>
</p>
