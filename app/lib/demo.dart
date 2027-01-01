import 'package:dsh_remote/dsh_remote.dart' as r;
import 'desk.dart';
import 'session_flow.dart';
import 'session_search.dart';
import 'quota.dart';
import 'files.dart';
import 'outgoing.dart';

/// Explicitly opt-in and memory-only. No RemoteAccount or network client.
class SampleDesk extends Desk {
  SampleDesk({
    super.signOut,
    super.alerts,
    super.initialFavorites = const [
      LaunchModel('codex', 'gpt-5.4', 'GPT-5.4'),
      LaunchModel('antigravity', 'gemini-3-pro', 'Gemini 3 Pro'),
    ],
  }) : super('书房的 Mac', demo: true) {
    loading = false;
    togetherReady = true;
    spaces = [
      const r.Workspace(
        workspaceId: '1',
        path: '~/Garden',
        title: 'Garden',
        sessionIds: ['garden', 'ios', 'week', 'align', 'codex:example'],
      ),
      const r.Workspace(
        workspaceId: '2',
        path: '~/Notes',
        title: '随笔',
        sessionIds: ['note', 'sound', 'cloud-notes', 'acp:sample'],
      ),
    ];
    enabled.addAll(['codex', 'antigravity', 'claude']);
    pinned.add('week');
    sessionModels['garden'] = const LaunchModel('codex', 'gpt-5.4', 'GPT-5.4');
    final now = DateTime.now();
    Topic row(
      String id,
      String title,
      String space,
      String agent,
      int minutes, {
      List<r.TodoItem> todos = const [],
      bool busy = false,
    }) {
      selected[id] = agent;
      return Topic(
        id,
        title,
        space,
        now.subtract(Duration(minutes: minutes)),
        agent: agent,
        tags: switch (id) {
          'garden' => {bindingTag('codex', 'example')},
          'note' => {bindingTag('antigravity', 'sample')},
          _ => null,
        },
        todos: todos,
        busy: busy,
      );
    }

    topics = [
      row('garden', '给博客加一个相册页', 'Garden', 'codex', 4),
      row('note', '周末的松阳骑行路线', '随笔', 'antigravity', 12),
      row(
        'ios',
        '检查深色模式下的对比度',
        'Garden',
        'dsh',
        19,
        todos: [const r.TodoItem('核对夜间模式的正文颜色', 'in_progress')],
        busy: true,
      ),
      row('cloud', '整理 NAS 里的相片备份', '家庭网络', 'claude', 51),
      row('sound', '播客第十二期的时间轴', '随笔', 'dsh', 140),
      row('week', '整理这周的开源项目动态', 'Garden', 'codex', 290),
      row('cloud-notes', '整理访谈记录和引用', '随笔', 'claude', 365),
      row('align', '对齐相册页的卡片间距', 'Garden', 'antigravity', 490),
      row('acp:sample', '周末的松阳骑行路线', '随笔', 'antigravity', 13),
      row('codex:example', '给博客加一个相册页', 'Garden', 'codex', 5),
    ];
    const q = r.UserQuestionRequest(
      eventId: 'sample-q',
      sessionId: 'garden',
      questions: [
        r.UserQuestion(
          id: 'layout',
          question: '相册首页用哪种布局？',
          options: [
            r.QuestionOption('按时间排列', '新照片排在最前面'),
            r.QuestionOption('按地点分组', null),
          ],
        ),
      ],
    );
    requests = [Task('garden', q.questions.first.question, request: q)];
    feed
      ..ready = true
      ..records = {
        'note': const ReadState(4, 3),
        'cloud': const ReadState(1, 0),
      };
    history['garden'] = [
      '我想在博客放个相册，手机上也好看一点。',
      '我整理了两种排法。按时间看，最近拍的照片会先出现。按地点看，同一次旅行的照片会聚在一起。\n\n两种都可以保留照片原来的比例。',
    ];
    history['cloud'] = [
      '这批相片有些已经备份过了，怎么整理？',
      '''先用文件内容查重，只备份新增的相片。

```mermaid
flowchart TD
  A[扫描相册] --> B{已备份？}
  B -->|是| C[保留已有副本]
  B -->|否| D[复制到 NAS]
  D --> E[校验文件]
```

校验完成前，先保留手机里的原图。''',
    ];
    history['note'] = [
      '周六想去松阳骑车，有什么适合慢慢逛的路线？',
      '可以从县城出发，沿松阴溪绿道骑到古市，留一段时间在河边休息。\n\n**早上** 先在老街吃早饭，趁日头还低沿河出发。\n\n**中午** 在古市镇吃饭。下午按体力决定原路返回，或者坐车回县城。',
    ];
  }
  final history = <String, List<String>>{};

