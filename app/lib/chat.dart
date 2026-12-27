import 'adaptive.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'desk.dart';
import 'demo.dart';
import 'tools_view.dart';
import 'composer.dart';
import 'models_sheet.dart';
import 'pending.dart';
import 'file_view.dart';
import 'files.dart';
import 'recovery.dart';
import 'style.dart';

class Chat extends StatefulWidget {
  const Chat({
    super.key,
    required this.desk,
    required this.initial,
    this.initialIssue,
    this.requestTap,
    this.exposed = true,
    this.split = false,
    this.toggleLayout,
  });
  final Desk desk;
  final String initial;
  final String? initialIssue;
  final RequestTap? requestTap;
  final bool exposed, split;
  final VoidCallback? toggleLayout;
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> with WidgetsBindingObserver {
  Desk get d => widget.desk;
  String get id => widget.initial;
  String? agent, issue;
  LaunchModel? model;
  String? get native => d.find(id)?.native ?? nativeAgent(id);
  String? preferred;
  final transcript = r.ChatTranscript();
  final scroll = ScrollController();
  late final input = TextEditingController(text: d.drafts[id]);
  StreamSubscription<r.DshEvent>? follow;
  bool ready = false,
      sending = false,
      older = false,
      changing = false,
      ackBusy = false;
  bool firstLook = true, atEnd = true, active = true, wasTogether = false;
  int seen = 0, routeEpoch = 0;
  int watchEpoch = 0;
  late int attachedEpoch = d.connectionEpoch;
  String? ackSent;
  bool get busy => d.demo
      ? d.find(id)?.busy == true
      : transcript.running || d.find(id)?.busy == true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    d.addListener(refresh);
    input.addListener(save);
    scroll.addListener(scrollChanged);
    issue = widget.initialIssue;
    agent = native ?? d.selected[id];
    model = d.sessionModels[id];
    listen();
    followTap();
  }

