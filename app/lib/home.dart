import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'about.dart';
import 'adaptive.dart';
import 'chat.dart';
import 'composer.dart';
import 'desk.dart';
import 'models_sheet.dart';
import 'next_step.dart';
import 'pending.dart';
import 'recovery.dart';
import 'feed.dart';
import 'style.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.desk});
  final Desk desk;
  @override
  State<Home> createState() => _HomeState();
}

enum InboxTab { all, unread, running }

typedef _Selection = ({String id, String? issue, RequestTap? request});

class _HomeState extends State<Home> {
  Desk get d => widget.desk;
  final navigator = GlobalKey<NavigatorState>();
  _Selection? selected;
  bool split = false, wide = false;
  Future<void> toggleLayout() async {
    try {
      await d.setSplit(!d.splitPreferred);
    } catch (_) {
      if (mounted) context.tell('已切换布局，暂时无法记住偏好。');
    }
  }

  void clearSelection() {
    FocusManager.instance.primaryFocus?.unfocus();
    navigator.currentState?.popUntil((r) => r.isFirst);
    setState(() => selected = null);
  }

  void resetFilters() => setState(() {
    tab = InboxTab.all;
    scope = null;
    engine = null;
    query.clear();
    search = false;
  });

  String? scope, engine;
  InboxTab tab = InboxTab.all;
  final query = TextEditingController();
  final draftFocus = FocusNode();
  late final draft = TextEditingController(text: d.drafts['']);
  bool search = false, sending = false;
  String? get activeProject =>
      d.spaces.where((w) => w.workspaceId == scope).firstOrNull?.workspaceId;
  String workspaceName(String? id, String fallback) {
    final w = d.spaces.where((w) => w.workspaceId == id).firstOrNull;
    return w == null
        ? fallback
        : w.title.isEmpty
        ? shortPath(w.path)
        : w.title;
  }

  Set<String>? get scopeIds {
    final active = d.spaces.where((w) => w.workspaceId == scope).firstOrNull;
    if (active == null) return null;
    return {
      ...active.sessionIds,
      ...d.localWorkspaces.entries
          .where((e) => e.value == active.workspaceId)
          .map((e) => e.key),
    };
  }

  @override
  void initState() {
    super.initState();
    draft.addListener(save);
  }

  void save() {
    final changed = d.drafts.containsKey('') == draft.text.isEmpty;
    if (draft.text.isEmpty) {
      d.drafts.remove('');
    } else {
      d.drafts[''] = draft.text;
    }
    if (changed && mounted) setState(() {});
  }

  @override
  void dispose() {
    draftFocus.dispose();
    draft.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> open(String id, {String? issue, String? requestId}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (selected != null) {
      navigator.currentState?.popUntil((r) => r.settings is MaterialPage);
    }
    d.visited(id);
    setState(
      () => selected = (
        id: id,
        issue: issue,
        request: requestId == null ? null : RequestTap(requestId),
      ),
    );
  }

  void followStep(NextStep next) {
    if (next.workspace == null) {
      open(next.topic.id);
      return;
    }
    if (sending ||
        d.hasDraft('') ||
        !d.online ||
        !d.available(next.topic.engine)) {
      context.tell('已保留当前的草稿和选择。');
      return;
    }
    if (!d.spaces.any((w) => w.workspaceId == next.workspace)) return;
    if (split && selected != null) clearSelection();
    setState(() {
      d.newAgent = next.topic.engine;
      d.newProject = next.workspace;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) draftFocus.requestFocus();
    });
  }