  @override
  Stream<SearchFrame> search(String query, List<String> seen) async* {
    final hits = <SessionHit>[];
    for (final topic in topics) {
      if (seen.contains(topic.id)) continue;
      final body = history[topic.id] ?? const <String>[];
      for (final (i, text) in [...body, topic.title].indexed) {
        final ranges = SessionHit.literalRanges(text, query);
        if (ranges.isEmpty) continue;
        hits.add(
          SessionHit(
            id: topic.id,
            title: topic.title,
            field: i == body.length
                ? 'title'
                : i.isEven
                ? 'prompt'
                : 'response',
            snippet: text,
            highlights: ranges,
          ),
        );
        break;
      }
    }
    yield SearchBatch(hits);
    yield const SearchEnd();
  }

  final changes = <String, List<AgentChange>>{};
  final queued = <String, List<r.QueuedPrompt>>{};
  int _number = 0;

  @override
  Future<void> updateQueued(
    String id,
    r.QueuedPrompt item,
    QueueAction action, {
    String? text,
  }) async {
    final items = queued[id];
    final pos = items?.indexWhere((q) => q.id == item.id) ?? -1;
    if (items == null || pos < 0) throw const Issue('这条消息已被处理或取消。');
    if (action == QueueAction.edit) {
      if (!editablePrompt(item) || text == null || text.trim().isEmpty) {
        throw const Issue('无法改写这条消息。');
      }
      final msg = r.Message(
        id: item.id,
        role: r.MessageRole.user,
        source: item.message.source,
        parts: [r.TextPart(text.trim())],
      );
      items[pos] = r.QueuedPrompt(msg, steering: item.steering);
    } else {
      items.removeAt(pos);
      if (action == QueueAction.steer) {
        items.insert(
          items.where((q) => q.steering).length,
          r.QueuedPrompt(item.message, steering: true),
        );
      }
    }
    emit();
  }

  final sentFiles = <(String, int), List<SessionFile>>{};
  List<String> lines(String id) => history.putIfAbsent(
    id,
    () => [find(id)?.title ?? '新会话', '这是本地示例。你可以试着切换 Agent 或继续发送消息。'],
  );
  @override
  Future<void> mark(String id, String action, {int? through}) async {
    final x = state(id);
    feed.records[id] = ReadState(
      x.completed,
      x.completed,
      manual: action == 'unread',
    );
    emit();
  }

  @override
  Future<String?> readAgent(String id) async => selected[id];
  @override
  Future<void> switchAgent(String id, String target) async {
    final before = selected[id];
    if (before != null && before != target) {
      changes
          .putIfAbsent(id, () => [])
          .add(AgentChange(lines(id).length, before, target));
    }
    selected[id] = target;
    topics = topics
        .map((t) => t.id == id ? t.update(agent: target) : t)
        .toList();
    emit();
  }

  @override
  Future<String> create(String workspace) async {
    checkWorkspace(workspace);
    final id = 'sample-${topics.length}';
    localWorkspaces[id] = workspace;
    selected[id] = 'dsh';
    history[id] = [];
    topics.insert(
      0,
      Topic(
        id,
        '新会话',
        spaces.firstWhere((s) => s.workspaceId == workspace).title,
        DateTime.now(),
        agent: 'dsh',
      ),
    );
    emit();
    return id;
  }