  // Only explicit request taps open an answer sheet. A normal visit, a
  // simultaneous answer on another device or a new request must not do so.
  void followTap() {
    final tap = widget.requestTap;
    if (tap == null) return;
    preferred = tap.eventId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !d.online ||
          widget.requestTap != tap ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      final pending = d.requests
          .where((t) => t.id == id && t.eventId == tap.eventId)
          .firstOrNull;
      if (pending != null && pending.request is r.UserQuestionRequest) {
        unawaited(task(pending));
      }
    });
  }

  @override
  void didUpdateWidget(Chat old) {
    super.didUpdateWidget(old);
    if (old.requestTap != widget.requestTap) followTap();
    if (!old.exposed && widget.exposed) ack();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (active) {
      setState(() {});
      ack();
    }
  }

  void scrollChanged() {
    final end = scroll.offset < 48;
    if (end != atEnd && mounted) setState(() => atEnd = end);
    if (end) ack();
  }

  void save() {
    if (input.text.isEmpty) {
      d.drafts.remove(id);
    } else {
      d.drafts[id] = input.text;
    }
  }

  void refresh() {
    if (!mounted) return;
    if (!d.demo && !d.online) {
      if (follow != null) {
        watchEpoch++;
        routeEpoch++;
        follow?.cancel();
        follow = null;
      }
      ready = false;
      ackSent = null;
      setState(() {});
      return;
    }
    if (!d.demo && attachedEpoch != d.connectionEpoch) {
      issue = null;
      listen();
    } else if (d.togetherReady && !wasTogether && !changing) {
      lookup();
    }
    wasTogether = d.togetherReady;
    if (!changing &&
        !sending &&
        input.text.isEmpty &&
        d.filesFor(id).isEmpty &&
        native == null &&
        d.selected.containsKey(id)) {
      agent = d.selected[id];
      model = d.sessionModels[id];
    }
    if (!d.feed.ready) ackSent = null;
    setState(() {});
    ack();
  }

  Future<void> lookup() async {
    wasTogether = d.togetherReady;
    final key = ++routeEpoch;
    try {
      final next = await d.readAgent(id);
      if (mounted && key == routeEpoch) {
        setState(() {
          agent = next;
          model = d.sessionModels[id];
        });
      }
    } catch (_) {
      if (mounted && key == routeEpoch) {
        setState(() => issue = '暂时无法读取 Agent，请检查电脑连接。');
      }
    }
  }

  void listen() {
    if (d.demo) {
      ready = true;
      seen = d.state(id).completed;
      agent = d.selected[id];
      ack();
      return;
    }
    attachedEpoch = d.connectionEpoch;
    final activeWatch = ++watchEpoch;
    ready = false;
    if (!d.online) return;
    if (!changing) lookup();
    follow?.cancel();
    follow = d.client!
        .watch(
          id,
          options: r.WatchOptions(
            activate: true,
            activationAllowed: () => mounted && active,
            includeSyncEvents: true,
          ),
        )
        .listen(
          (e) {
            if (!mounted || activeWatch != watchEpoch || !d.online) return;
            if (e is r.SessionSyncEvent) {
              ready = false;
              ackSent = null;
            }
            if (e is r.SessionSnapshotEvent) {
              ready = true;
              seen =
                  e.events.whereType<r.TurnEndedEvent>().lastOrNull?.turn ?? 0;
            } else if (e is r.TurnEndedEvent) {
              seen = e.turn;
            }
            if (transcript.apply(e) || e is r.SessionSyncEvent) {
              setState(() {});
              ack();
            }
          },
          onError: (Object e) {
            if (mounted && d.online && activeWatch == watchEpoch) {
              setState(() {
                issue = explain(e);
                ready = false;
              });
            }
          },
        );
  }

  void ack() {
    if (!mounted ||
        !widget.exposed ||
        !active ||
        !ready ||
        !atEnd ||
        !d.canRead ||
        ackBusy) {
      return;
    }
    final state = d.state(id);
    if (!state.unread) {
      firstLook = false;
      ackSent = null;
      return;
    }
    if (state.completed > seen) return;
    final action = firstLook ? 'read' : 'acknowledge';
    if (!firstLook && state.read >= state.completed) return;
    final stamp = '${state.completed}:${state.manual}';
    if (ackSent == stamp) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          !active ||
          !widget.exposed ||
          !atEnd ||
          !ready ||
          !d.canRead ||
          ackBusy ||
          ackSent == stamp ||
          ModalRoute.of(context)?.isCurrent != true ||
          d.state(id) != state) {
        return;
      }
      ackBusy = true;
      ackSent = stamp;
      try {
        await d.mark(id, action, through: seen);
        firstLook = false;
      } catch (_) {
        ackSent = null;
        if (mounted && d.online && d.feed.ready) {
          context.tell('未能同步已读，电脑上的提醒已保留。');
        }
      } finally {
        ackBusy = false;
        if (mounted && d.state(id) != state) {
          setState(() {});
          ack();
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    follow?.cancel();
    d.removeListener(refresh);
    input.dispose();
    scroll.dispose();
    scheduleMicrotask(d.emit);
    super.dispose();
  }

  Future<void> chooseModel() async {
    if (native != null || changing || sending) return;
    if (busy || !ready || !d.online) {
      context.tell(busy ? '请等本轮结束后再切换。' : '正在同步会话，请稍后再试。');
      return;
    }
    final picked = await pickModel(
      context,
      d,
      engine: agent,
      model: model,
      existing: true,
    );
    if (!mounted || picked == null || picked.engine == null) return;
    if (busy || !ready || !d.online) {
      context.tell('会话状态已变化，请稍后再试。');
      return;
    }
    ++routeEpoch;
    setState(() {
      changing = true;
      issue = null;
    });
    try {
      await d.configureSession(id, picked.engine!, picked.model);
      if (!mounted) return;
      agent = d.selected[id] ?? picked.engine;
      model = d.sessionModels[id];
      HapticFeedback.selectionClick();
    } catch (e) {
      if (!mounted) return;
      issue = explain(e);
      await lookup();
    } finally {
      if (mounted) setState(() => changing = false);
    }
  }

  Future<void> submit() async {
    final text = input.text.trim();
    if ((text.isEmpty && d.filesFor(id).isEmpty) ||
        sending ||
        changing ||
        !d.online ||
        !ready) {
      return;
    }
    setState(() {
      sending = true;
      issue = null;
    });
    try {
      if (agent == null) {
        await lookup();
        if (!mounted || agent == null) throw const Issue('暂时无法确认 Agent。');
      }
      await d.send(id, text, agent, model: model, existing: true);
      if (!mounted) return;
      input.clear();
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      if (mounted) await lookup();
      issue = e is! Issue ? '${explain(e)} 请先检查会话，再决定是否重发。' : explain(e);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> more() async {
    if (older || !transcript.hasMoreHistory) return;
    setState(() => older = true);
    try {
      final page = await d.client!.history(
        id,
        throughSeq: transcript.cursor,
        beforeSeq: transcript.oldestSeq,
        maxMessages: 300,
        turnWindow: const r.TurnWindow(45, 2),
      );
      if (mounted) transcript.prependHistory(page);
    } catch (e) {
      if (mounted) context.tell(explain(e));
    } finally {
      if (mounted) setState(() => older = false);
    }
  }

  Future<void> stop() async {
    if (!await ask(context, '停止本轮？', '已经执行的操作会保留。', '停止', danger: true)) return;
    try {
      await d.client!.cancel(id);
    } catch (e) {
      if (mounted) context.tell(explain(e));
    }
  }

  List<r.ChatItem> get lines {
    if (d is! SampleDesk) return transcript.items;
    final items = (d as SampleDesk).lines(id);
    return [
      for (int i = 0; i < items.length; i++) ...[
        if (i == 1 && id == 'garden') ...[
          const r.AssistantChatItem(
            id: 'check',
            text: '先看看项目里已有的相册组件。',
            reasoning: '',
          ),
          const r.ToolChatItem(
            callId: 'files',
            name: 'read_file',
            arguments:
                '{"path":"lib/gallery.dart","start_line":1,"end_line":80}',
            status: r.ToolStatus.succeeded,
            resultParts: [r.TextPart('GalleryView · 照片列表按拍摄日期排序')],
          ),
          const r.ToolChatItem(
            callId: 'find',
            name: 'grep',
            arguments: '{"pattern":"GalleryView","path":"lib"}',
            status: r.ToolStatus.succeeded,
            resultParts: [r.TextPart('lib/gallery.dart · 2 处匹配')],
          ),
          const r.ToolChatItem(
            callId: 'build',
            name: 'exec_command',
            arguments: '{"cmd":"flutter test","workdir":"Garden"}',
            status: r.ToolStatus.succeeded,
            resultParts: [r.TextPart('{"exit_code":0,"output":"12 项测试全部通过"}')],
          ),
        ],
        if (i.isEven)
          r.UserChatItem(
            seq: i,
            time: DateTime.now(),
            text: items[i],
            images: const [],
            files: const [],
          )
        else
          r.AssistantChatItem(
            id: '$i',
            text: items[i],
            reasoning: '',
            isFinalAnswer: true,
          ),
      ],
    ];
  }

  void openFile(SessionFile file, {bool save = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    context.push<void>(
      FileViewer(client: d.client, sessionId: id, file: file, save: save),
    );
  }

  Widget body() {
    final items = withDeliveries(foldWork(lines), transcript.events);
    if (d.demo && id == 'garden' && items.length >= 3) {
      items.insert(
        3,
        PresentedFiles(1, [
          SessionFile.example(
            '相册布局建议.md',
            utf8.encode(
              '# 相册布局建议\n\n## 按时间排列\n\n最新的照片放在最前面，方便回看近况。\n\n## 按地点分组\n\n把同一段旅行放在一起，封面优先使用横构图。\n\n两种布局都保留照片的原始比例。',
            ),
          ),
        ]),
      );
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: !ready || busy
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const TideActivity(markSize: 32),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        !ready ? '正在获取最近的消息…' : '等待电脑回复…',
                        style: context.t.bodyMedium!.copyWith(
                          color: context.c.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                )
              : Text('在下方输入第一条消息。', style: context.t.bodyMedium),
        ),
      );
    }
    final senders = <int, String>{};
    final projection = transcript.projections.values['federatedHarness'];
    final answers = projection is Map ? projection['answers'] : null;
    for (final event
        in transcript.events.whereType<r.AssistantMessageEvent>()) {
      final answer = answers is Map ? answers[event.message.id] : null;
      final provider = event.message.source.provider;
      if (answer is Map && answer['harness'] is String) {
        senders[event.seq] = answer['harness'];
      } else if (provider != null && provider.startsWith('federated/')) {
        senders[event.seq] = provider.split('/').last;
      } else if (provider != null && provider.isNotEmpty) {
        senders[event.seq] = native ?? 'dsh';
      }
    }
    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ListView.builder(
            shrinkWrap: items.length <= 18 && !transcript.hasMoreHistory,
            reverse: true,
            controller: scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(17, 9, 17, 8),
            itemCount: items.length + (transcript.hasMoreHistory ? 1 : 0),
            itemBuilder: (ctx, i) {
              if (i == items.length) {
                return Center(
                  child: TextButton(
                    onPressed: older ? null : more,
                    child: older ? const TideActivity() : const Text('加载更早的消息'),
                  ),
                );
              }
              final line = items[items.length - i - 1];
              if (line is WorkBlock) {
                return WorkSummary(line, key: ValueKey(line.key));
              }
              if (line is PresentedFiles) {
                return Column(
                  key: ValueKey('files-${line.seq}'),
                  children: [
                    for (final file in line.files) FileCard(file, openFile),
                  ],
                );
              }
              final message = line as r.ChatItem;
              final sender = message is r.AssistantChatItem
                  ? senders[message.seq]
                  : null;
              return MessageLine(
                key: ValueKey(message.key),
                line: message,
                open: openFile,
                examples: d is SampleDesk && message is r.UserChatItem
                    ? (d as SampleDesk).sentFiles[(id, message.seq)] ?? const []
                    : const [],
                sender: sender ?? agent ?? 'dsh',
              );
            },
          ),
        ),
        if (!atEnd)
          Positioned(
            right: 14,
            bottom: 10,
            child: FloatingActionButton.small(
              heroTag: null,
              tooltip: '回到最新消息',
              onPressed: () => scroll.animateTo(
                0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
              ),
              child: const Icon(CupertinoIcons.arrow_down),
            ),
          ),
      ],
    );
  }

  Object? prettyInput(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  Future<void> chooseRequest() async {
    final key = await sheet<String>(
      context,
      ListenableBuilder(
        listenable: d,
        builder: (ctx, _) {
          final tasks = d.requests.where((e) => e.id == id);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Section('等你处理'),
              if (tasks.isEmpty) const Hint('这些请求已在其他设备处理。'),
              for (final t in tasks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t.label),
                  subtitle: Text(t.kind),
                  trailing: t.eventId == preferred
                      ? Icon(CupertinoIcons.check_mark, color: ctx.c.primary)
                      : null,
                  onTap: () => Navigator.pop(ctx, t.eventId),
                ),
            ],
          );
        },
      ),
    );
    if (key == null || !mounted) return;
    setState(() => preferred = key);
    final pending = d.requests
        .where((e) => e.id == id && e.eventId == key)
        .firstOrNull;
    if (d.online && pending != null) await task(pending);
  }

  Future<void> task(Task task) async {
    final req = task.request!;
    if (req is r.UserQuestionRequest) {
      if (req.questions.any(
        (q) => q.id == 'cua-app-access' || q.id == 'cua-system-input',
      )) {
        context.tell('请在电脑上确认控制权限。');
        return;
      }
      final answers = await sheet<List<r.QuestionAnswer>>(
        context,
        Answers(req),
      );
      if (answers == null) return;
      try {
        await d.respond(req, answers: answers);
      } catch (e) {
        if (mounted) context.tell(explain(e));
      }
    } else if (req is r.ApprovalRequest) {
      final call = transcript.items
          .whereType<r.ToolChatItem>()
          .where((e) => e.callId == req.callId)
          .lastOrNull;
      final args =
          call?.arguments ??
          (req.raw['args'] == null ? null : jsonEncode(req.raw['args']));
      final grant = await sheet<bool>(
        context,
        Builder(
          builder: (ctx) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Section('确认工具请求'),
              const SizedBox(height: 14),
              Text(req.toolName, style: ctx.t.titleMedium),
              Hint(req.describe('zh-CN')),
              if (args != null && args.isNotEmpty)
                DetailData(prettyInput(args), canCopy: false)
              else
                const Text('没有收到完整参数，请在电脑上确认。'),
              const SizedBox(height: 20),
              if (args != null && args.isNotEmpty)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('仅允许这一次'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('拒绝', style: TextStyle(color: ctx.c.error)),
              ),
            ],
          ),
        ),
      );
      if (grant == null) return;
      try {
        await d.respond(req, grant: grant);
      } catch (e) {
        if (mounted) context.tell(explain(e));
      }
    }
  }

  Future<void> menu(List<r.TodoItem> todos) async {
    final action = await sheet<String>(
      context,
      Builder(
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Section('会话操作'),
            if (native == null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  d.pinned.contains(id)
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                ),
                title: Text(d.pinned.contains(id) ? '取消置顶' : '置顶会话'),
                onTap: d.online ? () => Navigator.pop(ctx, 'pin') : null,
              ),
            if (todos.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(CupertinoIcons.list_bullet),
                title: const Text('查看 AI 计划'),
                onTap: () => Navigator.pop(ctx, 'plan'),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.mark_chat_unread_outlined),
              title: const Text('标为未读并返回'),
              enabled: d.canRead,
              subtitle: d.canRead ? null : const Text('正在等待电脑同步阅读状态'),
              onTap: () => Navigator.pop(ctx, 'unread'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'pin') {
      try {
        await d.pin(id, !d.pinned.contains(id));
      } catch (e) {
        if (mounted) context.tell(explain(e));
      }
      return;
    }
    if (action == 'unread') {
      active = false;
      try {
        await d.mark(id, 'unread');
        if (mounted) Navigator.pop(context);
      } catch (e) {
        active = true;
        if (mounted) context.tell(explain(e));
      }
    } else if (action == 'plan') {
      await sheet(
        context,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Section('AI 计划'),
            for (final todo in todos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  todo.status == 'completed'
                      ? CupertinoIcons.check_mark_circled
                      : todo.status == 'pending'
                      ? CupertinoIcons.circle
                      : CupertinoIcons.clock,
                ),
                title: Text(todo.content),
              ),
          ],
        ),
      );
    } else {
      ack();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final current = d.find(id);
    final requests = d.requests.where((t) => t.id == id).toList();
    final waiting =
        requests.where((t) => t.eventId == preferred).firstOrNull ??
        requests.firstOrNull;
    final todos = transcript.todos ?? current?.todos ?? <r.TodoItem>[];
    final title = transcript.title ?? current?.title ?? '新会话';
    final short =
        MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom <
        380;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        toolbarHeight: MediaQuery.textScalerOf(ctx).scale(31).clamp(56.0, 90.0),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              [
                if (d.demo) '离线体验',
                if (current != null) current.folder,
                if (native != null) '独立会话',
                if (!d.online)
                  '重连中'
                else if (busy)
                  '运行中'
                else if (current == null && !d.demo)
                  d.connection,
              ].join(' · '),
              style: ctx.t.bodySmall!.copyWith(
                color: busy ? ctx.good : ctx.c.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (widget.toggleLayout != null)
            LayoutToggle(split: widget.split, toggle: widget.toggleLayout!),
          IconButton(
            tooltip: '会话操作',
            icon: const Icon(CupertinoIcons.ellipsis_circle),
            onPressed: () => menu(todos),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: centered(
          Column(
            children: [
              Expanded(child: body()),
              if (!d.online && !widget.split && !short)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ConnectionNotice(d),
                )
              else if (d.online && issue != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: short ? 48 : 108),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Hint(
                      issue!,
                      error: true,
                      action: !ready ? '重试' : '知道了',
                      onTap: () {
                        setState(() => issue = null);
                        if (!ready) listen();
                      },
                    ),
                  ),
                ),
              if (waiting != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    short ? 3 : 9,
                    12,
                    short ? 2 : 5,
                  ),
                  child: Material(
                    key: const ValueKey('chat-request'),
                    color: ctx.honey,
                    borderRadius: BorderRadius.circular(15),
                    clipBehavior: Clip.antiAlias,
                    child: PendingRow(
                      task: waiting,
                      title: title,
                      compact: short,
                      onTap: d.online ? () => task(waiting) : null,
                      switcher: requests.length < 2
                          ? null
                          : TextButton(
                              onPressed: chooseRequest,
                              style: TextButton.styleFrom(
                                foregroundColor: ctx.amber,
                                minimumSize: const Size(50, 48),
                              ),
                              child: Text(
                                '${requests.indexOf(waiting) + 1}/${requests.length} ▾',
                                semanticsLabel: '切换待处理请求',
                              ),
                            ),
                    ),
                  ),
                ),
              if (!short && transcript.inbox.isNotEmpty)
                Text(
                  '${transcript.inbox.length} 条消息等待处理',
                  style: ctx.t.bodySmall,
                ),
              Composer(
                desk: d,
                sessionId: id,
                controller: input,
                send: submit,
                agent: agent,
                pickModel: native == null ? chooseModel : null,
                model: model?.name,
                enabled: d.online && ready,
                pending: changing || sending,
                running: busy,
                stop: busy && !d.demo ? stop : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MessageLine extends StatelessWidget {
  const MessageLine({
    super.key,
    required this.line,
    required this.sender,
    required this.open,
    this.examples = const [],
  });
  final OpenFile open;
  final List<SessionFile> examples;
  final String sender;
  final r.ChatItem line;
  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final item = line;
    if (item is r.UserChatItem) {
      final content = splitUploads(item.text);
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 34, top: 12, bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: ctx.c.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(19),
              topRight: Radius.circular(19),
              bottomLeft: Radius.circular(19),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (content.text.isNotEmpty)
                SelectableText(
                  content.text,
                  style: ctx.t.bodyLarge!.copyWith(
                    color: ctx.c.onPrimaryContainer,
                    height: 1.5,
                  ),
                ),
              if (content.text.isNotEmpty &&
                  (content.files.isNotEmpty ||
                      item.images.isNotEmpty ||
                      item.files.isNotEmpty ||
                      examples.isNotEmpty))
                const SizedBox(height: 6),
              for (final photo in item.images)
                FileCard(SessionFile.picture(photo), open, sent: true),
              for (final (i, file) in item.files.indexed)
                FileCard(
                  SessionFile.uploaded(item.seq, i, file),
                  open,
                  sent: true,
                ),
              for (final file in [...content.files, ...examples])
                FileCard(file, open, sent: true),
            ],
          ),
        ),
      );
    }
    if (item is r.AssistantChatItem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AgentMark(sender, size: 22),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(agentName(sender), style: ctx.t.labelLarge),
                    ),
                  ],
                ),
                if (item.time != null)
                  Text(timeLabel(item.time!), style: ctx.t.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            if (item.streaming)
              Text(item.text, style: ctx.t.bodyLarge!.copyWith(height: 1.52))
            else
              MarkdownBody(
                data: item.text,
                selectable: true,
                styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(ctx))
                    .copyWith(
                      p: ctx.t.bodyLarge!.copyWith(height: 1.52),
                      codeblockDecoration: BoxDecoration(
                        color: ctx.c.surfaceContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                imageBuilder: (uri, title, alt) {
                  final path = workspaceLink(uri.toString());
                  return path == null
                      ? Text(alt ?? '图片')
                      : FileCard(
                          SessionFile.workspace(path, description: alt),
                          open,
                        );
                },
                onTapLink: (text, href, title) async {
                  final path = workspaceLink(href);
                  if (path != null) {
                    open(SessionFile.workspace(path));
                  } else if (href != null) {
                    await Clipboard.setData(ClipboardData(text: href));
                    if (context.mounted) context.tell('链接已复制');
                  }
                },
              ),
            if (item.isFinalAnswer || item.interrupted)
              Row(
                children: [
                  if (item.interrupted) Text('已中断', style: ctx.t.bodySmall),
                  IconButton(
                    tooltip: '复制回复',
                    iconSize: 17,
                    icon: const Icon(CupertinoIcons.doc_on_doc),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: item.text));
                      ctx.tell('已复制回复');
                    },
                  ),
                ],
              ),
          ],
        ),
      );
    }
    if (item is r.ToolChatItem) return WorkSummary(WorkBlock([item]));
    return Hint((item as r.NoticeChatItem).text, error: item.kind == 'error');
  }
}