  Future<void> newChat() async {
    final text = draft.text.trim();
    if (sending ||
        !d.online ||
        d.needsAccess ||
        (text.isEmpty && d.filesFor('').isEmpty)) {
      return;
    }
    final project = d.newProject;
    final target = d.newAgent;
    final model = d.newModel;
    if (!d.available(target)) {
      context.tell('这个 Agent 已不可用，请重新选择。');
      return;
    }
    setState(() => sending = true);
    String? id, problem;
    var submitted = false;
    try {
      id = await d.create(project);
      if (text.isNotEmpty) d.drafts[id] = text;
      d.moveAttachments(id);
      if (!mounted) return;
      if (target != null) await d.configureNew(id, target, model);
      final expected = target ?? await d.readAgent(id);
      if (!mounted) return;
      submitted = true;
      await d.send(id, text, expected, model: model);
      HapticFeedback.lightImpact();
    } catch (e) {
      problem = explain(e);
      if (submitted && e is! Issue) problem += ' 请核对会话后再决定是否重发。';
    } finally {
      if (mounted) setState(() => sending = false);
    }
    if (!mounted) return;
    if (id == null) {
      context.tell(problem ?? '无法创建会话，请刷新后重试。');
      return;
    }
    draft.clear();
    if (!mounted) return;
    setState(() {
      tab = InboxTab.all;
      engine = null;
      scope = project;
    });
    unawaited(d.refresh());
    await open(id, issue: problem);
  }

  Future<void> chooseModel() async {
    final picked = await pickModel(
      context,
      d,
      engine: d.newAgent,
      model: d.newModel,
    );
    if (!mounted || picked == null) return;
    setState(() {
      d.newAgent = picked.engine;
      d.newModel = picked.model;
    });
  }

  Future<void> project(bool filter) async {
    final result = await pickProject(
      context,
      d,
      filter ? activeProject : d.newProject,
      filter: filter,
    );
    if (result == null || !mounted) return;
    setState(() {
      d.newProject = result.isEmpty ? null : result;
      if (filter) {
        scope = d.newProject;
      }
    });
  }

