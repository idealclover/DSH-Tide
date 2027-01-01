import 'dart:math' as math;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'style.dart';
import 'desk.dart';
import 'pick_files.dart';

typedef ComposerAction = ({IconData icon, String title, VoidCallback? tap});

/// Measured outside Scaffold: its body already has the keyboard inset removed.
class ComposerSpace {
  ComposerSpace(BuildContext ctx)
    : height =
          MediaQuery.sizeOf(ctx).height -
          MediaQuery.viewInsetsOf(ctx).bottom -
          MediaQuery.paddingOf(ctx).vertical,
      keyboard = MediaQuery.viewInsetsOf(ctx).bottom > 0,
      bar = MediaQuery.textScalerOf(ctx).scale(31).clamp(56.0, 90.0);
  final double height, bar;
  final bool keyboard;
  bool get hideBar => height < bar + 102;
  bool compact({int rows = 0, bool hasBar = true}) {
    final available = height - (hasBar && !hideBar ? bar : 0);
    return available < 155 + rows * 68 || keyboard && available < 235;
  }
}

/// Keep transient messages above the live composer, including draft attachments
/// and multiline text. Let Scaffold handle safe areas and the keyboard itself.
class ComposerScaffold extends StatefulWidget {
  const ComposerScaffold({super.key, this.appBar, required this.body});
  final PreferredSizeWidget? appBar;
  final Widget body;

  @override
  State<ComposerScaffold> createState() => _ComposerScaffoldState();
}

class _ComposerScaffoldState extends State<ComposerScaffold> {
  final _anchor = GlobalKey();
  double _height = 0;
  bool _scheduled = false;

  void _measure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final height = _anchor.currentContext?.size?.height ?? 0;
      if (_height != height) setState(() => _height = height);
    });
  }

  Widget _track(Widget child) {
    if (_anchor.currentContext == null) _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: SizeChangedLayoutNotifier(key: _anchor, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = ComposerSpace(context).height;
    // Keep a one-line hint reachable even with a tall landscape keyboard.
    final reserve = MediaQuery.textScalerOf(context).scale(24) + 42;
    final bottom = math.max(8.0, math.min(_height + 4, room - reserve));
    final side = math.max(12.0, (MediaQuery.sizeOf(context).width - 656) / 2);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: EdgeInsets.fromLTRB(side, 0, side, bottom),
        ),
      ),
      child: Scaffold(appBar: widget.appBar, body: widget.body),
    );
  }
}

class Composer extends StatelessWidget {
  const Composer({
    super.key,
    required this.desk,
    this.sessionId = '',
    required this.controller,
    required this.send,
    required this.agent,
    this.pickModel,
    this.focus,
    this.model,
    this.effort,
    this.project,
    this.pickSpace,
    this.pending = false,
    this.enabled = true,
    this.running = false,
    this.stop,
    this.steer,
    this.create = false,
    this.inline = false,
    this.extraActions = const [],
    this.hiddenCount = 0,
  });
  final Desk desk;
  final String sessionId;
  final TextEditingController controller;
  final FocusNode? focus;
  final VoidCallback send;
  final VoidCallback? pickSpace, pickModel, stop, steer;
  final String? agent, project, model, effort;
  final bool pending, enabled, running, create, inline;
  final List<ComposerAction> extraActions;
  final int hiddenCount;

