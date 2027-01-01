---
name: "潮信 · DSH-Tide"
description: "在手机和折叠屏上筛选执行助手、处理请求并继续电脑上的 DSH 会话。"
colors:
  primary: "#00766E"
  primary-dark: "#79E5D7"
  on-primary: "#FFFFFF"
  on-primary-dark: "#003B3C"
  primary-container: "#D2F3F1"
  primary-container-dark: "#143F40"
  on-primary-container: "#063F42"
  on-primary-container-dark: "#D2F3F1"
  surface: "#FCFDFD"
  surface-dark: "#0D1B22"
  on-surface: "#102B33"
  on-surface-dark: "#E9F4F4"
  surface-container: "#EDF6F5"
  surface-container-dark: "#192E34"
  on-surface-variant: "#526B74"
  on-surface-variant-dark: "#A4BCC4"
  outline-variant: "#DCEAE8"
  outline-variant-dark: "#2A414B"
  amber: "#954611"
  amber-dark: "#FFBB7B"
  honey: "#FFF1E0"
  honey-dark: "#392C23"
  good: "#08715D"
  good-dark: "#76DDBF"
  harbor: "#063D49"
  foam: "#79E5D7"
  deep-wave: "#008287"
  apricot: "#FFA25D"
  whale: "#3188FB"
  tide: "#79E5D7"
  tail: "#134DC7"
  sky: "#D2F3F1"
typography:
  headline: { fontFamily: "system-ui", fontSize: "26px", fontWeight: 700 }
  section: { fontFamily: "system-ui", fontSize: "19px", fontWeight: 700 }
  title: { fontFamily: "system-ui", fontSize: "15.5px", fontWeight: 600, lineHeight: 1.35, letterSpacing: "0px" }
  session: { fontFamily: "system-ui", fontSize: "15px", fontWeight: 500, lineHeight: 1.35 }
  unread: { fontFamily: "system-ui", fontSize: "15px", fontWeight: 700, lineHeight: 1.35 }
  body: { fontFamily: "system-ui", fontSize: "15.5px", lineHeight: 1.52, letterSpacing: "0.05px" }
  detail: { fontFamily: "system-ui", fontSize: "14px", lineHeight: 1.48 }
  filter: { fontFamily: "system-ui", fontSize: "13px", fontWeight: 500, letterSpacing: "0px" }
  meta: { fontFamily: "system-ui", fontSize: "12.5px", lineHeight: 1.38 }
rounded:
  detail: "12px"
  field: "14px"
  action: "15px"
  message: "19px"
  composer: "20px"
  coast: "23px"
spacing:
  tight: "4px"
  small: "8px"
  medium: "12px"
  gutter: "16px"
  sheet: "20px"
components:
  button-primary: { backgroundColor: "{colors.primary}", textColor: "{colors.on-primary}", typography: "{typography.title}", rounded: "{rounded.action}" }
  button-secondary: { textColor: "{colors.primary}", rounded: "{rounded.field}" }
  button-text: { textColor: "{colors.primary}" }
  input: { backgroundColor: "{colors.surface-container}", textColor: "{colors.on-surface}", rounded: "{rounded.field}" }
  request-group: { backgroundColor: "{colors.honey}", rounded: "{rounded.action}", padding: "10px 13px" }
  engine-rail: { backgroundColor: "{colors.surface}", typography: "{typography.filter}", padding: "0 10px 0 13px" }
  session-tabs: { backgroundColor: "{colors.surface}", textColor: "{colors.primary}", padding: "0 9px 0 7px" }
  session-unread: { textColor: "{colors.on-surface}", typography: "{typography.unread}", padding: "9px 15px" }
  composer: { backgroundColor: "{colors.surface-container}", rounded: "{rounded.composer}", padding: "2px 5px 3px 8px" }
  user-message: { backgroundColor: "{colors.primary-container}", textColor: "{colors.on-primary-container}", padding: "12px 16px" }
  tide-mark: { backgroundColor: "{colors.harbor}", size: "36px" }
