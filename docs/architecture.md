# 潮信的工作原理

[返回首页](../README.md) · [使用指南](guide.md) · [测试记录](verification.md)

手机只连接电脑上的 DeepSeek Harness（DSH）。DSH 管理工作区和会话，可以直接调用模型，也可以通过插件调用外部 Agent。切换 Agent 不会改变 DSH 会话 ID。

![潮信通过 Remote 连接 DSH。DSH 可以直接调用模型，也可以通过 Together 调用外部 Agent。](readme/architecture.svg)

- [DSH Remote](https://github.com/liguobao/ds-harness-remote) 负责配对、验证设备身份和建立加密连接。局域网直连、P2P 直连和 TURN 中继使用 WebRTC，Relay 中继使用 WebSocket。
- [潮信插件](../plugin/) 提供[三个只读接口](guide.md#2-确认手机读取权限)，用于分页查询会话、列出外部模型和下载用户上传的文件。
- [DSH Together](https://github.com/shkzhang/dsh-together)（可选）调用外部 Agent，并记录外部会话与 DSH 会话的对应关系。手机的选择面板只列出潮信支持、电脑已检测到且已启用的 Agent。

## 消息收发

首次发送消息时，潮信才创建会话。在已有的 DSH 会话里，等本轮结束就能切换 Agent 和模型。续聊时，潮信先向 DSH 核对选择，再发送消息。

```mermaid
sequenceDiagram
    participant P as 潮信
    participant D as DSH
    participant T as Together
    P->>D: 查询当前会话的 Agent 和模型
    D-->>P: 返回最新选择
    alt 与手机显示不一致
        Note over P: 保留草稿，等待用户确认
    else 一致
        P->>D: 发送消息
        alt 由 DSH 执行
            D->>D: 调用所选模型
        else 由外部 Agent 执行
            D->>T: 在电脑上调用所选 Agent
            T-->>D: 返回进度和结果
        end
        D-->>P: 同步本轮消息和状态
    end
```

- [切换外部 Agent](../app/lib/together.dart)：通过 `commands/execute` 执行 `/harness`，再从 `session/projections` 读取结果。
- [指定 DSH 模型](../app/lib/desk.dart)：调用 `session/selectModel`，核对返回的服务商和模型 ID。
- [发送附件](../app/lib/outgoing.dart)：普通文件优先暂存到目标会话。上传到工作区时，大文件分段传输，消息中会附上相对路径。

## 会话列表

列表图标表示当前执行任务的 Agent，长按可查看[会话归属](screens/android-long-press.png)。同一项任务可能同时出现在 DSH 和外部 Agent 的历史中。「合并重复会话」只隐藏副本，不删除记录。

```mermaid
flowchart TD
    A[排除归档和无权查看的会话] --> B{开启合并重复会话？}
    B -->|是| C[按 Agent 和原生会话 ID 匹配绑定]
    C --> D[只隐藏匹配的外部副本]
    B -->|否| E[按工作区、Agent、状态和关键词筛选]
    D --> E
    E --> F[按更新时间和会话 ID 分页]
```

开启合并后，[电脑端插件](../plugin/mobile.js)先核对所有可见会话的 [Together 绑定](../plugin/links.js)，再分页。没有绑定时，即使标题相同也保留两条记录。

- 每页最多 **30 条摘要**，按更新时间倒序，时间相同则按会话 ID 升序。没有搜索词时，「最近」的第一页可额外附带最多 4 条置顶摘要，不影响翻页。
- 电脑缓存摘要索引，最长 30 秒。下拉刷新会重建索引。手机打开会话后才请求正文。
- [「接下来」](../app/lib/next_step.dart)由手机根据会话摘要、置顶、草稿、未读和运行状态生成，也会参考本次连接中最近访问的 24 条会话。推荐不额外读取正文或调用模型。

## 状态同步与重连

- **已读**：手机通过 `sessionStatus/follow` 接收阅读进度。会话在前台打开、最新一轮已同步且用户读到底部时，手机才自动调用 `sessionStatus/mark`。在已测版本中，重启 DSH 可能重置阅读进度。
- **待回复和待批准**：手机按[会话 ID 和请求 ID](../app/lib/chat.dart)打开指定请求。请求已失效时，不会改为打开同一会话里的其他问题。
- **重连**：切回前台或网络变化时，潮信检查连接。重连后重新订阅状态，忽略旧连接迟到的响应。未确认送达的消息不会自动重发。

## 数据存放位置

| 位置 | 数据 |
| --- | --- |
| 电脑上的 DSH | 工作区、主会话、置顶、提问、审批和阅读进度。 |
| Together 与外部 Agent | Together 管理会话绑定和模型收藏。手机可选用收藏的模型，不能增删收藏。外部 Agent 仍可保留自己的会话记录。 |
| 手机 | 设备凭据和主机指纹存入系统安全存储。显示偏好保存在本机。草稿和近期访问记录不跨设备同步，退出、切换电脑或结束进程后不恢复。 |
| [附件](../app/lib/files.dart) | 会话附件由电脑提供。工作区文件读取电脑上的当前版本。手机缓存待发和预览副本，另存的文件留在所选位置。 |

连接自己的电脑不代表模型在本地运行。请求会发往哪里，取决于电脑上配置的 Agent、模型和服务商。