  Future<void> _more(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final action = await sheet<VoidCallback>(
      context,
      ListenableBuilder(
        listenable: desk,
        builder: (ctx, _) {
          final files = desk.filesFor(sessionId);
          final actions = <ComposerAction>[
            ...extraActions,
            if (steer != null &&
                (controller.text.trim().isNotEmpty || files.isNotEmpty))
              (
                icon: CupertinoIcons.arrow_up_to_line,
                title: '插队',
                tap: enabled && !pending ? steer : null,
              ),
            if (stop != null)
              (
                icon: CupertinoIcons.stop_circle,
                title: '停止本轮',
                tap: enabled && !pending ? stop : null,
              ),
            if (pickModel != null)
              (
                icon: CupertinoIcons.slider_horizontal_3,
                title: model ?? agentName(agent),
                tap: pending ? null : pickModel,
              ),
            if (pickSpace != null)
              (
                icon: CupertinoIcons.folder,
                title: project ?? '选择工作区',
                tap: pending ? null : pickSpace,
              ),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (files.isNotEmpty)
                DraftFiles(
                  files: files,
                  enabled: !pending || desk.sending(sessionId),
                  remove: (file) => desk.unattach(sessionId, file),
                ),
              if (desk.uploads[sessionId] case final label?)
                Text(label, style: ctx.t.bodySmall),
              for (final a in actions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: a.tap != null,
                  title: Text(a.title),
                  leading: Icon(a.icon, size: 21, color: ctx.c.primary),
                  onTap: a.tap == null ? null : () => Navigator.pop(ctx, a.tap),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  CupertinoIcons.paperclip,
                  size: 21,
                  color: ctx.c.primary,
                ),
                title: const Text('添加附件'),
                onTap: pending && !desk.sending(sessionId)
                    ? null
                    : () => Navigator.pop<VoidCallback>(
                        ctx,
                        () => _attach(context),
                      ),
              ),
            ],
          );
        },
      ),
    );
    if (context.mounted) action?.call();
  }

  Future<void> _attach(BuildContext context) async {
    final picked = await pickFiles(context);
    desk.attach(sessionId, picked);
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final files = desk.filesFor(sessionId);
    final writingNext = !create && desk.sending(sessionId);
    final short =
        inline ||
        MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom <
            415;
    Widget picker(
      Widget mark,
      String text,
      String hint,
      VoidCallback? tap, {
      bool compact = false,
      String? spoken,
      String? shortLabel,
      String? suffix,
      int flex = 2,
    }) => Flexible(
      flex: flex,
      child: Semantics(
        button: tap != null,
        label: spoken ?? '$hint，$text',
        excludeSemantics: true,
        enabled: !pending && tap != null,
        onTap: pending ? null : tap,
        child: InkWell(
          key: ValueKey(hint),
          borderRadius: BorderRadius.circular(10),
          onTap: pending ? null : tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 1 : 5),
              child: LayoutBuilder(
                builder: (ctx, bounds) {
                  final nameStyle = ctx.t.labelMedium!.copyWith(
                    fontSize: compact ? 12.5 : 13,
                    color: ctx.c.onSurface,
                    letterSpacing: 0,
                  );
                  final levelStyle = ctx.t.labelMedium?.copyWith(
                    color: ctx.c.primary,
                    fontWeight: FontWeight.w700,
                  );
                  // Never truncate the model to make room for the optional level.
                  double measure(String value, TextStyle? style) {
                    final painter = TextPainter(
                      text: TextSpan(text: value, style: style),
                      textDirection: Directionality.of(ctx),
                      textScaler: MediaQuery.textScalerOf(ctx),
                      maxLines: 1,
                    )..layout();
                    final width = painter.width;
                    painter.dispose();
                    return width;
                  }

                  final label =
                      shortLabel != null &&
                          measure(text, nameStyle) + (compact ? 19 : 35) >
                              bounds.maxWidth
                      ? shortLabel
                      : text;
                  final showLevel =
                      suffix != null &&
                      !create &&
                      measure(text, nameStyle) +
                              measure(' · $suffix', levelStyle) +
                              (compact ? 24 : 42) <=
                          bounds.maxWidth;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      mark,
                      SizedBox(width: compact ? 3 : 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: nameStyle,
                        ),
                      ),
                      if (showLevel)
                        Text(' · $suffix', maxLines: 1, style: levelStyle),
                      if (tap != null && !compact) ...[
                        const SizedBox(width: 3),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 11,
                          color: ctx.c.onSurfaceVariant,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final attachment = IconButton(
      tooltip: '添加附件',
      icon: const Icon(CupertinoIcons.paperclip, size: 18),
      color: ctx.c.onSurfaceVariant,
      padding: EdgeInsets.zero,
      onPressed: pending && !writingNext ? null : () => _attach(context),
    );
    final sendButton = ValueListenableBuilder(
      valueListenable: controller,
      builder: (ctx, v, _) {
        final ok =
            enabled &&
            !pending &&
            (v.text.trim().isNotEmpty || files.isNotEmpty);
        if (running && !pending) {
          return Tooltip(
            message: '加入队列',
            child: FilledButton(
              onPressed: ok ? send : null,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.symmetric(horizontal: inline ? 8 : 14),
                minimumSize: const Size(56, 36),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: const Text('排队'),
            ),
          );
        }
        return IconButton(
          tooltip: '发送',
          onPressed: ok ? send : null,
          padding: EdgeInsets.zero,
          icon: AnimatedContainer(
            duration: ctx.motion(160),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ok
                  ? ctx.c.primary
                  : ctx.c.onSurface.withValues(alpha: .105),
            ),
            child: pending
                ? const Center(
                    child: SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Icon(
                    CupertinoIcons.arrow_up,
                    size: 20,
                    color: ok ? ctx.c.onPrimary : ctx.c.onSurfaceVariant,
                  ),
          ),
        );
      },
    );
    final count = hiddenCount + files.length;
    final panel = Padding(
      padding: EdgeInsets.fromLTRB(12, 5, 12, short ? 4 : 8),
      child: Material(
        color: ctx.c.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 5, 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!inline && files.isNotEmpty)
                DraftFiles(
                  files: files,
                  enabled: !pending || writingNext,
                  remove: (file) => desk.unattach(sessionId, file),
                ),
              if (!inline && desk.uploads[sessionId] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    desk.uploads[sessionId]!,
                    style: ctx.t.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              Row(
                key: const ValueKey('compose-line'),
                children: [
                  if (inline)
                    IconButton(
                      tooltip: count > 0 ? '更多操作，$count 项' : '更多操作',
                      key: const ValueKey('composer-more'),
                      icon: Badge.count(
                        count: count,
                        offset: const Offset(9, -7),
                        isLabelVisible: count > 0,
                        backgroundColor: ctx.c.primary,
                        textColor: ctx.c.onPrimary,
                        child: Icon(
                          CupertinoIcons.ellipsis_circle,
                          size: 22,
                          color: ctx.c.primary,
                        ),
                      ),
                      onPressed: () => _more(context),
                    ),
                  Expanded(
                    key: const ValueKey('draft-editor'),
                    child: TextField(
                      controller: controller,
                      focusNode: focus,
                      readOnly: pending && !writingNext,
                      minLines: 1,
                      maxLines: short ? 1 : 4,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      style: ctx.t.bodyLarge,
                      decoration: InputDecoration(
                        constraints: const BoxConstraints(
                          minHeight: kMinInteractiveDimension,
                        ),
                        hintText: writingNext
                            ? '上一条发送中，可以继续写…'
                            : create
                            ? '输入消息，开启新会话…'
                            : running
                            ? '追加到下一轮…'
                            : '继续对话…',
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(6, 12, 10, 6),
                        fillColor: Colors.transparent,
                      ),
                    ),
                  ),
                  if (inline && MediaQuery.sizeOf(ctx).width >= 300) attachment,
                  if (inline) sendButton,
                ],
              ),
              if (!inline)
                LayoutBuilder(
                  builder: (ctx, box) {
                    final narrow =
                        box.maxWidth < 328 ||
                        MediaQuery.textScalerOf(ctx).scale(13) > 15;
                    final name = agentName(agent);
                    final label = model == null
                        ? name
                        : (narrow ||
                              create ||
                              name.length > 10 ||
                              effort != null)
                        ? model!
                        : '$name · $model';
                    // Both controls retain a readable label, even with a long
                    // model name, large text or a foldable in split view.
                    final tight =
                        (pickSpace != null || steer != null) && narrow;
                    return Row(
                      children: [
                        Expanded(
                          child: Row(
                            key: const ValueKey('composer-selectors'),
                            children: [
                              picker(
                                AgentMark(
                                  agent,
                                  size: agent == null || tight ? 16 : 20,
                                ),
                                label,
                                '选择模型',
                                pickModel,
                                spoken: pickModel == null
                                    ? name
                                    : '选择 Agent 和模型，$name${model == null ? '' : '，$model'}${effort == null ? '' : '，思考强度 $effort'}',
                                suffix: effort,
                                compact: tight,
                                flex: tight ? 10 : 11,
                              ),
                              if (pickSpace != null) ...[
                                Container(
                                  margin: EdgeInsets.symmetric(
                                    horizontal: tight ? 4 : 6,
                                  ),
                                  width: 1,
                                  height: 14,
                                  color: ctx.c.onSurfaceVariant.withValues(
                                    alpha: .24,
                                  ),
                                ),
                                picker(
                                  Icon(
                                    CupertinoIcons.folder,
                                    size: 16,
                                    color: ctx.c.onSurfaceVariant,
                                  ),
                                  project ?? '选择工作区',
                                  '选择新会话工作区',
                                  pickSpace,
                                  spoken: project == null ? '选择新会话工作区' : null,
                                  shortLabel: project == null ? '工作区' : null,
                                  compact: tight,
                                  flex: 10,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (stop != null)
                          IconButton(
                            icon: const Icon(CupertinoIcons.stop_circle),
                            tooltip: '停止本轮',
                            onPressed: enabled && !pending ? stop : null,
                          ),
                        if (steer != null)
                          ValueListenableBuilder(
                            valueListenable: controller,
                            builder: (ctx, v, _) {
                              final writing =
                                  v.text.trim().isNotEmpty || files.isNotEmpty;
                              if (writing) {
                                return TextButton(
                                  key: const ValueKey('steer-now'),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    minimumSize: const Size(48, 48),
                                  ),
                                  onPressed: enabled && !pending ? steer : null,
                                  child: const Text('插队'),
                                );
                              }
                              return const SizedBox.shrink();
                            },
                          ),
                        attachment,
                        sendButton,
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
    return ctx.findAncestorStateOfType<_ComposerScaffoldState>()?._track(
          panel,
        ) ??
        panel;
  }
}