  @override
  Future<List<Allowance>> allowance(String engine) async => engine == 'codex'
      ? const [Allowance(82, minutes: 300), Allowance(68, minutes: 10080)]
      : const [];

  @override
  Future<List<LaunchModel>> models(String engine, {bool force = false}) async {
    final names = switch (engine) {
      'codex' => ['GPT-5.4', 'GPT-5.4 mini', 'GPT-5.3 Codex'],
      'antigravity' => ['Gemini 3 Pro', 'Gemini 3 Flash'],
      'claude' => ['Opus', 'Sonnet'],
      _ => ['DeepSeek V4 Pro', 'DeepSeek V4 Flash'],
    };
    return [
      for (final name in names)
        LaunchModel(
          engine,
          name.toLowerCase().replaceAll(' ', '-'),
          name,
          efforts: switch (engine) {
            'codex' => const {
              'low': 'Low',
              'medium': 'Medium',
              'high': 'High',
              'xhigh': 'Extra high',
            },
            'antigravity' => const {'low': 'Low', 'high': 'High'},
            'dsh' => const {
              'off': 'Off',
              'low': 'Low',
              'high': 'High',
              'max': 'Max',
            },
            _ => const {},
          },
          defaultEffort: engine == 'codex' ? 'medium' : 'high',
        ),
    ];
  }

  @override
  Future<void> configureSession(
    String id,
    String target,
    LaunchModel? model, {
    bool existing = true,
  }) async {
    if (find(id)?.busy == true || !available(target)) {
      throw const Issue('当前暂时无法切换。');
    }
    if (model != null) {
      sessionModels[id] = model;
    } else {
      sessionModels.remove(id);
    }
    await switchAgent(id, target);
  }

  @override
  Future<void> transmit(
    String id,
    String message,
    String? expected,
    List<DraftFile> files, {
    required LaunchModel? model,
    required bool existing,
    required bool steer,
    required bool photosAsFiles,
  }) async {
    if (existing &&
        (selected[id] != expected ||
            sessionModels[id]?.key != model?.key ||
            sessionModels[id]?.effort != model?.effort)) {
      throw const Issue('电脑已更改 Agent 或模型。请确认后再发送。');
    }
    visited(id);
    final list = lines(id);
    if (existing && find(id)?.busy == true && find(id)?.native == null) {
      final slot = queued.putIfAbsent(id, () => []);
      final q = r.QueuedPrompt(
        r.Message(
          id: 'demo-${++_number}',
          role: r.MessageRole.user,
          source: const r.MessageSource('user', {}),
          parts: [
            if (message.isNotEmpty) r.TextPart(message),
            for (final f in files)
              r.FilePart(
                r.FileAttachment.fromJson({
                  'name': f.name,
                  'bytes': f.length,
                  'attachmentId': 'demo',
                }),
              ),
          ],
        ),
        steering: steer,
      );
      slot.insert(
        steer ? slot.where((row) => row.steering).length : slot.length,
        q,
      );
      emit();
      return;
    }
    if (files.isNotEmpty) {
      sentFiles[(id, list.length)] = [
        for (final file in files)
          SessionFile.example(file.name, await file.bytes()),
      ];
    }
    if (list.isEmpty) {
      topics = topics
          .map(
            (t) => t.id == id
                ? t.update(
                    title: message.isNotEmpty ? message : files.first.name,
                  )
                : t,
          )
          .toList();
    }
    list.addAll([
      message,
      '这是 ${agentName(selected[id])}${sessionModels[id] == null ? '' : ' · ${sessionModels[id]!.name}'} 的演示回复。消息只保留在本机，退出体验后清空。',
    ]);
    emit();
  }

  @override
  Future<void> respond(
    Object request, {
    bool? grant,
    List<r.QuestionAnswer>? answers,
  }) async {
    requests.removeWhere((e) => e.request == request);
    if (request is r.UserQuestionRequest && answers != null) {
      lines(request.sessionId).addAll([
        answers.map((a) => a.custom ?? a.selected.join('、')).join('，'),
        '已记录你的选择。',
      ]);
    }
    emit();
  }
}
