import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'dart:async';
import 'allowance_view.dart';
import 'desk.dart';
import 'quota.dart';
import 'style.dart';

typedef ModelPick = ({String? engine, LaunchModel? model});

Future<ModelPick?> pickModel(
  BuildContext context,
  Desk desk, {
  required String? engine,
  required LaunchModel? model,
  bool existing = false,
  String? sessionId,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<ModelPick>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    useRootNavigator: true,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) => ModelsSheet(
      desk: desk,
      initial: engine,
      current: model,
      existing: existing,
      sessionId: sessionId,
    ),
  );
}

class ModelsSheet extends StatefulWidget {
  const ModelsSheet({
    super.key,
    required this.desk,
    this.initial,
    this.current,
    this.sessionId,
    this.existing = false,
  });
  final Desk desk;
  final String? initial, sessionId;
  final LaunchModel? current;
  final bool existing;
  @override
  State<ModelsSheet> createState() => _ModelsSheetState();
}

class _ModelsSheetState extends State<ModelsSheet> {
  Desk get desk => widget.desk;
  String? get activeEngine => desk.selected[widget.sessionId] ?? widget.initial;
  bool get inherits => !widget.existing && widget.initial == null;
  LaunchModel? get current {
    final id = widget.sessionId;
    if (id != null && desk.selected.containsKey(id)) {
      return desk.sessionModels[id];
    }
    if (inherits) return desk.computerModel;
    return widget.current;
  }

  late String? engine = desk.available(activeEngine)
      ? activeEngine ?? current?.engine ?? 'dsh'
      : 'dsh';
  final search = TextEditingController();
  final rail = ScrollController();
  final tabs = <String, GlobalKey>{};
  List<LaunchModel> rows = [];
  String? problem;
  bool loading = false, choosing = false;
  int generation = 0;
  List<Allowance> windows = const [];
  bool expanded = false;
  String? detail;
  final detailPanel = GlobalKey();
  final loaded = <String, List<LaunchModel>>{};
  final allowances = <String, List<Allowance>>{};