---

# Design System: 潮信 · DSH-Tide

## Overview

**Creative North Star: "海港信号和潮位"**

潮信 0.7.0 用 G3「摇尾」标识应用，用实际执行助手的图标标识会话。灯塔与帆船出现在欢迎页、关于页和分栏的新会话空白区。

手机上，列表和对话依次显示。展开后，左侧选会话，右侧读回复或写消息。折回窄屏时保留当前会话和草稿。

- 横滑选择执行助手，工作区入口固定在会话状态标签的右侧。
- 暖色提示需要人回应的事，潮青标示可操作项和未读。
- 查看范围由列表筛选决定，新任务交给谁、在哪个目录执行由输入区决定。

## Colors

[主题](app/lib/style.dart) 中的角色随系统明暗变化，后缀 `-dark` 表示深色值。高对比度模式用系统主题的正文色显示辅助文字。

- **潮青**用于扫描、发送、选中项和未读点。G3 的浅薄荷底色用于浅色选中区域，水面色用于深色模式的强调文字。亮色按钮使用同色系的深潮青，白字对比度约为 5.50∶1。用户发言、选中的助手和分栏当前会话用海沫底。
- **琥珀与暖杏**用于提问和审批。草稿摘要也用琥珀色。在线与运行中用绿色，错误、拒绝和危险操作用主题错误色。
- **雾白与夜海**构成页面底色。输入区和代码块共用一层轻微色差，时间与路径使用辅助文字色。图标保留浅薄荷色底、亮蓝鲸身、深蓝尾鳍与白色浪边。海港插画保留暖色日光。

## Typography

上表用 px 表示 Flutter 逻辑像素，实际以 `TextTheme` 和系统字号为准。会话标题与说明各占一行，长文本末尾省略。第二行优先显示草稿，其次显示工作区、独立会话标记和执行助手。时间用等宽数字。用户消息行高 1.5，助手回复行高 1.52。

## Layout

[布局判断](app/lib/adaptive.dart) 使用当前窗口的可用空间，分栏与全屏偏好可记忆。主机管理中的“左右分栏”和对话顶栏的布局按钮仅在空间允许时显示。

| 场景 | 布局 |
| --- | --- |
| 手机与窄窗口 | 列表和对话各自居中，内容最宽 680。首页底部可直接发起会话。上滑时收起品牌栏、待处理和建议，列表标签吸顶，回滑时输入框重新出现，搜索时收起助手横栏和新会话输入框。 |
| 无竖向折痕的宽窗口 | 宽度达到 640 时可分栏。左栏取窗口宽度的 40.3%，限制在 298 至 394 之间，右栏承载对话。分栏只在右栏保留输入区。未选会话时在右栏展示静态海港图，最宽 300。 |
| 竖向折痕或铰链 | 按实际位置分隔。左侧至少 278、右侧至少 310 才可分栏。全屏遇到物理间隙时取较大一侧，无缝折痕可跨屏。 |
| 横向铰链或半开横折 | 选上、下较大的一块区域，控件避开折线。 |

会话行左右留 15，输入区左右留 12。底部面板最宽 580。扣除键盘后高度不足 415 时输入框由最多四行收为一行。高度不足 380 时，会话内待回应请求只显示一行。键盘、系统栏和待处理内容占去更多空间时，编辑器切换到一行，左侧是带数量的更多入口，文字与发送键在同一水平线上。空间极少时暂时隐藏标题栏。键盘收起后自动恢复。首页连接入口和关于页链接的点击高度至少 48。

## 首页顺序

需要人工答复的请求最先显示，暖杏色。下方是带小帆船的浅潮青建议区。两张卡片左侧都留 33 × 36 的图形区，首行显示状态和会话标题或建议依据，第二行分别放问题正文和建议标题。长标题单行省略。建议不重复请求区的对话。切换最近、未读和进行中保留当前建议，工作区和 Agent 仍可缩小建议范围。再下方是最近、未读、进行中、工作区与横向 Agent 筛选。只有 DeepSeek Harness 时省略横栏。

