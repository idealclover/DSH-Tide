import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'style.dart';
import 'desk.dart';
import 'pick_files.dart';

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
    this.project,
    this.pickSpace,
    this.pending = false,
    this.enabled = true,
    this.running = false,
    this.stop,
    this.create = false,
  });
  final Desk desk;
  final String sessionId;
  final TextEditingController controller;
  final FocusNode? focus;
  final VoidCallback send;
  final VoidCallback? pickSpace, pickModel, stop;
  final String? agent, project, model;
  final bool pending, enabled, running, create;
  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final files = desk.filesFor(sessionId);
    final short =
        MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom <
        415;
    Widget picker(
      Widget mark,
      String text,
      String hint,
      VoidCallback? tap, {
      bool compact = false,
      String? spoken,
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  mark,
                  SizedBox(width: compact ? 3 : 5),
                  Flexible(
                    child: Text(
                      text,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: ctx.t.labelMedium!.copyWith(
                        fontSize: compact ? 12.5 : 13,
                        color: ctx.c.onSurface,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                  if (tap != null && !compact) ...[
                    const SizedBox(width: 3),
                    Icon(
                      CupertinoIcons.chevron_down,
                      size: 11,
                      color: ctx.c.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 5, 12, short ? 4 : 8),
      child: Material(
        color: ctx.c.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 5, 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (files.isNotEmpty)
                DraftFiles(
                  files: files,
                  enabled: !pending,
                  remove: (file) => desk.unattach(sessionId, file),
                ),
              if (desk.uploads[sessionId] case final label?)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    label,
                    style: ctx.t.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              TextField(
                controller: controller,
                focusNode: focus,
                readOnly: pending,
                minLines: 1,
                maxLines: short ? 1 : 4,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: ctx.t.bodyLarge,
                decoration: InputDecoration(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  hintText: create
                      ? '输入消息，开启新会话…'
                      : running
                      ? '追加到下一轮…'
                      : '继续对话…',
                  isDense: true,
                  contentPadding: const EdgeInsets.fromLTRB(6, 12, 10, 6),
                  fillColor: Colors.transparent,
                ),
              ),
              LayoutBuilder(
                builder: (ctx, box) {
                  final narrow =
                      box.maxWidth < 328 ||
                      MediaQuery.textScalerOf(ctx).scale(13) > 15;
                  final name = agentName(agent);
                  final label = model == null
                      ? name
                      : (narrow || create || name.length > 10)
                      ? model!
                      : '$name · $model';
                  // Both controls retain a readable label, even with a long
                  // model name, large text or a foldable in split view.
                  final tight = pickSpace != null && narrow;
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
                                  : '选择 Agent 和模型，$name${model == null ? '' : '，$model'}',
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
                                project ?? '默认目录',
                                '选择新会话工作区',
                                pickSpace,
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
                          onPressed: enabled ? stop : null,
                        ),
                      IconButton(
                        tooltip: '添加附件',
                        icon: const Icon(CupertinoIcons.paperclip, size: 18),
                        color: ctx.c.onSurfaceVariant,
                        padding: EdgeInsets.zero,
                        onPressed: pending
                            ? null
                            : () async {
                                final picked = await pickFiles(ctx);
                                desk.attach(sessionId, picked);
                              },
                      ),
                      ValueListenableBuilder(
                        valueListenable: controller,
                        builder: (ctx, v, _) {
                          final ok =
                              enabled &&
                              !pending &&
                              (v.text.trim().isNotEmpty || files.isNotEmpty);
                          return IconButton(
                            tooltip: running ? '加入队列' : '发送',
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
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      CupertinoIcons.arrow_up,
                                      size: 20,
                                      color: ok
                                          ? ctx.c.onPrimary
                                          : ctx.c.onSurfaceVariant,
                                    ),
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
