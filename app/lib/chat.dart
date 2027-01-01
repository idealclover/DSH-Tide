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
import 'chat_timeline.dart';
import 'chat_preview.dart';
import 'outgoing.dart';
import 'pick_files.dart';
import 'models_sheet.dart';
import 'pending.dart';
import 'file_view.dart';
import 'files.dart';
import 'recovery.dart';
import 'reading_selection.dart';
import 'message_links.dart';
import 'flowchart.dart';
import 'style.dart';
import 'queue_view.dart';
import 'session_flow.dart';
import 'session_search.dart';
import 'search_view.dart';

class Chat extends StatefulWidget {
  const Chat({
    super.key,
    required this.desk,
    required this.initial,
    this.initialIssue,
    this.searchHit,
    this.requestTap,
    this.exposed = true,
    this.split = false,
    this.toggleLayout,
  });
  final Desk desk;
  final String initial;
  final String? initialIssue;
  final SessionHit? searchHit;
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
  String? _agentIssue, _watchIssue;
  Timer? _agentRetry, _watchRetry;
  bool _watchStopped = false;
  LaunchModel? model;
  String? get native => d.find(id)?.native ?? nativeAgent(id);
  String? preferred;
  final transcript = r.ChatTranscript();
  ChatPreview? _preview;
  r.HistoryPage? _earlyPage;
  ({int before, Future<r.HistoryPage> page})? _earlyHistory;
  Timer? _headStart, _loadingDelay;
  bool _showLoading = false;
  Map<int, String> _displayedSenders = const {};
  late final timeline = ChatTimeline(transcript);
  final flow = SessionFlow();
  final queue = ValueNotifier<QueueState>((
    items: const [],
    enabled: false,
    running: false,
  ));
  void syncQueue() {
    if (native != null) return;
    final items = d is SampleDesk
        ? List<r.QueuedPrompt>.of((d as SampleDesk).queued[id] ?? const [])
        : flow.waiting;
    queue.value = (items: items, enabled: ready && d.online, running: busy);
    d.reconcile(id, flow);
  }

  Future<void> changePrompt(
    r.QueuedPrompt item,
    QueueAction action, {
    String? text,
  }) async {
    if (!mounted || !d.online || !ready) throw const Issue('队列正在同步，请稍后再试。');
    final live = queue.value.items.where((q) => q.id == item.id).firstOrNull;
    if (live == null) throw const Issue('这条消息已被处理或取消。');
    if (live.text != item.text ||
        live.steering != item.steering ||
        editablePrompt(live) != editablePrompt(item)) {
      throw const Issue('消息已在其他设备更新，请返回队列查看。');
    }
    if (action == QueueAction.steer && !busy) throw const Issue('本轮已结束。');
    await d.updateQueued(id, live, action, text: text);
  }

  final scroll = ScrollController();
  // The reversed list is anchored at its newest item. While reading older
  // messages keep that tail stable, even if a streaming answer grows, a
  // queued message is claimed, or tool rows fold. The live transcript keeps
  // receiving events. Rejoin it only at the bottom or on an explicit send.
  List<Object> displayed = const [];
  bool waitingForLatest = false;
  int? lastDemoCount;
  VoidCallback? clearSelection;
  bool editorOnly = false;
  bool get followingTail =>
      atEnd && clearSelection == null && !editorOnly && _focus == null;

  r.ChatItem? _focus;
  int? _checkedStart;
  bool _dismissedHit = false;
  SessionHit? get _hit {
    final hit = widget.searchHit;
    return !_dismissedHit &&
            hit != null &&
            !hit.titleOnly &&
            hit.snippet.isNotEmpty &&
            !d.needsAccess &&
            d.searchable(id)
        ? hit
        : null;
  }

  void backToLatest() {
    clearSelection?.call();
    if (scroll.hasClients) scroll.jumpTo(0);
    if (_hit == null) return;
    setState(() {
      _dismissedHit = true;
      _focus = null;
      atEnd = true;
      waitingForLatest = false;
    });
    ack();
  }

  bool get _canSeek =>
      _focus == null &&
      _canPage &&
      (_hit?.field == 'prompt' || _hit?.field == 'response');

  // The Host doesn't publish the event cursor. Limit an explicit search to
  // one history page and never trigger a scan of the entire journal.
  Future<void> seekEarlier() async {
    final hit = _hit;
    if (hit == null || !_canSeek || older) return;
    final epoch = _pageEpoch;
    _fillBudget = 1;
    await more();
    if (!mounted ||
        epoch != _pageEpoch ||
        _hit != hit ||
        !ready ||
        _focus != null) {
      return;
    }
    if (_retryOlder) {
      context.tell('这页消息没能加载，请重试。');
      return;
    }
    final rows = buildRows();
    final found = hit.locate(rows);
    _checkedStart = transcript.oldestSeq ?? 0;
    if (found == null) {
      context.tell(
        transcript.hasMoreHistory
            ? '这一页没能定位原文，还可以继续向前查找。'
            : '无法唯一定位原文，点上方片段可查看摘录。',
      );
      return;
    }
    setState(() {
      displayed = rows;
      _displayedSenders = timeline.senders;
      _focus = found;
    });
  }