  Future<void> settings() async {
    final action = await sheet<String>(
      context,
      Builder(
        builder: (ctx) => ListenableBuilder(
          listenable: d,
          builder: (ctx, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Section('连接与设置'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  CupertinoIcons.desktopcomputer,
                  color: ctx.c.primary,
                ),
                title: Text(d.hostName),
                subtitle: Text(d.demo ? '离线体验 · 仅使用本机样例' : d.connection),
              ),
              if (!d.demo) ...[
                if (d.account != null)
                  Text(d.account!.serverUrl.origin, style: ctx.t.bodySmall),
                if (!d.feed.ready && d.readUnsupported)
                  const Hint('暂时无法同步未读状态，请检查电脑连接。', error: true),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(CupertinoIcons.refresh),
                  title: const Text('重新检查连接'),
                  onTap: () => Navigator.pop(ctx, 'retry'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(CupertinoIcons.arrow_right_arrow_left),
                  title: const Text('切换电脑'),
                  onTap: () => Navigator.pop(ctx, 'switch'),
                ),
              ],
              const Divider(),
              if (wide)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.vertical_split_outlined),
                  title: const Text('左右分栏'),
                  value: d.splitPreferred,
                  onChanged: (_) => toggleLayout(),
                ),
              if (d.togetherReady ||
                  d.showExtra ||
                  d.demo && foldedCopies(d.topics).isNotEmpty)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(CupertinoIcons.square_stack),
                  title: const Text('合并重复会话'),
                  value: !d.showExtra,
                  onChanged: (value) async {
                    try {
                      await d.setExtras(!value);
                    } catch (_) {
                      if (ctx.mounted) ctx.tell('未能保存显示偏好。');
                    }
                  },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const TideMark(size: 26),
                title: const Text('关于潮信'),
                trailing: const Icon(CupertinoIcons.chevron_right, size: 16),
                onTap: () => Navigator.pop(ctx, 'about'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'logout'),
                child: Text(
                  d.demo ? '退出体验' : '退出并注销本机',
                  style: TextStyle(color: ctx.c.error),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'about') {
      await context.push(const AboutTide());
      return;
    }
    if (action == 'retry') {
      await d.resume(force: true);
      return;
    }
    final revoke = action == 'logout';
    if (!d.demo &&
        (revoke || d.hasDrafts) &&
        !await ask(
          context,
          revoke ? '退出 Remote？' : '切换电脑？',
          revoke ? '本机草稿将清空。下次需要重新登录或配对。' : '切换电脑会清空本机草稿。',
          revoke ? '退出' : '切换',
          danger: true,
        )) {
      return;
    }
    try {
      await d.signOut?.call(revoke);
    } catch (e) {
      if (mounted) context.tell(explain(e));
    }
  }

  Future<void> toggle(Topic t) async {
    try {
      await d.mark(t.id, d.state(t.id).unread ? 'read' : 'unread');
      HapticFeedback.selectionClick();
    } catch (e) {
      if (mounted) context.tell(explain(e));
    }
  }

  Future<void> actions(Topic t) async {
    final value = await sheet<String>(
      context,
      Builder(
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t.title,
              style: ctx.t.titleMedium,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: d,
              builder: (context, _) => _SessionFacts(d.find(t.id) ?? t),
            ),
            const SizedBox(height: 12),
            const Divider(),
            if (t.native == null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  d.pinned.contains(t.id)
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                ),
                title: Text(d.pinned.contains(t.id) ? '取消置顶' : '置顶会话'),
                onTap: d.online ? () => Navigator.pop(ctx, 'pin') : null,
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                d.state(t.id).unread
                    ? Icons.mark_chat_read_outlined
                    : Icons.mark_chat_unread_outlined,
              ),
              title: Text(d.state(t.id).unread ? '标为已读' : '标为未读'),
              enabled: d.canRead,
              onTap: () => Navigator.pop(ctx, 'mark'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(CupertinoIcons.doc_on_doc),
              title: const Text('复制会话标题'),
              onTap: () => Navigator.pop(ctx, 'copy'),
            ),
          ],
        ),
      ),
    );
    if (value == 'pin') {
      try {
        await d.pin(t.id, !d.pinned.contains(t.id));
      } catch (e) {
        if (mounted) context.tell(explain(e));
      }
    }
    if (value == 'mark') await toggle(t);
    if (value == 'copy') await Clipboard.setData(ClipboardData(text: t.title));
  }

  Widget askRow(Task task, {BuildContext? sheetContext}) => PendingRow(
    task: task,
    title: d.find(task.id)?.title,
    onTap: () {
      if (sheetContext != null) Navigator.pop(sheetContext);
      open(task.id, requestId: task.eventId);
    },
  );

  Widget heading(BuildContext ctx, List<Task> needs, List<NextStep> advice) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!d.online)
                ConnectionNotice(d, settings: settings)
              else if (d.problem != null || d.workspaceProblem != null)
                Hint(
                  d.problem ?? d.workspaceProblem!,
                  error: d.problem != null,
                  action: '重试',
                  onTap: () => d.resume(force: true),
                ),
              if (d.online &&
                  d.readUnsupported &&
                  d.problem == null &&
                  d.workspaceProblem == null)
                Hint('电脑未开放已读同步', action: '查看', onTap: settings),
              if (!search && needs.isNotEmpty) ...[
                const SizedBox(height: 9),
                Material(
                  clipBehavior: Clip.antiAlias,
                  color: ctx.honey,
                  borderRadius: BorderRadius.circular(15),
                  child: Column(
                    children: [
                      for (final req in needs.take(2)) ...[
                        if (req != needs.first)
                          const Divider(indent: 56, endIndent: 14),
                        askRow(req),
                      ],
                      if (needs.length > 2)
                        TextButton(
                          onPressed: () => sheet(
                            ctx,
                            Builder(
                              builder: (sheetCtx) => Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Section('等你处理'),
                                  for (final req in needs)
                                    askRow(req, sheetContext: sheetCtx),
                                ],
                              ),
                            ),
                          ),
                          child: Text('全部 ${needs.length} 项请求'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (advice.isNotEmpty)
          NextCard(
            key: ValueKey((tab, scope, engine)),
            steps: advice,
            open: followStep,
          ),
      ],
    );
  }

  Widget tabs(BuildContext ctx, List<Topic> scoped, VoidCallback top) {
    final count =
        d.unreadCount ?? scoped.where((s) => d.state(s.id).unread).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (d.loading || d.filtering) const Center(child: TideActivity()),
        LayoutBuilder(
          builder: (ctx, box) {
            final height = MediaQuery.textScalerOf(ctx).scale(14);
            return Padding(
              padding: const EdgeInsets.fromLTRB(7, 0, 9, 0),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final f in InboxTab.values)
                            if (f != InboxTab.unread ||
                                d.feed.ready ||
                                d.feed.records.isNotEmpty ||
                                tab == f)
                              InkWell(
                                onTap: () {
                                  if (tab == f) {
                                    top();
                                  } else {
                                    setState(() => tab = f);
                                  }
                                },
                                borderRadius: BorderRadius.circular(11),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: box.maxWidth < 360 ? 6 : 9,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 46,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const SizedBox(height: 6),
                                        Text(
                                          switch (f) {
                                            InboxTab.all => '最近',
                                            InboxTab.unread => '未读 $count',
                                            InboxTab.running => '进行中',
                                          },
                                          style: ctx.t.titleSmall!.copyWith(
                                            fontSize: box.maxWidth < 360
                                                ? 13
                                                : 14,
                                            color: tab == f
                                                ? ctx.c.primary
                                                : ctx.c.onSurfaceVariant,
                                            fontWeight: tab == f
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        AnimatedContainer(
                                          duration: ctx.motion(160),
                                          width: tab == f ? 18 : 0,
                                          height: 2.5,
                                          decoration: BoxDecoration(
                                            color: ctx.c.primary,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (box.maxWidth * .39).clamp(106.0, 192.0),
                    ),
                    child: TextButton.icon(
                      key: const ValueKey('workspace-filter'),
                      onPressed: () => project(true),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        minimumSize: const Size(44, 46),
                      ),
                      icon: Icon(
                        CupertinoIcons.folder,
                        size: height.clamp(15.0, 18.0),
                      ),
                      label: Text(
                        workspaceName(activeProject, '全部工作区'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const Divider(),
      ],
    );
  }

  Widget row(BuildContext ctx, Topic s) {
    final state = d.state(s.id), isNew = state.unread;
    final queued = d.drafts[s.id]?.trim() ?? d.filesFor(s.id).firstOrNull?.name;
    final meta = [
      s.folder,
      if (s.native != null) '独立',
      agentName(s.engine),
      if (!s.busy && isNew && state.failed) '执行失败',
    ].join(' · ');
    return Dismissible(
      key: ValueKey(s.id),
      direction: d.canRead
          ? DismissDirection.endToStart
          : DismissDirection.none,
      confirmDismiss: (_) async {
        await toggle(s);
        return false;
      },
      background: Container(
        color: ctx.c.primaryContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        child: Text(
          isNew ? '标为已读' : '标为未读',
          style: TextStyle(color: ctx.c.primary),
        ),
      ),
      child: Semantics(
        label: d.feed.ready ? (isNew ? '未读' : '已读') : null,
        child: InkWell(
          onTap: () => open(s.id),
          onLongPress: () => actions(s),
          child: AnimatedContainer(
            duration: ctx.motion(160),
            color: split && selected?.id == s.id
                ? ctx.c.primaryContainer
                : Colors.transparent,
            padding: const EdgeInsets.fromLTRB(15, 9, 15, 9),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AgentMark(s.engine, size: 33),
                    if (isNew)
                      Positioned(
                        right: -3,
                        top: -2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: ctx.c.primary,
                            shape: BoxShape.circle,
                            border: Border.all(width: 2, color: ctx.c.surface),
                          ),
                          child: const SizedBox.square(dimension: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ctx.t.titleMedium!.copyWith(
                          fontSize: 15,
                          fontWeight: isNew ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        queued != null && queued.isNotEmpty
                            ? '草稿  $queued'
                            : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ctx.t.bodySmall!.copyWith(
                          color: queued != null
                              ? ctx.amber
                              : s.busy
                              ? ctx.good
                              : ctx.c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      timeLabel(s.time),
                      style: ctx.t.bodySmall!.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 16,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (d.pinned.contains(s.id))
                            Icon(
                              Icons.push_pin_rounded,
                              semanticLabel: '已置顶',
                              size: 14,
                              color: ctx.c.primary,
                            ),
                          if (s.busy)
                            Icon(
                              CupertinoIcons.waveform,
                              size: 17,
                              color: ctx.good,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget compose() => Composer(
    desk: d,
    controller: draft,
    focus: draftFocus,
    send: newChat,
    create: true,
    agent: d.available(d.newAgent) ? d.newAgent : null,
    pickModel: chooseModel,
    model: d.available(d.newAgent) ? d.newModel?.name : '重新选择',
    project: workspaceName(d.newProject, '默认目录'),
    pickSpace: () => project(false),
    pending: sending,
    enabled: d.online && !d.needsAccess,
  );
  Widget listPane(BuildContext ctx) {
    if (!d.available(engine)) engine = null;
    final folded = d.demo && !d.showExtra
        ? foldedCopies(d.topics)
        : const <String>{};
    final ids = scopeIds;
    final q = query.text.trim().toLowerCase();
    d.applyFilters(
      query: q,
      tab: tab.name,
      engine: engine,
      workspace: activeProject,
    );
    bool accepts(Topic t) =>
        !folded.contains(t.id) &&
        (engine == null || t.engine == engine) &&
        (ids == null || ids.contains(t.id));
    final scoped = d.topics.where(accepts).toList();
    final list = scoped
        .where(
          (s) =>
              (tab != InboxTab.unread || d.state(s.id).unread) &&
              (tab != InboxTab.running || s.busy) &&
              '${s.title} ${s.folder} ${agentName(s.engine)} ${s.engine}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();
    final more = d.hasMore && !d.filtering;
    // A workspace narrows browsing, never the questions waiting for the user.
    final needs = d.tasks.where((task) {
      final topic = d.find(task.id);
      return engine == null || topic?.engine == engine;
    }).toList();
    final advice = search || d.needsAccess
        ? const <NextStep>[]
        : nextSteps(
            d,
            [
              ...list.take(30),
              ...d.pinExtras.where(
                (t) =>
                    accepts(t) &&
                    (tab != InboxTab.unread || d.state(t.id).unread) &&
                    (tab != InboxTab.running || t.busy),
              ),
            ],
            current: split ? selected?.id : null,
            onlySessions: tab != InboxTab.all,
          );
    final options = d.availableAgents;
    return Scaffold(
      body: SafeArea(
        child: centered(
          SessionFeed(
            identity: (tab, scope, engine, d.showExtra, search, q),
            intro: heading(ctx, needs, advice),
            tabs: (top) => tabs(ctx, scoped, top),
            rail: !search && options.length > 1
                ? EngineRail(
                    value: engine,
                    options: options,
                    change: (id) => setState(() => engine = id),
                  )
                : null,
            composer: !search && !split && !d.needsAccess ? compose() : null,
            locked: sending,
            refresh: () => d.resume(force: true),
            more: more && d.moreProblem == null
                ? () => unawaited(d.loadMore())
                : null,
            appBar: SliverAppBar(
              primary: false,
              floating: !search,
              pinned: search,
              scrolledUnderElevation: 0,
              automaticallyImplyLeading: false,
              titleSpacing: 13,
              toolbarHeight: MediaQuery.textScalerOf(
                ctx,
              ).scale(31).clamp(56.0, 90.0),
              title: search
                  ? TextField(
                      autofocus: true,
                      controller: query,
                      style: ctx.t.bodyMedium,
                      decoration: const InputDecoration(
                        hintText: '标题、工作区或 Agent',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    )
                  : InkWell(
                      onTap: settings,
                      borderRadius: BorderRadius.circular(12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!d.online && !d.failed)
                            const TideActivity(markSize: 35)
                          else
                            const TideMark(size: 35),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '潮信',
                                  style: ctx.t.titleLarge,
                                  maxLines: 1,
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 6.5,
                                      color: !d.online
                                          ? ctx.amber
                                          : d.demo
                                          ? ctx.c.onSurfaceVariant
                                          : ctx.good,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        d.connection,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ctx.t.bodySmall!.copyWith(
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      CupertinoIcons.chevron_down,
                                      size: 11,
                                      color: ctx.c.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
              actions: [
                if (search)
                  TextButton(
                    onPressed: () {
                      query.clear();
                      setState(() => search = false);
                    },
                    child: const Text('取消'),
                  )
                else ...[
                  IconButton(
                    tooltip: '搜索',
                    onPressed: () => setState(() => search = true),
                    icon: const Icon(CupertinoIcons.search, size: 22),
                  ),
                  if (wide && !split)
                    LayoutToggle(split: false, toggle: toggleLayout),
                  if (split && selected != null)
                    IconButton(
                      tooltip: '新会话',
                      onPressed: clearSelection,
                      icon: const Icon(CupertinoIcons.square_pencil, size: 22),
                    ),
                ],
                const SizedBox(width: 6),
              ],
            ),
            rowCount: list.length + (list.isEmpty || more ? 1 : 0),
            builder: (context, i) {
              if (more && i == list.length) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  child: d.fetchingMore
                      ? const Center(child: TideActivity())
                      : d.moreProblem != null
                      ? Hint(
                          d.moreProblem!,
                          error: true,
                          action: '重试',
                          onTap: d.loadMore,
                        )
                      : TextButton(
                          onPressed: d.loadMore,
                          child: const Text('加载更多会话'),
                        ),
                );
              }
              if (list.isEmpty && d.needsAccess) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        CupertinoIcons.desktopcomputer,
                        color: ctx.c.primary,
                        size: 32,
                      ),
                      const SizedBox(height: 16),
                      Text('在电脑上允许手机读取', style: ctx.t.titleLarge),
                      const SizedBox(height: 8),
                      const Text('在电脑的 DSH → 插件 → 潮信里，点「允许手机读取」。'),
                      const SizedBox(height: 10),
                      Text(
                        '找不到按钮？请确认已安装潮信，启用 Remote 主机模式，并在 Remote 插件权限里检查 dsh-tide。',
                        style: ctx.t.bodySmall,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                        onPressed: () => d.resume(force: true),
                        icon: const Icon(CupertinoIcons.refresh, size: 18),
                        label: const Text('重新检查'),
                      ),
                    ],
                  ),
                );
              }
              if (list.isEmpty && d.problem != null) {
                return const SizedBox.shrink();
              }
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  child: Hint(
                    d.loading
                        ? '正在同步电脑上的会话…'
                        : d.filtering
                        ? '正在筛选会话…'
                        : search
                        ? '没有匹配的会话。'
                        : tab == InboxTab.unread
                        ? '已经读完了。'
                        : tab == InboxTab.running
                        ? '当前没有运行中的会话。'
                        : d.topics.isEmpty
                        ? '还没有会话。在下方写下第一条消息。'
                        : '当前筛选没有会话。',
                    action: d.topics.isNotEmpty && !search ? '清除筛选' : null,
                    onTap: resetFilters,
                  ),
                );
              }
              return row(ctx, list[i]);
            },
          ),
        ),
      ),
    );
  }

  Widget emptyDetail(BuildContext ctx) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: Text(d.needsAccess ? '连接电脑' : '新会话'),
      actions: [
        LayoutToggle(split: true, toggle: toggleLayout),
        const SizedBox(width: 6),
      ],
    ),
    body: SafeArea(
      top: false,
      child: centered(
        Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: const AspectRatio(
                            aspectRatio: 2.3,
                            child: Coast(motion: false),
                          ),
                        ),
                      ),
                      const SizedBox(height: 19),
                      Text(
                        d.needsAccess ? '等待电脑授权' : '从左侧打开会话',
                        style: ctx.t.titleMedium,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        d.needsAccess ? '授权后，在左侧点「重新检查」' : '也可以在下方直接发消息',
                        style: ctx.t.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!d.needsAccess) compose(),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (ctx, _) => LayoutBuilder(
      builder: (ctx, box) {
        final media = MediaQuery.of(ctx);
        final plan = PanePlan.of(
          box.biggest,
          media.displayFeatures,
          d.splitPreferred,
        );
        wide = plan.canSplit;
        split = plan.split;
        final current = selected;
        final visible = ModalRoute.isCurrentOf(context) ?? true;
        final bounds = plan.bounds;
        Widget area(
          double width,
          Widget content, {
          bool leading = true,
          bool trailing = true,
        }) {
          final top = bounds.top > 0 ? 0.0 : media.padding.top;
          final bottom = (bounds.bottom < box.maxHeight)
              ? 0.0
              : media.padding.bottom;
          final padding = EdgeInsets.fromLTRB(
            leading ? media.padding.left : 0,
            top,
            trailing ? media.padding.right : 0,
            bottom,
          );
          return MediaQuery(
            data: media.copyWith(
              size: Size(width, bounds.height),
              padding: padding,
              viewInsets: media.viewInsets.copyWith(
                bottom:
                    (media.viewInsets.bottom - (box.maxHeight - bounds.bottom))
                        .clamp(0.0, bounds.height),
              ),
              displayFeatures: const [],
            ),
            child: content,
          );
        }

        final rightWidth =
            bounds.width - (split ? plan.listWidth + plan.gap : 0);
        final detail = NavigatorPopHandler<Object?>(
          onPopWithResult: (result) {
            navigator.currentState?.maybePop(result);
          },
          child: Navigator(
            key: navigator,
            pages: [
              MaterialPage<void>(
                key: const ValueKey('home-index'),
                child: Builder(
                  builder: (context) =>
                      split ? emptyDetail(context) : listPane(context),
                ),
              ),
              if (current != null)
                MaterialPage<void>(
                  key: ValueKey('detail-${current.id}'),
                  child: Chat(
                    desk: d,
                    initial: current.id,
                    initialIssue: current.issue,
                    requestTap: current.request,
                    exposed: visible,
                    split: split,
                    toggleLayout: wide ? toggleLayout : null,
                  ),
                ),
            ],
            onDidRemovePage: (page) {
              if (mounted && page.key == ValueKey('detail-${selected?.id}')) {
                setState(() => selected = null);
              }
            },
          ),
        );
        return ColoredBox(
          color: ctx.c.surface,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: bounds,
                child: Row(
                  children: [
                    if (split) ...[
                      SizedBox(
                        key: const ValueKey('list-pane'),
                        width: plan.listWidth,
                        child: area(
                          plan.listWidth,
                          Semantics(
                            container: true,
                            explicitChildNodes: true,
                            child: Builder(builder: listPane),
                          ),
                          trailing: false,
                        ),
                      ),
                      SizedBox(
                        width: plan.gap,
                        child: ColoredBox(
                          color: ctx.c.outlineVariant,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ],
                    Expanded(
                      key: const ValueKey('content-pane'),
                      child: Semantics(
                        container: true,
                        explicitChildNodes: true,
                        child: area(rightWidth, detail, leading: !split),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// A DSH session can delegate execution to a different agent.
class _SessionFacts extends StatelessWidget {
  const _SessionFacts(this.topic);
  final Topic topic;

  @override
  Widget build(BuildContext context) {
    final native = topic.native;
    final owner = native ?? 'dsh';
    const markSize = 18.0;
    TableRow fact(String label, Widget mark, String value) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 18),
          child: Text(label, style: context.t.bodySmall),
        ),
        Padding(
          key: ValueKey('fact-$label'),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              mark,
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  style: context.t.bodyMedium,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Table(
      key: const ValueKey('session-facts'),
      columnWidths: const {0: IntrinsicColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        fact(
          '工作区',
          // The 192 px agent tiles have a 104 px glyph inside a white rim.
          Container(
            width: markSize,
            height: markSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xffe5e7eb), width: .56),
              borderRadius: BorderRadius.circular(5),
            ),
            child: const Icon(
              CupertinoIcons.folder_fill,
              size: 10.5,
              color: ocean,
            ),
          ),
          topic.folder,
        ),
        fact(
          '会话归属',
          AgentMark(owner, size: markSize),
          native == null ? agentName(owner) : '${agentName(owner)}（独立会话）',
        ),
        fact(
          '执行助手',
          AgentMark(topic.engine, size: markSize),
          agentName(topic.engine),
        ),
      ],
    );
  }
}