  @override
  void initState() {
    super.initState();
    load();
    reveal();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || engine == null) return;
      final target = tabs[engine]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0,
          duration: context.motion(160),
        );
      }
    });
  }

  @override
  void dispose() {
    rail.dispose();
    search.dispose();
    super.dispose();
  }

  void selectTab(String? next) {
    if (choosing || next == engine) return;
    engine = next;
    detail = null;
    rows = loaded[next] ?? const [];
    expanded = false;
    windows = allowances[next] ?? const [];
    search.clear();
    load();
    reveal();
  }

  Future<void> load({bool force = false}) async {
    final epoch = ++generation;
    final id = engine;
    setState(() {
      loading = force || (id != null && !loaded.containsKey(id));
      if (force) {
        detail = null;
        loaded.clear();
        allowances.clear();
        expanded = false;
        windows = const [];
      }
      problem = null;
    });
    try {
      if (force) await desk.discover();
      if (!mounted || epoch != generation || id == null) return;
      if (!desk.available(id)) {
        selectTab('dsh');
        return;
      }
      if (!force && loaded.containsKey(id)) {
        if (!allowances.containsKey(id) && id != 'dsh') {
          unawaited(readQuota(id, epoch));
        }
        return;
      }
      final result = await desk.models(id, force: force);
      if (!mounted || epoch != generation) return;
      setState(() => rows = loaded[id] = result);
      if (id != 'dsh') unawaited(readQuota(id, epoch));
    } catch (error) {
      if (mounted && epoch == generation) {
        setState(() {
          rows = [];
          problem = explain(error);
        });
      }
    } finally {
      if (mounted && epoch == generation) setState(() => loading = false);
    }
  }

  Future<void> readQuota(String id, int epoch) async {
    final value = await desk.allowance(id);
    if (!mounted || epoch != generation) return;
    setState(() => windows = allowances[id] = value);
  }

  void choose(String? target, LaunchModel? model) {
    if (!desk.available(target) ||
        choosing ||
        widget.existing && target == null) {
      return;
    }
    Navigator.pop<ModelPick>(context, (engine: target, model: model));
  }

  LaunchModel? preview(LaunchModel model) {
    if (model.same(current)) return current;
    if (model.engine == 'dsh' && inherits && model.same(desk.nativeDefault)) {
      return desk.nativeDefault;
    }
    return null;
  }

  // The level highlighted in the row must also be the one committed by
  // tapping the model name (including a favorite resolved against a live list).
  void chooseRow(LaunchModel model) {
    final selection = preview(model);
    final level = model.preferredEffort(selection);
    choose(
      model.engine,
      model.withEffort(level, reset: selection?.resetEffort == true),
    );
  }

  Future<void> favorite(LaunchModel model) async {
    setState(() {
      choosing = true;
      problem = null;
    });
    try {
      final live = await desk.resolveFavorite(model);
      if (!mounted) return;
      choosing = false;
      chooseRow(live);
    } catch (e) {
      if (mounted) {
        setState(() {
          choosing = false;
          problem = explain(e);
        });
      }
    }
  }

  Widget chip(BuildContext ctx, String? id) {
    final active = id == engine;
    final label = id == null ? '收藏' : agentName(id);
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: ChoiceChip(
        key: tabs.putIfAbsent(id ?? 'star', () => GlobalKey()),
        selected: active,
        showCheckmark: false,
        labelPadding: const EdgeInsets.symmetric(horizontal: 5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        avatarBoxConstraints: const BoxConstraints.tightFor(
          width: 20,
          height: 20,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        selectedColor: ctx.c.primaryContainer,
        backgroundColor: ctx.c.surfaceContainer,
        side: BorderSide(
          color: active
              ? ctx.c.primary.withValues(alpha: .5)
              : Colors.transparent,
        ),
        label: Text(
          label,
          style: ctx.t.labelMedium?.copyWith(
            fontSize: 13,
            color: active ? ctx.c.primary : ctx.c.onSurface,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        avatar: id == null
            ? Icon(
                active ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 20,
                color: ctx.c.primary,
              )
            : AgentMark(id, size: 18),
        onSelected: choosing
            ? null
            : (yes) {
                if (yes) selectTab(id);
              },
      ),
    );
  }

  void toggleEffort(LaunchModel model) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => detail = detail == model.key ? null : model.key);
    if (detail == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final panel = detailPanel.currentContext;
      if (!mounted || panel == null || detail != model.key) return;
      Scrollable.ensureVisible(
        panel,
        duration: context.motion(170),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Widget entry(BuildContext ctx, LaunchModel entry) {
    // Don't start every CLI just to display a list of favorites.
    final model = engine == null
        ? loaded[entry.engine]?.where(entry.same).firstOrNull ?? entry
        : entry;
    final active = !inherits && model.same(current);
    final selection = preview(model);
    final value = model.preferredEffort(selection);
    final opened = detail == model.key;
    final adjustable = model.efforts.length > 1;
    final group = [
      if (engine == null) agentName(model.engine),
      if (model.group != null) model.group!,
    ].join(' · ');
    final disabled = choosing || loading;
    final visibleLevel =
        value != null &&
            (selection?.effort != null || model.rememberedEffort != null) &&
            model.efforts.containsKey(value)
        ? model.labelFor(value)
        : null;
    final heading = visibleLevel != null ? '思考 · $visibleLevel' : '思考强度';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: ValueKey(('model', model.key)),
          contentPadding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
          leading: engine == null ? AgentMark(model.engine, size: 23) : null,
          title: Row(
            children: [
              Flexible(
                child: Text(
                  model.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ctx.t.titleMedium?.copyWith(
                    color: active ? ctx.c.primary : null,
                  ),
                ),
              ),
              if (active) ...[
                const SizedBox(width: 6),
                Icon(CupertinoIcons.check_mark, size: 16, color: ctx.c.primary),
              ],
            ],
          ),
          subtitle: group.isEmpty ? null : Text(group, style: ctx.t.bodySmall),
          selected: active,
          onTap: disabled
              ? null
              : () => engine == null ? favorite(entry) : chooseRow(model),
          trailing: adjustable
              ? Semantics(
                  expanded: opened,
                  button: true,
                  label: '${model.name} 的思考强度，${visibleLevel ?? "默认"}',
                  excludeSemantics: true,
                  onTap: disabled ? null : () => toggleEffort(model),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (MediaQuery.sizeOf(ctx).width * .42).clamp(
                        118.0,
                        152.0,
                      ),
                    ),
                    child: TextButton(
                      key: ValueKey(('effort', model.key)),
                      onPressed: disabled ? null : () => toggleEffort(model),
                      style: TextButton.styleFrom(
                        foregroundColor: opened || active
                            ? ctx.c.primary
                            : ctx.c.onSurfaceVariant,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(48, 48),
                        textStyle: ctx.t.labelMedium,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              heading,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            opened
                                ? CupertinoIcons.chevron_up
                                : CupertinoIcons.chevron_down,
                            size: 12,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : null,
        ),
        if (opened && adjustable)
          Padding(
            key: detailPanel,
            padding: const EdgeInsets.fromLTRB(18, 0, 14, 8),
            child: Wrap(
              spacing: 5,
              runSpacing: 0,
              children: [
                for (final level in <String?>[null, ...model.efforts.keys])
                  ChoiceChip(
                    key: ValueKey(('level', model.key, level)),
                    selected: value == level,
                    showCheckmark: false,
                    selectedColor: ctx.c.primary,
                    backgroundColor: ctx.c.surfaceContainer,
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 24),
                      child: Text(
                        level == null ? '默认' : model.labelFor(level),
                        textAlign: TextAlign.center,
                        style: ctx.t.labelMedium?.copyWith(
                          color: value == level
                              ? ctx.c.onPrimary
                              : ctx.c.onSurface,
                          fontWeight: value == level
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    tooltip: level == null
                        ? model.efforts.containsKey(model.defaultEffort)
                              ? '模型默认 · ${model.labelFor(model.defaultEffort!)}'
                              : '使用模型默认强度'
                        : '思考强度 · ${model.labelFor(level)}',
                    onSelected: disabled
                        ? null
                        : (_) => choose(
                            model.engine,
                            model.withEffort(level, reset: level == null),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (ctx, _) {
      final q = search.text.trim().toLowerCase();
      final agent = engine;
      final allowed = desk.availableAgents;
      final invalid = agent != null && !allowed.contains(agent);
      final data = agent == null
          ? desk.favorites
          : invalid
          ? const <LaunchModel>[]
          : rows;
      final filtered = q.isEmpty
          ? data
          : data
                .where(
                  (m) =>
                      '${m.id} ${m.name} ${m.group ?? ''} ${agentName(m.engine)}'
                          .toLowerCase()
                          .contains(q),
                )
                .toList();
      final height =
          MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom;
      final tight = height < 420;
      final useDefault =
          widget.existing && !loading && problem == null && agent == 'dsh'
          ? desk.nativeDefault
          : null;
      final canDefault =
          agent != null &&
          !invalid &&
          (agent != 'dsh' ||
              !widget.existing ||
              useDefault != null ||
              activeEngine != 'dsh');
      final inherit = !widget.existing && widget.initial == null;
      // Reserve the same header and list viewport across tabs and requests.
      final useSearch = height >= 310 || search.text.isNotEmpty;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: (height * (tight ? .94 : .68)).clamp(0.0, 560.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!tight)
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 9),
                    child: Section(
                      '选择 Agent 和模型',
                      end: loading || choosing
                          ? const SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(child: TideActivity()),
                            )
                          : IconButton(
                              onPressed: loading || choosing
                                  ? null
                                  : () => load(force: true),
                              tooltip: '刷新模型列表',
                              icon: const Icon(
                                CupertinoIcons.refresh,
                                size: 20,
                              ),
                            ),
                    ),
                  ),
                if (height >= 225 || !useSearch)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Row(
                      children: [
                        chip(ctx, null),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: rail,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.only(right: 10),
                            child: Row(
                              children: [
                                for (final id in allowed) chip(ctx, id),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (useSearch)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 5, 16, 6),
                    child: TextField(
                      controller: search,
                      decoration: const InputDecoration(
                        hintText: '搜索模型',
                        isDense: true,
                        prefixIcon: Icon(CupertinoIcons.search, size: 17),
                      ),
                      onChanged: (_) => setState(() => detail = null),
                    ),
                  ),
                if (tight && (loading || choosing))
                  const Center(child: TideActivity()),
                if (problem != null || invalid)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: tight ? 60 : 92),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Hint(
                        invalid ? '这台电脑上已找不到这个 Agent。' : problem!,
                        error: true,
                        action: '刷新',
                        onTap: () => load(force: true),
                      ),
                    ),
                  ),
                if (choosing)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Text('正在确认模型…', style: ctx.t.bodySmall),
                  ),
                Expanded(
                  child: ListView.builder(
                    key: ValueKey((agent, q)),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: filtered.length + 2,
                    itemBuilder: (ctx, i) {
                      if (i == 0) {
                        return Column(
                          children: [
                            if (q.isEmpty && !widget.existing)
                              ListTile(
                                leading: const Icon(
                                  CupertinoIcons.desktopcomputer,
                                  size: 17,
                                ),
                                title: const Text('沿用电脑'),
                                selected: inherit,
                                trailing: inherit
                                    ? Icon(
                                        CupertinoIcons.check_mark,
                                        color: ctx.c.primary,
                                        size: 18,
                                      )
                                    : null,
                                onTap: choosing
                                    ? null
                                    : () => choose(null, null),
                              ),
                            if (q.isEmpty && canDefault)
                              ListTile(
                                key: ValueKey('default-$agent'),
                                leading: AgentMark(agent, size: 21),
                                title: Row(
                                  children: [
                                    const SizedBox(height: 44),
                                    const Flexible(
                                      child: Text(
                                        '默认模型',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (windows.isNotEmpty) ...[
                                      const SizedBox(width: 5),
                                      AllowanceButton(
                                        windows: windows,
                                        expanded: expanded,
                                        toggle: () => setState(
                                          () => expanded = !expanded,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                selected:
                                    activeEngine == agent && current == null,
                                trailing:
                                    activeEngine == agent && current == null
                                    ? Icon(
                                        CupertinoIcons.check_mark,
                                        color: ctx.c.primary,
                                        size: 18,
                                      )
                                    : null,
                                enabled: !loading && !choosing,
                                onTap: loading || choosing
                                    ? null
                                    : () => choose(agent, useDefault),
                              ),
                            if (q.isEmpty && canDefault && windows.isNotEmpty)
                              motionSize(
                                ctx,
                                alignment: Alignment.topCenter,
                                milliseconds: 165,
                                child: expanded
                                    ? AllowanceDetails(windows)
                                    : const SizedBox(width: double.infinity),
                              ),
                            if (q.isEmpty && (canDefault || !widget.existing))
                              const Divider(indent: 18, endIndent: 18),
                          ],
                        );
                      }
                      if (i <= filtered.length) {
                        return entry(ctx, filtered[i - 1]);
                      }
                      if (choosing ||
                          loading ||
                          filtered.isNotEmpty ||
                          problem != null ||
                          invalid) {
                        return const SizedBox.shrink();
                      }
                      final info = q.isNotEmpty
                          ? '没有匹配的模型。'
                          : agent == null
                          ? '暂无收藏'
                          : '暂无可选模型';
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Hint(info),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