  void selectionChanged(VoidCallback clear, bool selected) {
    if (selected) {
      clearSelection = clear;
    } else if (clearSelection == clear) {
      clearSelection = null;
      _schedulePage();
      // Clearing a selection can also happen as a list item is disposed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !followingTail) return;
        setState(() => waitingForLatest = false);
        ack();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  String rowId(Object row) => switch (row) {
    r.ChatItem m => 'chat-${m.key}',
    r.QueuedPrompt q => 'steering-${q.id}',
    PromptEcho p => 'echo-${p.key}',
    PresentedFiles f => 'files-${f.seq}',
    WorkBlock b => b.key,
    AgentChange c => 'agent-${c.seq}',
    _ => throw StateError('Unexpected chat row'),
  };

  void mergeEarlier() {
    if (followingTail || displayed.isEmpty) return;
    final full = buildRows();
    final ids = {for (final (i, row) in full.indexed) rowId(row): i};
    for (final (i, row) in displayed.indexed) {
      final index = ids[rowId(row)];
      if (index == null) continue;
      displayed = [...full.take(index), ...displayed.skip(i)];
      _displayedSenders = timeline.senders;
      return;
    }
  }

  late final input = TextEditingController(text: d.drafts[id]);
  StreamSubscription<r.DshEvent>? follow;
  bool ready = false,
      preparing = false,
      older = false,
      changing = false,
      ackBusy = false;
  bool firstLook = true, atEnd = true, active = true, wasTogether = false;
  int seen = 0, routeEpoch = 0;
  int watchEpoch = 0;
  late int attachedEpoch = d.connectionEpoch;
  String? ackSent;
  bool get sending => preparing || d.sending(id);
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
    issue = d.sendIssue(id) == null ? widget.initialIssue : null;
    if (d.mayPreview(id)) _preview = d.recentMessages.read(id);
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
    if (old.searchHit != widget.searchHit) {
      _dismissedHit = false;
      _focus = null;
      _checkedStart = null;
      atEnd = true;
      waitingForLatest = false;
    }
    if (!old.exposed && widget.exposed) {
      ack();
      _schedulePage();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (active) {
      setState(() {});
      ack();
      _schedulePage();
      // A suspended device can miss control frames while the transport
      // survives. Let the normal listener decide whether it can update
      // an existing draft. A real reconnect has its own snapshot/lookup.
      if (!d.demo && d.linkReady && _watchStopped) {
        listen();
      } else if (!d.demo &&
          d.linkReady &&
          ready &&
          !changing &&
          !sending &&
          native == null &&
          widget.exposed) {
        unawaited(lookup(preserveDraft: true));
      }
    }
  }

  void scrollChanged() {
    if (scroll.offset > _lastOffset) _schedulePage(scrolling: true);
    _lastOffset = scroll.offset;
    final end = scroll.offset <= (atEnd ? 10 : .5);
    if (end != atEnd && mounted) {
      setState(() {
        atEnd = end;
        if (followingTail) waitingForLatest = false;
      });
    }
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
    final draft = d.drafts[id] ?? '';
    if (input.text != draft) {
      input.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    }
    if (!followingTail &&
        d is SampleDesk &&
        (d as SampleDesk).lines(id).length != lastDemoCount) {
      waitingForLatest = true;
    }
    if (_hit == null && _focus != null) {
      _focus = null;
      _dismissedHit = true;
    }
    if (_preview != null && !d.mayPreview(id)) {
      _preview = null;
      _earlyPage = null;
      displayed = const [];
      _displayedSenders = const {};
    }
    if (!d.demo && !d.online) {
      _agentRetry?.cancel();
      _watchRetry?.cancel();
      _agentIssue = _watchIssue = null;
      if (follow != null) {
        watchEpoch++;
        routeEpoch++;
        follow?.cancel();
        follow = null;
      }
      _headStart?.cancel();
      _loadingDelay?.cancel();
      _resetPages();
      _earlyPage = null;
      ready = false;
      syncQueue();
      ackSent = null;
      setState(() {});
      return;
    }
    if (!d.demo && attachedEpoch != d.connectionEpoch) {
      listen();
    } else if (ready && d.togetherReady && !wasTogether && !changing) {
      lookup();
    }
    wasTogether = d.togetherReady;
    if (!changing &&
        !sending &&
        native == null &&
        d.selected.containsKey(id) &&
        (input.text.isEmpty && d.filesFor(id).isEmpty ||
            agent == d.selected[id] &&
                d.sessionModels[id]?.same(model) == true)) {
      agent = d.selected[id];
      model = d.sessionModels[id];
    }
    syncQueue();
    if (!d.feed.ready) ackSent = null;
    setState(() {});
    ack();
  }

  Future<void> lookup({bool retry = true, bool preserveDraft = false}) async {
    _agentRetry?.cancel();
    if (!d.linkReady) return;
    wasTogether = d.togetherReady;
    final key = ++routeEpoch;
    bool current() => mounted && key == routeEpoch && d.linkReady;
    try {
      final next = await d.readAgent(id);
      if (current()) {
        setState(() {
          _agentIssue = null;
          if (!preserveDraft || !d.hasDraft(id) || agent == null) {
            agent = next;
            model = d.sessionModels[id];
          }
        });
      }
    } catch (e) {
      if (!current()) return;
      if (retry && transientConnectionError(e)) {
        _agentRetry = Timer(const Duration(milliseconds: 450), () async {
          if (!current() || !active || changing || sending) return;
          if (await d.checkReadConnection() &&
              current() &&
              active &&
              !changing &&
              !sending) {
            unawaited(lookup(retry: false, preserveDraft: preserveDraft));
          }
        });
        return;
      }
      setState(
        () => _agentIssue = transientConnectionError(e)
            ? '还没同步当前助手，可以重试。'
            : explain(e),
      );
    }
  }

  // Fetch just the latest text before the session-wide projections fill the
  // Relay. A failed, slow or unsupported preview never blocks live follow.
  Future<void> _readTail(int epoch) async {
    final client = d.client!;
    final generation = client.mux.generation;
    bool current() =>
        mounted &&
        epoch == watchEpoch &&
        !ready &&
        !_watchStopped &&
        d.mayPreview(id) &&
        d.linkReady &&
        identical(generation, client.mux.generation);
    try {
      var page = await client.history(id, maxMessages: 12);
      if (!current() || page.events.isEmpty) return;
      var view = ChatPreview.fromPage(page);
      if (page.hasMore && !view.rows.any(ChatPreview.readable)) {
        // A long running step may consist exclusively of folded tool calls.
        final before = page.events.first.seq;
        final pending = _earlyHistory = (
          before: before,
          page: client.history(
            id,
            throughSeq: page.events.last.seq,
            beforeSeq: before,
            maxMessages: 84,
            turnWindow: const r.TurnWindow(6, 1),
          ),
        );
        final r.HistoryPage older;
        try {
          older = await pending.page;
        } finally {
          if (_earlyHistory == pending) _earlyHistory = null;
        }
        if (!current()) return;
        if (older.events.isNotEmpty &&
            older.events.last.seq + 1 == page.events.first.seq) {
          page = r.HistoryPage([
            ...older.events,
            ...page.events,
          ], older.hasMore);
          view = ChatPreview.fromPage(page);
        }
      }
      if (current() && view.rows.isNotEmpty) {
        setState(() {
          _earlyPage = page;
          _preview = view;
        });
      }
    } on Object {
      // Best effort only. The authoritative stream owns retry and errors.
    }
  }

  void _takeSnapshot(r.SessionSnapshotEvent event) {
    final earlier = earlierPreview(_earlyPage, event);
    _earlyPage = null;
    _loadingDelay?.cancel();
    _preview = null;
    if (earlier != null) transcript.prependHistory(earlier);
    seen =
        transcript.events.whereType<r.TurnEndedEvent>().lastOrNull?.turn ?? 0;
    if (native != null || changing || sending) return;
    final projection = event.projections;
    final hasAgent = projection.values.containsKey('federatedHarness');
    if (!hasAgent &&
        (d.togetherReady || !projection.values.containsKey('modelSelection'))) {
      // Some hosts do not project the current selection into a snapshot.
      unawaited(lookup(preserveDraft: true));
      return;
    }
    routeEpoch++;
    _agentRetry?.cancel();
    _agentIssue = null;
    final next = d.applyAgentSnapshot(id, projection);
    if (agent == null ||
        !d.hasDraft(id) ||
        agent == next && d.sessionModels[id]?.same(model) == true) {
      agent = next;
      model = d.sessionModels[id];
    }
  }

  void listen({bool retry = true}) {
    _watchRetry?.cancel();
    _watchStopped = false;
    _watchIssue = _agentIssue = null;
    if (d.demo) {
      ready = true;
      seen = d.state(id).completed;
      agent = d.selected[id];
      syncQueue();
      ack();
      return;
    }
    attachedEpoch = d.connectionEpoch;
    final activeWatch = ++watchEpoch;
    _earlyHistory = null;
    _resetPages();
    _headStart?.cancel();
    _loadingDelay?.cancel();
    _earlyPage = null;
    ready = false;
    _showLoading = false;
    wasTogether = d.togetherReady;
    routeEpoch++;
    _agentRetry?.cancel();
    syncQueue();
    follow?.cancel();
    follow = null;
    if (!d.online) return;
    _loadingDelay = Timer(const Duration(milliseconds: 240), () {
      if (mounted && activeWatch == watchEpoch && !ready) {
        setState(() => _showLoading = true);
      }
    });
    final early =
        d.onRelay &&
        native == null &&
        _preview == null &&
        d.mayPreview(id) &&
        transcript.cursor < 0;
    bool started = false;
    void subscribe() {
      if (started ||
          !mounted ||
          activeWatch != watchEpoch ||
          !d.online ||
          attachedEpoch != d.connectionEpoch) {
        return;
      }
      started = true;
      _headStart?.cancel();
      _follow(activeWatch, retry: retry);
    }

    if (!early) {
      subscribe();
      return;
    }
    // Reserve one small reply at the head of the stream. Do not wait for
    // the RPC timeout if a host cannot deliver it quickly.
    _headStart = Timer(const Duration(milliseconds: 380), subscribe);
    unawaited(_readTail(activeWatch).whenComplete(subscribe));
  }

  void _follow(int activeWatch, {required bool retry}) {
    final lean = d.onRelay && native == null;
    follow = d.client!
        .watch(
          id,
          options: r.WatchOptions(
            activate: true,
            activateOnOpen: native == null,
            activationAllowed: () =>
                mounted &&
                active &&
                widget.exposed &&
                activeWatch == watchEpoch,
            includeSyncEvents: true,
            maxMessages: lean
                ? 12
                : d.onRelay
                ? 96
                : 240,
            turnWindow: lean
                ? null
                : d.onRelay
                ? const r.TurnWindow(30, 1)
                : const r.TurnWindow(50, 2),
          ),
        )
        .listen(
          (e) {
            if (!mounted || activeWatch != watchEpoch || !d.online) return;
            if (e is r.SessionSyncEvent) {
              _resetPages();
              ready = false;
              ackSent = null;
            }
            if (e is r.SessionSnapshotEvent) {
              ready = true;
              _watchStopped = false;
              _watchRetry?.cancel();
              _watchIssue = null;
            } else if (e is r.TurnEndedEvent) {
              seen = e.turn;
            }
            final priorCursor = transcript.cursor;
            if (transcript.apply(e) || e is r.SessionSyncEvent) {
              if (!followingTail &&
                  (transcript.cursor > priorCursor ||
                      e is r.AssistantStreamEvent)) {
                waitingForLatest = true;
              }
              if (e is r.SessionSnapshotEvent) {
                _takeSnapshot(e);
                flow.reset(
                  transcript.events,
                  projections: transcript.projections,
                );
                syncQueue();
                _resetPages();
                _fillBudget = _fillLimit;
                _prime =
                    lean &&
                    transcript.hasMoreHistory &&
                    !e.isResync &&
                    buildRows().where(ChatPreview.readable).take(16).length <
                        16;
              } else if (e is r.SessionLogEvent) {
                if (flow.apply(e, currentAgent: agent) &&
                    !changing &&
                    !sending &&
                    input.text.isEmpty &&
                    d.filesFor(id).isEmpty) {
                  unawaited(lookup());
                }
                if (e is r.InboxSplicedEvent ||
                    e is r.UserMessageEvent ||
                    e is r.TurnStartedEvent ||
                    e is r.TurnEndedEvent) {
                  syncQueue();
                }
              } else if (e is r.SessionSyncEvent) {
                syncQueue();
              }
              setState(() {});
              ack();
              if (e is r.SessionSnapshotEvent) _schedulePage();
            }
          },
          onError: (Object e) {
            bool current() =>
                mounted && activeWatch == watchEpoch && d.linkReady;
            if (!current()) return;
            final transient = transientConnectionError(e);
            setState(() {
              _resetPages();
              _watchStopped = true;
              ready = false;
              syncQueue();
              if (!transient) {
                d.recentMessages.remove(id);
                _preview = null;
                _earlyPage = null;
              }
              if (!retry || !transient) _watchIssue = explain(e);
            });
            if (retry && transient) {
              _watchRetry = Timer(const Duration(milliseconds: 450), () async {
                if (!current() || !active || !_watchStopped) return;
                if (await d.checkReadConnection() &&
                    current() &&
                    active &&
                    _watchStopped) {
                  setState(() => listen(retry: false));
                }
              });
            }
          },
        );
  }

  void ack() {
    if (_hit != null ||
        !mounted ||
        !widget.exposed ||
        !active ||
        !ready ||
        !followingTail ||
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
          _hit != null ||
          !active ||
          !widget.exposed ||
          !followingTail ||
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
    _headStart?.cancel();
    _loadingDelay?.cancel();
    if (ready && d.mayPreview(id)) {
      d.recentMessages.remember(id, buildRows(), timeline.senders);
    }
    _agentRetry?.cancel();
    _watchRetry?.cancel();
    follow?.cancel();
    d.removeListener(refresh);
    queue.dispose();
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
      sessionId: id,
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
      _agentIssue = null;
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
      if (!transientConnectionError(e)) await lookup();
    } finally {
      if (mounted) setState(() => changing = false);
    }
  }

  Future<void> reviewDraft() async {
    final held = d.heldDraft(id);
    if (held == null) return;
    final restore = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('上一条草稿'),
        content: SingleChildScrollView(
          child: Text(
            [
              if (held.text.isNotEmpty) held.text,
              for (final f in held.files) f.name,
            ].join('\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('丢弃上一条', style: TextStyle(color: ctx.c.error)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(d.hasDraft(id) ? '合并到草稿' : '恢复草稿'),
          ),
        ],
      ),
    );
    if (mounted && restore != null) d.resolveDraft(id, held, restore: restore);
  }

  Future<void> submit({bool steer = false}) async {
    if (d.heldDraft(id) != null) return reviewDraft();
    if (steer && (!busy || native != null)) return;
    final text = input.text.trim();
    if ((text.isEmpty && d.filesFor(id).isEmpty) ||
        sending ||
        changing ||
        !d.online ||
        !ready) {
      return;
    }
    setState(() {
      preparing = true;
      issue = null;
    });
    try {
      final budget = PhotoBudget.estimate(d.client, text, d.filesFor(id));
      final asFiles = budget.needsChoice
          ? await choosePhotoMode(context, budget)
          : false;
      if (!mounted || asFiles == null || !d.online || !ready) return;
      if (agent == null) {
        await lookup(retry: false);
        if (!mounted || !d.linkReady || !ready || agent == null) return;
      }
      await d.send(
        id,
        text,
        agent,
        model: model,
        existing: true,
        steer: steer,
        photosAsFiles: asFiles,
      );
      if (!mounted) return;
      _agentIssue = null;
      backToLatest();
    } catch (e) {
      if (mounted && e is! UnsentPrompt && !transientConnectionError(e)) {
        await lookup();
      }
      if (d.sendIssue(id) == null) issue = explain(e);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  // The newest end of this reversed list is offset zero. History is appended
  // beyond the other end without moving the reader or swapping the live tail.
  int _pageEpoch = 0, _fillBudget = 0;
  bool _pageQueued = false, _prime = false, _retryOlder = false;
  final _historyEdge = GlobalKey();
  double _lastOffset = 0;
  static const _fillLimit = 3;

  void _resetPages() {
    _pageEpoch++;
    _fillBudget = 0;
    _pageQueued = _prime = _retryOlder = older = false;
  }

  bool get _canPage =>
      mounted &&
      !d.demo &&
      ready &&
      active &&
      widget.exposed &&
      !editorOnly &&
      clearSelection == null &&
      d.linkReady &&
      !d.needsAccess &&
      transcript.hasMoreHistory;

  // A lazy list can still report the old maxScrollExtent after prepending
  // hundreds of messages. Use the actual end of its render cache instead.
  bool get _nearStart => _historyEdge.currentContext != null;

  void _schedulePage({bool scrolling = false}) {
    if (!_canPage || _retryOlder || older || _pageQueued) return;
    if (scrolling) {
      // A fast fling can enter a page before the edge widget is built.
      _fillBudget = _fillLimit;
      if (!_nearStart) return;
    }
    if (_fillBudget == 0) return;
    // Wait until the current rows have been painted. A page of tool calls
    // may collapse to one line, so check the actual extent after every page.
    final epoch = _pageEpoch;
    _pageQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _pageEpoch) return;
      _pageQueued = false;
      if (!_canPage || older || _retryOlder || (!_prime && !_nearStart)) return;
      unawaited(more());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> more({bool manual = false}) async {
    if (older || !_canPage) return;
    final epoch = _pageEpoch;
    final generation = d.client!.mux.generation;
    final oldest = transcript.oldestSeq;
    bool current() =>
        mounted &&
        epoch == _pageEpoch &&
        ready &&
        d.linkReady &&
        !d.needsAccess &&
        identical(generation, d.client!.mux.generation) &&
        oldest == transcript.oldestSeq;
    if (manual) _fillBudget = _fillLimit;
    _fillBudget--;
    _prime = _retryOlder = false;
    setState(() => older = true);
    try {
      // A slow preview of a tool-only tail can still have this page in flight.
      final pending = _earlyHistory;
      final page = await (pending != null && pending.before == oldest
          ? pending.page
          : d.client!.history(
              id,
              throughSeq: transcript.cursor,
              beforeSeq: oldest,
              maxMessages: d.onRelay ? 120 : 300,
              turnWindow: d.onRelay
                  ? const r.TurnWindow(80, 4)
                  : const r.TurnWindow(120, 6),
            ));
      if (!current()) return;
      // Only prepend genuinely older events. A stale/overlapping page must
      // never overwrite a live message or trigger a loop at the same cursor.
      final prior = oldest == null
          ? page.events
          : page.events.where((e) => e.seq < oldest).toList(growable: false);
      if (prior.isEmpty && (page.hasMore || page.events.isNotEmpty)) {
        _retryOlder = true;
        return;
      }
      transcript.prependHistory(r.HistoryPage(prior, page.hasMore));
      flow.reset(
        transcript.events,
        projections: transcript.projections,
        keepInbox: true,
      );
      syncQueue();
      mergeEarlier();
    } catch (_) {
      if (current()) _retryOlder = true;
    } finally {
      if (mounted && epoch == _pageEpoch) {
        setState(() => older = false);
        _schedulePage();
      }
    }
  }

  Widget historyEdge() {
    _schedulePage();
    return ConstrainedBox(
      key: _historyEdge,
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        child: older
            ? Semantics(
                label: '正在加载更早的消息',
                liveRegion: true,
                child: const TideActivity(markSize: 26),
              )
            : _retryOlder || _fillBudget == 0
            ? TextButton(
                onPressed: () => more(manual: true),
                child: Text(_retryOlder ? '重试加载更早的消息' : '加载更早的消息'),
              )
            : null,
      ),
    );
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
            seq: 1,
            text: '先看看项目里已有的相册组件。',
            reasoning: '',
          ),
          const r.ToolChatItem(
            callId: 'files',
            seq: 1,
            name: 'read_file',
            arguments:
                '{"path":"lib/gallery.dart","start_line":1,"end_line":80}',
            status: r.ToolStatus.succeeded,
            resultParts: [r.TextPart('GalleryView · 照片列表按拍摄日期排序')],
          ),
          const r.ToolChatItem(
            callId: 'find',
            seq: 1,
            name: 'grep',
            arguments: '{"pattern":"GalleryView","path":"lib"}',
            status: r.ToolStatus.succeeded,
            resultParts: [r.TextPart('lib/gallery.dart · 2 处匹配')],
          ),
          const r.ToolChatItem(
            callId: 'build',
            seq: 1,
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
            seq: i,
            text: items[i],
            reasoning: '',
            isFinalAnswer: true,
          ),
      ],
    ];
  }

  bool openingFile = false;
  Future<void> openFile(SessionFile file, {bool save = false}) async {
    if (openingFile) return;
    openingFile = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await context.push<void>(
        FileViewer(
          client: d.client,
          scope: d.demo ? 'demo' : d.attachmentScope,
          sessionId: id,
          file: file,
          save: save,
        ),
      );
    } finally {
      openingFile = false;
    }
  }

  List<Object> buildRows() {
    if (!d.demo) {
      return timeline.rows(
        native: native,
        changes: flow.changes,
        extras: [
          ...flow.visibleEchoes(d.receipts(id)),
          ...queue.value.items.where((q) => q.steering),
        ],
      );
    }
    final changes = d is SampleDesk
        ? (d as SampleDesk).changes[id] ?? const <AgentChange>[]
        : flow.changes;
    final items =
        foldWork(
            withSwitches(withDeliveries(lines, transcript.events), changes),
          )
          ..addAll(flow.visibleEchoes(d.receipts(id)))
          ..addAll(queue.value.items.where((q) => q.steering));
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
    return items;
  }

  Widget body() {
    if (followingTail || displayed.isEmpty) {
      displayed = _preview?.rows ?? buildRows();
      _displayedSenders = _preview?.senders ?? timeline.senders;
      if (d is SampleDesk) lastDemoCount = (d as SampleDesk).lines(id).length;
    }
    final items = displayed;
    final changes = d.demo
        ? items.whereType<AgentChange>().toList()
        : timeline.changes;
    if (items.isEmpty) {
      if (ready && transcript.hasMoreHistory) return historyEdge();
      if (!d.demo && !ready && (!_showLoading || _watchIssue != null)) {
        return const SizedBox.shrink();
      }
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
    final senders = _displayedSenders;
    Widget render(BuildContext ctx, int index) {
      final line = items[index];
      if (line is AgentChange) {
        return AgentTransition(line, key: ValueKey('agent-${line.seq}'));
      }
      if (line is r.QueuedPrompt) {
        return AcceptedPrompt(
          PromptEcho.fromMessage(
            line.message,
            DateTime.fromMillisecondsSinceEpoch(0),
          ),
          key: ValueKey('steer-${line.id}'),
          compacting: false,
          manage: () => manageSteered(ctx, queue, changePrompt, line.id),
        );
      }
      if (line is PromptEcho) {
        return AcceptedPrompt(
          line,
          compacting: flow.compacting,
          key: ValueKey('accepted-${line.key}'),
        );
      }
      if (line is WorkBlock) {
        return WorkSummary(line, key: ValueKey(line.key));
      }
      if (line is PresentedFiles) {
        return Column(
          key: ValueKey('files-${line.seq}'),
          children: [for (final file in line.files) FileCard(file, openFile)],
        );
      }
      final message = line as r.ChatItem;
      final sender = message is r.AssistantChatItem
          ? senders[message.seq] ??
                changes
                    .where(
                      (change) =>
                          message.seq != null && message.seq! < change.seq,
                    )
                    .firstOrNull
                    ?.from
          : null;
      return MessageLine(
        key: ValueKey(message.key),
        line: message,
        onSelecting: selectionChanged,
        open: openFile,
        examples: d is SampleDesk && message is r.UserChatItem
            ? (d as SampleDesk).sentFiles[(id, message.seq)] ?? const []
            : const [],
        sender: sender ?? agent ?? 'dsh',
      );
    }

    final hit = _hit;
    if (hit != null && ready && followingTail) {
      final start = transcript.oldestSeq ?? 0;
      if (start != _checkedStart) {
        _checkedStart = start;
        _focus = hit.locate(items);
      }
    }
    final target = _focus;
    if (hit != null && target != null) {
      final index = items.indexOf(target);
      if (index >= 0) {
        return HitContext(
          index: index,
          length: items.length,
          item: render,
          earlier: ready && transcript.hasMoreHistory
              ? (_) => historyEdge()
              : null,
        );
      }
    }
    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ListView.builder(
            shrinkWrap: items.length <= 18 && !transcript.hasMoreHistory,
            reverse: true,
            // Build the history sentinel about one screen before it is seen.
            cacheExtent: transcript.hasMoreHistory
                ? (MediaQuery.sizeOf(context).height * .95).clamp(360.0, 960.0)
                : null,
            physics: transcript.hasMoreHistory
                ? const AlwaysScrollableScrollPhysics()
                : null,
            controller: scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(17, 9, 17, 8),
            itemCount:
                items.length + (ready && transcript.hasMoreHistory ? 1 : 0),
            itemBuilder: (ctx, i) => i == items.length
                ? historyEdge()
                : render(ctx, items.length - i - 1),
          ),
        ),
        if (!atEnd || waitingForLatest)
          Positioned(
            right: 14,
            bottom: 10,
            child: waitingForLatest
                ? FilledButton.tonalIcon(
                    key: const ValueKey('new-below'),
                    onPressed: () {
                      clearSelection?.call();
                      scroll.jumpTo(0);
                    },
                    icon: const Icon(CupertinoIcons.arrow_down, size: 16),
                    label: const Text('有新消息'),
                  )
                : FloatingActionButton.small(
                    heroTag: null,
                    tooltip: '回到最新消息',
                    onPressed: () {
                      clearSelection?.call();
                      scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                      );
                    },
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
    final sendProblem = d.sendIssue(id);
    final problem = _watchIssue ?? sendProblem ?? issue ?? _agentIssue;
    final retryAgent =
        _watchIssue == null &&
        sendProblem == null &&
        issue == null &&
        _agentIssue != null;
    final requests = d.requests.where((t) => t.id == id).toList();
    final waiting =
        requests.where((t) => t.eventId == preferred).firstOrNull ??
        requests.firstOrNull;
    final todos = transcript.todos ?? current?.todos ?? <r.TodoItem>[];
    final hit = widget.searchHit;
    final title =
        transcript.title ??
        current?.title ??
        (hit != null && hit.title.isNotEmpty ? hit.title : '新会话');
    void handleProblem() {
      if (_watchIssue != null) {
        setState(() => listen());
      } else if (d.heldDraft(id) != null) {
        reviewDraft();
      } else if (sendProblem != null) {
        d.dismissSendIssue(id);
      } else if (retryAgent) {
        setState(() => _agentIssue = null);
        unawaited(lookup(preserveDraft: true));
      } else {
        setState(() => issue = null);
      }
    }

    final space = ComposerSpace(ctx);
    final short = space.height < 380;
    // A keyboard can leave room for only a title and the editor. Do not
    // acknowledge messages behind it. Keep the existing scroll position.
    if (editorOnly != space.hideBar) {
      editorOnly = space.hideBar;
      if (!editorOnly) _schedulePage();
      if (followingTail) {
        waitingForLatest = false;
        ack();
      }
    }
    final queued = native == null
        ? queue.value.items.where((q) => !q.steering).length
        : 0;
    final inline = space.compact(
      rows: [
        if (d.filesFor(id).isNotEmpty) 1,
        if (d.uploads.containsKey(id)) 1,
        if (problem != null) 1,
        if (waiting != null) 1,
        if (queued > 0) 1,
        if (!d.linkReady && !short) 1,
        if (_hit != null && !short) 1,
      ].length,
    );
    return ComposerScaffold(
      appBar: space.hideBar
          ? null
          : AppBar(
              titleSpacing: 0,
              toolbarHeight: space.bar,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  _ConnectionLine(
                    folder: current?.folder,
                    mode: d.connection,
                    response: d.responseLabel,
                    connected: d.online,
                    busy: busy,
                    independent: native != null,
                    syncing:
                        _preview != null && _showLoading && !ready && d.online,
                  ),
                ],
              ),
              actions: [
                if (_hit != null && (short || inline))
                  IconButton(
                    tooltip: '回到最新消息',
                    onPressed: backToLatest,
                    icon: const Icon(
                      CupertinoIcons.arrow_down_circle,
                      size: 20,
                    ),
                  ),
                if (widget.toggleLayout != null)
                  LayoutToggle(
                    split: widget.split,
                    toggle: widget.toggleLayout!,
                  ),
                IconButton(
                  tooltip: '会话操作',
                  icon: const Icon(CupertinoIcons.ellipsis_circle),
                  onPressed: () => menu(todos),
                ),
              ],
            ),
      body: SafeArea(
        top: space.hideBar,
        child: centered(
          Column(
            children: [
              if (!inline && !short && _hit != null)
                HitBar(
                  _hit!,
                  latest: backToLatest,
                  updated: waitingForLatest,
                  loading: _canSeek && older,
                  seek: _canSeek ? seekEarlier : null,
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: editorOnly,
                      child: NotificationListener<OverscrollNotification>(
                        onNotification: (n) {
                          // After a batch of only collapsed tools the list can
                          // still be too short to change the scroll offset.
                          if (n.depth == 0 &&
                              n.metrics.axis == Axis.vertical &&
                              n.overscroll > 0 &&
                              n.dragDetails != null) {
                            _schedulePage(scrolling: true);
                          }
                          return false;
                        },
                        child: body(),
                      ),
                    ),
                    if (editorOnly)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 19),
                        child: Row(
                          children: [
                            AgentMark(agent ?? native ?? 'dsh', size: 18),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                problem ?? title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ctx.t.labelLarge?.copyWith(
                                  color: problem != null
                                      ? ctx.c.error
                                      : ctx.c.onSurface,
                                ),
                              ),
                            ),
                            if (waitingForLatest)
                              Text(
                                '有新消息',
                                style: ctx.t.bodySmall?.copyWith(
                                  color: ctx.c.primary,
                                ),
                              )
                            else if (waiting != null)
                              Text(
                                waiting.kind,
                                style: ctx.t.bodySmall?.copyWith(
                                  color: ctx.amber,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (!inline && !widget.split && !short)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ConnectionNotice(d),
                ),
              if (!inline && d.linkReady && problem != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: short ? 48 : 108),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Hint(
                      problem,
                      error: true,
                      action: _watchIssue != null || retryAgent
                          ? '重试'
                          : d.heldDraft(id) != null
                          ? '查看草稿'
                          : '知道了',
                      onTap: handleProblem,
                    ),
                  ),
                ),
              if (!inline && waiting != null)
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
              if (!inline && native == null) QueueStrip(queue, changePrompt),
              Composer(
                inline: inline,
                hiddenCount:
                    requests.length + queued + (problem != null ? 1 : 0),
                extraActions: [
                  if (problem != null)
                    (
                      icon: CupertinoIcons.info_circle,
                      title: problem,
                      tap: handleProblem,
                    ),
                  if (waiting != null)
                    (
                      icon: CupertinoIcons.chat_bubble_text,
                      title: '${waiting.kind} · ${waiting.label}',
                      tap: !d.online
                          ? null
                          : requests.length > 1
                          ? chooseRequest
                          : () => task(waiting),
                    ),
                  if (queued > 0)
                    (
                      icon: Icons.format_list_bulleted_rounded,
                      title: '排队 · $queued',
                      tap: () => showQueue(ctx, queue, changePrompt),
                    ),
                  if (space.hideBar)
                    (
                      icon: CupertinoIcons.ellipsis_circle,
                      title: '会话操作',
                      tap: () => menu(todos),
                    ),
                ],
                desk: d,
                sessionId: id,
                controller: input,
                send: submit,
                agent: agent,
                pickModel: native == null ? chooseModel : null,
                model: model?.name,
                effort:
                    model?.effortLabel ??
                    (model == null && agent == d.selected[id]
                        ? d.implicitEffortLabel(id)
                        : null),
                enabled: d.online && ready,
                pending: changing || sending,
                running: busy && native == null,
                steer: busy && native == null
                    ? () => submit(steer: true)
                    : null,
                stop: busy && !d.demo ? stop : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionLine extends StatelessWidget {
  const _ConnectionLine({
    required this.folder,
    required this.mode,
    required this.response,
    required this.connected,
    required this.busy,
    required this.independent,
    required this.syncing,
  });
  final String? folder;
  final String mode;
  final String? response;
  final bool connected, busy, independent, syncing;

  @override
  Widget build(BuildContext context) {
    final label = context.t.bodySmall!;
    final location = folder?.trim();
    final state = syncing
        ? '同步中'
        : busy && connected
        ? '运行中'
        : independent
        ? '独立会话'
        : null;
    return LayoutBuilder(
      builder: (ctx, box) {
        final em = MediaQuery.textScalerOf(ctx).scale(label.fontSize!);
        final short = box.maxWidth < em * 10 && mode.contains(' ');
        final route = short ? mode.split(' ').first : mode;
        final showState =
            state != null && box.maxWidth > em * (state.length + 8);
        return Row(
          children: [
            if (location != null && location.isNotEmpty) ...[
              Flexible(
                child: Text(
                  location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: label,
                ),
              ),
              Text(' · ', style: label),
            ],
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth * (showState ? 0.52 : 0.76),
              ),
              child: Text(
                route,
                key: const ValueKey('chat-connection'),
                semanticsLabel: mode,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: label.copyWith(
                  color: connected ? ctx.c.primary : ctx.c.onSurfaceVariant,
                ),
              ),
            ),
            if (response != null && box.maxWidth >= em * (showState ? 24 : 19))
              Text(' · $response', style: label),
            if (showState)
              Text(
                ' · $state',
                style: label.copyWith(
                  color: busy ? ctx.good : ctx.c.onSurfaceVariant,
                ),
              ),
          ],
        );
      },
    );
  }
}

class MessageLine extends StatelessWidget {
  const MessageLine({
    super.key,
    required this.line,
    required this.sender,
    required this.open,
    this.onSelecting,
    this.examples = const [],
  });
  final OpenFile open;
  final SelectionListenerCallback? onSelecting;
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
                ReadingSelection(
                  onSelecting: onSelecting,
                  child: MessageText(
                    content.text,
                    style: ctx.t.bodyLarge!.copyWith(
                      color: ctx.c.onPrimaryContainer,
                      height: 1.5,
                    ),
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
      final prefix = item.streaming
          ? diagramPrefix(item.text)
          : item.text.length;
      final rest = prefix == 0
          ? item.text
          : item.text
                .substring(prefix)
                .replaceFirst(RegExp(r'^\r?\n(?:[ \t]*\r?\n)?'), '');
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
            ReadingSelection(
              onSelecting: onSelecting,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (prefix > 0)
                    MarkdownBody(
                      blockSyntaxes: flowchartFences,
                      inlineSyntaxes: contentLinkSyntaxes,
                      builders: flowchartBuilders,
                      data: item.text.substring(0, prefix),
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
                            : SelectionContainer.disabled(
                                child: FileCard(
                                  SessionFile.workspace(path, description: alt),
                                  open,
                                ),
                              );
                      },
                      onTapLink: (_, href, _) => followContentLink(
                        context,
                        href,
                        openFile: (path) => open(SessionFile.workspace(path)),
                      ),
                    ),
                  if (rest.isNotEmpty) ...[
                    if (prefix > 0) const SizedBox(height: 8),
                    Text(rest, style: ctx.t.bodyLarge!.copyWith(height: 1.52)),
                  ],
                ],
              ),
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
    final notice = item as r.NoticeChatItem;
    return Hint(
      notice.kind == 'blocked' ? '本轮执行被阻止。' : notice.text,
      error: notice.kind == 'error',
    );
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