## Elevation & Depth

顶栏与列表同底，滚动时不抬升。会话分隔线厚 0.6，从标题左缘附近开始。长按会话时，工作区、会话归属和执行助手分行显示，辅助小字在左，图标和值在右。三行图标使用 18 × 18 的白底圆角底板，图案居中，工作区的文件夹图案宽约 10。切换 Agent、选择工作区和答复提问使用带拖动柄的底部面板，短时反馈用浮动消息条。下一轮排队折成输入框上方一行，本轮插队直接在对话气泡内标出等待状态。阅读历史时保持可见行不动，新内容通过右下角的轻提示进入。其他会话的提醒从顶部出现，保留下方的输入空间。通知说明默认收起，点问号就地展开，权限错误始终可见。模型行右侧按需展开思考强度，档位选项随可用宽度折行。输入栏以潮青小字标记当前强度。模型名始终单行。只有能放下完整名称和等级时才附带强度，首页不展示等级。电脑在当前会话里改档时，面板原地更新。

## Shapes

[潮信标识](docs/branding/tide.svg)采用 G3「摇尾」。小鲸迎面探出水面，头顶两滴水花，深蓝尾鳍伸出右边界，底部是带白边的薄荷色水面。保持原稿的近景比例，保留深色椭圆眼睛和弧形微笑。在 Android 自适应图标中给水面留出裁切余量。

[图标脚本](tools/icons.swift)同步生成 [Flutter 绘制代码](app/lib/tide_mark.g.dart)、两端启动图标和[插件列表图标](plugin/icon.svg)。管理页使用完整标识，插件列表去掉薄荷底色，让宿主提供背景。Android 主题图标用镂空表示五官和高光。

[启动动画](app/lib/entrance.dart)在首屏上方播放。[鲸鱼](app/lib/whale.dart)用同源曲线分开绘制尾鳍、面部、水花和近处的浪。前 540 毫秒探头，连接等待时眨眼和轻摆尾巴，图标内部的白色浪边略早于潮青水面起伏，浪峰沿曲线移动，四秒一循环，三圈涟漪错开起伏，收到首批结果后用 480 毫秒下潜、退潮。短连接省略状态字，慢连接只标明阶段。就绪后轻触可跳过。返回前台不重播，系统减少动效时静态显示图标与状态。

[关于页](app/lib/about.dart) 海港图宽高比 2.48，圆角 19。点按用 480 毫秒切换插图昼夜。宽度达到 690 时，介绍和资源按 11 比 9 并排，间隔 35，总宽最多 930。

[刷新](app/lib/refresh.dart)只响应主列表顶端的竖直下拉。建议区的双帆小船随指尖出水，刷新时在三层潮线上方轻摆。系统要求减少动效时保留直接操作反馈，停止自主循环。会话执行时，行末 18 × 18 区域的五条竖线像波峰一样依次升降。系统要求减少动效时保留静态波形。状态栏和手势导航区使用页面底色，图标随系统明暗调整，操作区域留在安全区内。

## Components

- [连接提示](app/lib/recovery.dart)按前台等待时间分段。前 3 秒仅在标题栏显示重连状态，随后用潮青波点表示恢复进度，满 12 秒才提供「重试」。手动重试直接回到进度提示。登录或设备身份需要确认时立即显示操作入口。始终保留列表和草稿。
- 切换工作区不影响待回复。筛选到具体工作区仅在没有文字和附件草稿时同步发送目标。首页切回「全部工作区」保留发送目录。点底栏文件夹只选择目录，首次发送时的「选择工作区并发送」面板用上箭头标明点选后立即发送。
- [附件](app/lib/file_view.dart)用图标、文件名、大小和下载箭头组成。卡片主体打开预览，末尾按钮直接保存。收发都在用户主动操作后进行。
- [下载](app/lib/download_progress.dart)和应用更新共用同一条潮线。首页的潮青、杏色双帆小船随已收比例前进，船头和船尾顺着浪面轻摆。分块更新用 250 毫秒缓动衔接，停收时小船原地起伏。总量未知时小船居中，不显示百分比。系统开启减少动画时直接显示静态位置。数字使用等宽数字字形，MB 保留两位小数，百分比向下取至一位小数。

