import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'desk.dart';
import 'style.dart';

typedef ModelPick = ({String? engine, LaunchModel? model});

Future<ModelPick?> pickModel(
  BuildContext context,
  Desk desk, {
  required String? engine,
  required LaunchModel? model,
  bool existing = false,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<ModelPick>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (_) => ModelsSheet(
      desk: desk,
      initial: engine,
      current: model,
      existing: existing,
    ),
  );
}

class ModelsSheet extends StatefulWidget {
  const ModelsSheet({
    super.key,
    required this.desk,
    this.initial,
    this.current,
    this.existing = false,
  });
  final Desk desk;
  final String? initial;
  final LaunchModel? current;
  final bool existing;
  @override
  State<ModelsSheet> createState() => _ModelsSheetState();
}

class _ModelsSheetState extends State<ModelsSheet> {
  Desk get desk => widget.desk;
  late String? engine = desk.available(widget.initial)
      ? widget.initial ?? 'dsh'
      : 'dsh';
  final search = TextEditingController();
  final rail = ScrollController();
  final tabs = <String, GlobalKey>{};
  List<LaunchModel> rows = [];
  String? problem;
  bool loading = false, choosing = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
    reveal();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (engine == null) return;
      final target = tabs[engine]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .4,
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
    rows = [];
    search.clear();
    load();
    reveal();
  }

  Future<void> load({bool force = false}) async {
    final epoch = ++generation;
    final id = engine;
    setState(() {
      loading = id != null || force;
      problem = null;
    });
    try {
      if (force) await desk.discover();
      if (!mounted || epoch != generation || id == null) return;
      if (!desk.available(id)) {
        selectTab('dsh');
        return;
      }
      final result = await desk.models(id, force: force);
      if (mounted && epoch == generation) setState(() => rows = result);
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

  void choose(String? target, LaunchModel? model) {
    if (!desk.available(target) ||
        choosing ||
        widget.existing && target == null) {
      return;
    }
    Navigator.pop<ModelPick>(context, (engine: target, model: model));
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
      choose(live.engine, live);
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

  Widget entry(BuildContext ctx, LaunchModel model) {
    final active = model.same(widget.current);
    final group = [
      if (engine == null) agentName(model.engine),
      if (model.group != null) model.group!,
    ].join(' · ');
    return ListTile(
      key: ValueKey(('model', model.key)),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
      leading: engine == null ? AgentMark(model.engine, size: 23) : null,
      title: Row(
        children: [
          Flexible(
            child: Text(
              model.name,
              style: ctx.t.titleMedium?.copyWith(
                color: active ? ctx.c.primary : null,
              ),
            ),
          ),
          if (active) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.check_mark, size: 16, color: ctx.c.primary),
          ],
        ],
      ),
      subtitle: group.isEmpty ? null : Text(group, style: ctx.t.bodySmall),
      selected: active,
      onTap: choosing || loading
          ? null
          : () =>
                engine == null ? favorite(model) : choose(model.engine, model),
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
              widget.initial != 'dsh');
      final inherit = !widget.existing && widget.initial == null;
      final useSearch = data.length > 7 || search.text.isNotEmpty;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: height * (tight ? .90 : .78),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!tight)
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 9),
                    child: Section(
                      '选择 Agent 和模型',
                      end: IconButton(
                        onPressed: loading || choosing
                            ? null
                            : () => load(force: true),
                        tooltip: '刷新模型列表',
                        icon: const Icon(CupertinoIcons.refresh, size: 20),
                      ),
                    ),
                  ),
                if (!tight || !useSearch)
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
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                if (loading || choosing) const Center(child: TideActivity()),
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
                Flexible(
                  child: ListView.builder(
                    key: ValueKey((agent, q)),
                    shrinkWrap: true,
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
                                title: const Text(
                                  '默认模型',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                selected:
                                    widget.initial == agent &&
                                    widget.current == null,
                                trailing:
                                    widget.initial == agent &&
                                        widget.current == null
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