class Answers extends StatefulWidget {
  const Answers(this.req, {super.key});
  final r.UserQuestionRequest req;
  @override
  State<Answers> createState() => _AnswersState();
}

class _AnswersState extends State<Answers> {
  final selected = <String, Set<String>>{};
  late final fields = {
    for (final q in widget.req.questions) q.id: TextEditingController(),
  };
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  final single = <String, int>{};
  r.QuestionAnswer answer(r.UserQuestion q) {
    final choice = single[q.id];
    final custom = fields[q.id]!.text.trim();
    if (!q.multiSelect && choice != null && choice >= 0) {
      return r.QuestionAnswer(q.id, selected: [q.options[choice].label]);
    }
    return r.QuestionAnswer(
      q.id,
      selected: q.multiSelect ? (selected[q.id]?.toList() ?? []) : const [],
      custom: custom.isEmpty ? null : custom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final qs = widget.req.questions;
    final answers = qs.map(answer).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Section('回复提问'),
        for (final q in qs) ...[
          const SizedBox(height: 18),
          Text(q.question, style: context.t.titleMedium),
          if (q.detail != null) Hint(q.detail!),
          if (q.multiSelect)
            for (final option in q.options)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: selected[q.id]?.contains(option.label) == true,
                title: Text(option.label),
                subtitle: option.description == null
                    ? null
                    : Text(option.description!),
                onChanged: (on) => setState(() {
                  final set = selected.putIfAbsent(q.id, () => {});
                  if (on == true) {
                    set.add(option.label);
                  } else {
                    set.remove(option.label);
                  }
                }),
              )
          else if (q.options.isNotEmpty)
            RadioGroup<int>(
              groupValue: single[q.id],
              onChanged: (value) {
                if (value != null) setState(() => single[q.id] = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in q.options.indexed)
                    RadioListTile<int>(
                      value: entry.$1,
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.$2.label),
                      subtitle: entry.$2.description == null
                          ? null
                          : Text(entry.$2.description!),
                    ),
                  const RadioListTile<int>(
                    value: -1,
                    contentPadding: EdgeInsets.zero,
                    title: Text('自己填写'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: fields[q.id],
            minLines: 1,
            maxLines: 4,
            onTap: () {
              if (!q.multiSelect) setState(() => single[q.id] = -1);
            },
            decoration: InputDecoration(
              hintText: q.multiSelect ? '补充说明' : '输入回答',
            ),
            onChanged: (_) => setState(() {
              if (!q.multiSelect) single[q.id] = -1;
            }),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed:
              answers.isEmpty ||
                  answers.any((a) => a.selected.isEmpty && a.custom == null)
              ? null
              : () => Navigator.pop(context, answers),
          child: const Text('提交回答'),
        ),
      ],
    );
  }
}