- **连接**。实心主按钮最小 48 × 50。扫码独占一行，相册和链接导入使用描边按钮，账号登录为文字入口。[查看欢迎页](docs/screens/android-welcome.png)。
- **[待回复](app/lib/pending.dart)** 使用暖杏底和双气泡，首页和会话内共享排版。点击首页问题后直接展开对应回答面板。会话内与输入框同宽，上边距 9，距输入框 10。键盘展开且可用高度不足 380 时收为单行。
- **[首页](app/lib/home.dart)**。左上管理主机，右上搜索。分栏打开对话后，左栏顶端增加新会话入口。仅确认绑定到 DSH 主会话的外部副本默认隐藏。关闭“合并重复会话”可查看已关联的副本，独立会话始终保留。
- **[全文搜索](app/lib/search_view.dart)**。[浅色](docs/screens/tide-v1015-search.png)和[深色](docs/screens/tide-v1015-search-dark.png)都沿用会话列表的图标、左缘和标签下划线。结果先给会话标题，再用两行显示正文和潮青高亮，末行标明消息来源与工作区。分栏时保持选中项。进入原文后，顶部片段可展开复制，窄横屏把返回最新消息的操作放到顶栏。插图取自 Flutter 测试渲染，均使用离线示例数据。
- **助手筛选**。按“全部”、DeepSeek Harness、Codex、Antigravity CLI、其他助手的顺序横向排列。选中项加粗并描边，切换或窗口宽度变化时滚回可见范围。每项最小触控高度 46。人工请求紧随其后，最多预览两条，空时隐藏。
- **状态与工作区**。最近、未读、运行中的标签在左侧横滑，当前项下方显示潮青短线。右侧工作区入口保持可见，长名称省略。同步就绪后可左滑会话或长按更改已读状态。
- **[执行助手标识](app/lib/style.dart)**。每行只放一枚实际执行助手的[原色图标](app/assets/agents/)，右上角叠加未读点。助手待确认时显示省略号。横栏、会话行、选择面板、输入区和回复署名分别用 19、33、32、23、22。沿用电脑时用电脑符号。
- **[输入区](app/lib/composer.dart)**。助手和[模型](app/lib/models_sheet.dart)共用入口，面板高度由可用屏高决定，不随列表长度改变。默认行预留 44 像素触控高度，额度环到达时文字和分隔线保持原位。点环查看各周期余量，点行选「默认模型」。收藏只读。新会话目录紧跟模型入口，两个触控区域用一条短线分隔，间隔 13。窄屏下收起下拉箭头，给模型和工作区名称留出空间。超长名称单行省略，辅助功能保留全名。切换助手后清空模型。发送按钮在内容非空且允许发送时点亮。工作区筛选与新会话目录分别设置。
- **[会话](app/lib/chat.dart)**。用户气泡靠右，右下圆角收至 6。助手回复带署名与时间，跨行时让时间换行。[工具调用](app/lib/tools_view.dart)按轮默认收起。点击次数原位向下展开，保留标题位置。每次显示六步，单项可进入详情。取消、拒绝和失败保留在单步详情，总览只突出活动状态和待批准。提问用单选按钮或复选框，保留自填文字。

## Do's and Don'ts

- Do 在同一会话里切换分栏、全屏和窄屏，检查选中项与未发送文字是否保留。
- Do 在大字和键盘弹出时检查助手筛选、工作区入口、待回应请求和发送按钮。
- Don't 给一个会话叠放 DSH 与外部助手两枚图标，也不按相似标题合并会话。
- Don't 把 AI 执行计划列为首页人工请求，或让搜索与筛选改动新会话的执行设置。
