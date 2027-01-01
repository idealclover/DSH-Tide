import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'desk.dart';
import 'style.dart';

/// Suggestions are computed on-device from summaries already visible to the
/// owner. Visiting a conversation never sends text or causes a model call.
class NextStep {
  const NextStep(
    this.topic,
    this.reason,
    this.label,
    this.score, {
    this.workspace,
  });
  final String? workspace;
  String get key => workspace == null
      ? 'chat/${topic.id}'
      : 'start/$workspace/${topic.engine}';
  final Topic topic;
  final String reason, label;
  final int score;
}

List<NextStep> nextSteps(
  Desk desk,
  Iterable<Topic> topics, {
  String? current,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final excluded = <String>{
    ?current,
    for (final task in desk.requests) task.id,
  };
  final seen = {...excluded};
  final results = <NextStep>[];
  final habits = <({String space, String engine}), List<Topic>>{};
  for (final t in topics) {
    // Derive repeated combinations only from recent visible sessions.
    // Pending conversations may count toward a habit, but aren't resurfaced.
    if (!desk.hasDraft('') &&
        t.native == null &&
        desk.available(t.engine) &&
        (desk.newAgent == null || desk.newAgent == t.engine) &&
        clock.difference(t.time).inDays < 7) {
      final workspace = desk.workspaceOf(t.id);
      if (workspace != null &&
          (desk.newProject == null || desk.newProject == workspace)) {
        final group = habits.putIfAbsent((
          space: workspace,
          engine: t.engine,
        ), () => []);
        if (!group.any((row) => row.id == t.id)) group.add(t);
      }
    }
    if (!seen.add(t.id) || t.engine == unresolved) continue;
    final age = clock.difference(t.time).inHours.clamp(0, 10000);
    final visit = desk.recentVisits.indexOf(t.id);
    final draft = desk.hasDraft(t.id);
    final pin = desk.pinned.contains(t.id);
    final unread = desk.feed.ready && desk.state(t.id).unread;
    if (!pin && !draft && visit < 0 && age > 168 && !t.busy && !unread) {
      continue;
    }
    final reason = draft
        ? '有草稿'
        : pin
        ? '已置顶'
        : visit >= 0
        ? '最近打开'
        : unread
        ? '有新回复'
        : t.busy
        ? '进行中'
        : '最近活跃';
    final score =
        (draft ? 600 : 0) +
        (pin ? (age < 48 ? 170 : 95) : 0) +
        (unread ? (pin ? 26 : 155) : 0) +
        (visit < 0 ? 0 : 220 - visit * 7) +
        (t.busy ? 30 : 0) +
        (84 - age ~/ 2).clamp(0, 84);
    results.add(NextStep(t, reason, t.title, score));
  }
  for (final pair in habits.entries) {
    if (pair.value.length < 2) continue;
    final first = pair.value.where((t) => !excluded.contains(t.id)).firstOrNull;
    if (first == null) continue;
    final count = pair.value.length.clamp(2, 6);
    results.add(
      NextStep(
        first,
        '近期常用',
        '在 ${first.folder} 用 ${agentName(first.engine)} 新建会话',
        166 + count * 9,
        workspace: pair.key.space,
      ),
    );
  }
  results.sort((a, b) {
    final rank = b.score.compareTo(a.score);
    if (rank != 0) return rank;
    final time = b.topic.time.compareTo(a.topic.time);
    return time != 0 ? time : a.topic.id.compareTo(b.topic.id);
  });
  // Keep the first choice relevant, then offer a different kind of action
  // before repeating pins. A long pin list must not crowd everything else out.
  final choices = <NextStep>[];
  final reasons = <String>{};
  for (final step in results) {
    if (reasons.add(step.reason)) choices.add(step);
  }
  return [
    ...choices,
    ...results.where((s) => !choices.contains(s)),
  ].take(5).toList();
}

/// One compact invitation. The active item follows its session, not its index,
/// as status changes reorder the list in the background.
class NextCard extends StatefulWidget {
  const NextCard({super.key, required this.steps, required this.open});
  final List<NextStep> steps;
  final ValueChanged<NextStep> open;
  @override
  State<NextCard> createState() => _NextCardState();
}

class _NextCardState extends State<NextCard> {
  String? choice;
  @override
  Widget build(BuildContext context) {
    final ctx = context, steps = widget.steps;
    final index = steps.indexWhere((s) => s.key == choice);
    final next = steps[index < 0 ? 0 : index];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 5),
      child: Material(
        color: Color.alphaBlend(
          ctx.c.primaryContainer.withValues(alpha: .65),
          ctx.c.surface,
        ),
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('next-action'),
                onTap: () => widget.open(next),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 0, 11),
                  child: Row(
                    children: [
                      CustomPaint(
                        size: const Size(33, 36),
                        painter: SkiffPainter(
                          ctx.c.primary,
                          ctx.c.brightness == Brightness.dark,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: ctx.motion(150),
                          child: Column(
                            key: ValueKey(next.key),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '接下来',
                                    style: ctx.t.bodySmall!.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: ctx.c.primary,
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      '  ·  ${next.reason}',
                                      style: ctx.t.bodySmall,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                next.label,
                                key: const ValueKey('next-title'),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: ctx.t.titleMedium!.copyWith(
                                  fontSize: 14.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (steps.length > 1)
              IconButton(
                tooltip: '换一条建议',
                onPressed: () => setState(() {
                  choice =
                      steps[((index < 0 ? 0 : index) + 1) % steps.length].key;
                }),
                icon: Icon(
                  CupertinoIcons.arrow_2_circlepath,
                  size: 17,
                  color: ctx.c.primary,
                ),
              )
            else
              IconButton(
                tooltip: '打开建议',
                onPressed: () => widget.open(next),
                icon: Icon(
                  CupertinoIcons.chevron_right,
                  size: 15,
                  color: ctx.c.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
