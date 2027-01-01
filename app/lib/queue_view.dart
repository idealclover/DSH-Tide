import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'desk.dart';
import 'files.dart';
import 'session_flow.dart';
import 'style.dart';

class AgentTransition extends StatelessWidget {
  const AgentTransition(this.change, {super.key});
  final AgentChange change;

  @override
  Widget build(BuildContext context) {
    final from = change.from;
    Widget name(String id) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AgentMark(id, size: 17),
        const SizedBox(width: 5),
        Flexible(child: Text(agentName(id))),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: DefaultTextStyle(
        style: context.t.bodySmall!.copyWith(color: context.c.onSurfaceVariant),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (from != null) name(from),
            if (change.pending)
              const Text('正在切换至')
            else if (from == null)
              const Text('已切换至')
            else
              Icon(
                CupertinoIcons.arrow_right,
                size: 14,
                color: context.c.primary,
                semanticLabel: '已切换至',
              ),
            name(change.to),
          ],
        ),
      ),
    );
  }
}

class AcceptedPrompt extends StatelessWidget {
  const AcceptedPrompt(
    this.echo, {
    required this.compacting,
    this.manage,
    super.key,
  });
  final VoidCallback? manage;
  final PromptEcho echo;
  final bool compacting;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 34, top: 12, bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: context.c.primaryContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(19),
        ).copyWith(bottomRight: const Radius.circular(6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (echo.text.isNotEmpty)
            SelectableText(
              echo.text,
              style: context.t.bodyLarge!.copyWith(
                color: context.c.onPrimaryContainer,
                height: 1.5,
              ),
            ),
          for (final file in echo.files)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.paperclip,
                  size: 15,
                  color: context.c.onPrimaryContainer,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    file,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          if (manage != null)
            TextButton.icon(
              key: ValueKey('manage-steer-${echo.key}'),
              onPressed: manage,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 44),
              ),
              icon: const Icon(CupertinoIcons.arrow_turn_up_right, size: 15),
              label: Text(
                '本轮插队 · 等待下一步',
                style: context.t.bodySmall?.copyWith(color: context.c.primary),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              child: Text(
                compacting ? '正在整理上下文…' : '电脑已接收',
                style: context.t.bodySmall!.copyWith(
                  color: context.c.onPrimaryContainer.withValues(alpha: .8),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

typedef QueueState = ({List<r.QueuedPrompt> items, bool enabled, bool running});
typedef ChangePrompt =
    Future<void> Function(
      r.QueuedPrompt item,
      QueueAction action, {
      String? text,
    });

void showQueue(
  BuildContext ctx,
  ValueNotifier<QueueState> feed,
  ChangePrompt change,
) {
  FocusManager.instance.primaryFocus?.unfocus();
  sheet<void>(ctx, _QueueSheet(feed, change));
}

class QueueStrip extends StatelessWidget {
  const QueueStrip(this.feed, this.change, {super.key});
  final ValueNotifier<QueueState> feed;
  final ChangePrompt change;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: feed,
    builder: (ctx, queue, _) {
      final waiting = queue.items.where((item) => !item.steering).toList();
      if (waiting.isEmpty) return const SizedBox.shrink();
      final first = waiting.first;
      return Padding(
        padding: const EdgeInsets.fromLTRB(13, 1, 13, 0),
        child: Material(
          color: ctx.c.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('show-queue'),
            onTap: () => showQueue(ctx, feed, change),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.format_list_bulleted_rounded,
                      color: ctx.c.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '排队 · ${waiting.length}',
                      style: ctx.t.labelMedium!.copyWith(color: ctx.c.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        queuePreview(first),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ctx.t.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      CupertinoIcons.chevron_up,
                      size: 14,
                      color: ctx.c.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> manageSteered(
  BuildContext context,
  ValueNotifier<QueueState> feed,
  ChangePrompt change,
  String itemId,
) {
  FocusManager.instance.primaryFocus?.unfocus();
  return sheet<void>(context, _QueueSheet(feed, change, steered: itemId));
}

class _QueueSheet extends StatefulWidget {
  const _QueueSheet(this.feed, this.change, {this.steered});
  final String? steered;
  final ValueNotifier<QueueState> feed;
  final ChangePrompt change;
  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> {
  r.QueuedPrompt? editing;
  final editor = TextEditingController();
  String? error;
  bool sending = false;
  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  Future<void> act(r.QueuedPrompt item, QueueAction action) async {
    if (sending) return;
    if (action == QueueAction.remove &&
        !await ask(
          context,
          item.steering ? '撤回插队消息？' : '取消排队？',
          '只移除这条消息，当前任务会继续。',
          item.steering ? '撤回' : '取消排队',
          danger: true,
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.change(
        item,
        action,
        text: action == QueueAction.edit ? editor.text : null,
      );
      if (!mounted) return;
      if (action == QueueAction.steer || widget.steered != null) {
        Navigator.pop(context);
      } else {
        setState(() => editing = null);
      }
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.feed,
    builder: (ctx, state, _) {
      final edit = editing;
      final steering = widget.steered != null;
      final items = state.items
          .where(
            (q) =>
                steering ? q.steering && q.id == widget.steered : !q.steering,
          )
          .toList();
      final enabled = !sending && state.enabled;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  edit != null
                      ? '编辑消息'
                      : steering
                      ? '本轮插队'
                      : '发送队列',
                  style: ctx.t.titleLarge,
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(CupertinoIcons.xmark, size: 18),
              ),
            ],
          ),
          if (error != null || !state.enabled)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                error ?? '正在同步队列…',
                style: ctx.t.bodyMedium!.copyWith(
                  color: error == null ? ctx.c.onSurfaceVariant : ctx.c.error,
                ),
              ),
            ),
          if (edit != null) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('edit-queued'),
              autofocus: true,
              controller: editor,
              minLines: 2,
              maxLines: 6,
              readOnly: sending,
            ),
            if (splitUploads(edit.text).files.isNotEmpty) const Text('原附件将保留'),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: sending
                      ? null
                      : () => setState(() {
                          editing = null;
                          error = null;
                        }),
                  child: const Text('返回'),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder(
                  valueListenable: editor,
                  builder: (ctx, v, _) => FilledButton(
                    onPressed: enabled && v.text.trim().isNotEmpty
                        ? () => act(edit, QueueAction.edit)
                        : null,
                    child: const Text('保存修改'),
                  ),
                ),
              ],
            ),
          ] else ...[
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(steering ? '电脑已取走或移除这条消息。' : '没有排队中的消息'),
              )
            else if (state.running && !steering)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '插队后，助手会在本轮下一步处理。',
                  style: ctx.t.bodySmall!.copyWith(
                    color: ctx.c.onSurfaceVariant,
                  ),
                ),
              ),
            for (final (index, item) in items.indexed) ...[
              if (index != 0) const Divider(),
              const SizedBox(height: 8),
              Text(
                item.steering ? '等待下一步' : '${index + 1}   下一轮',
                style: ctx.t.labelMedium!.copyWith(color: ctx.c.primary),
              ),
              const SizedBox(height: 6),
              SelectableText(queuePreview(item), style: ctx.t.bodyLarge),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (editablePrompt(item))
                    TextButton(
                      onPressed: !enabled
                          ? null
                          : () => setState(() {
                              editor.text = splitUploads(item.text).text;
                              editing = item;
                              error = null;
                            }),
                      child: const Text('编辑'),
                    ),
                  if (!item.steering && state.running)
                    TextButton(
                      onPressed: !enabled
                          ? null
                          : () => act(item, QueueAction.steer),
                      child: const Text('插队'),
                    ),
                  TextButton(
                    onPressed: !enabled
                        ? null
                        : () => act(item, QueueAction.remove),
                    style: TextButton.styleFrom(foregroundColor: ctx.c.error),
                    child: Text(item.steering ? '撤回' : '取消排队'),
                  ),
                ],
              ),
            ],
          ],
        ],
      );
    },
  );
}
