import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'quota.dart';
import 'style.dart';

class AllowanceButton extends StatelessWidget {
  const AllowanceButton({
    super.key,
    required this.windows,
    required this.expanded,
    required this.toggle,
  });
  final List<Allowance> windows;
  final bool expanded;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final limit = windows.reduce((a, b) => a.remaining <= b.remaining ? a : b);
    final color = limit.remaining <= 20
        ? context.c.error
        : limit.remaining <= 50
        ? context.amber
        : context.good;
    return Semantics(
      label: '剩余额度 ${limit.percent}',
      expanded: expanded,
      button: true,
      onTap: toggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 44,
            minWidth: 44,
            maxWidth: 125,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    strokeCap: StrokeCap.round,
                    value: limit.remaining / 100,
                    color: color,
                    backgroundColor: color.withValues(alpha: .17),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '余 ${limit.percent}',
                    style: context.t.labelMedium!.copyWith(color: color),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  expanded
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 11,
                  color: context.c.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AllowanceDetails extends StatelessWidget {
  const AllowanceDetails(this.windows, {super.key});
  final List<Allowance> windows;
  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final w in windows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(w.title, style: context.t.bodyMedium),
                      ),
                      Text('剩余 ${w.percent}', style: context.t.labelMedium),
                    ],
                  ),
                  const SizedBox(height: 5),
                  LinearProgressIndicator(
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(2),
                    backgroundColor: context.c.surfaceContainerHighest,
                    color: w.remaining <= 20
                        ? context.c.error
                        : w.remaining <= 50
                        ? context.amber
                        : context.good,
                    value: w.remaining / 100,
                  ),
                  if (w.reset case final time?)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '${locale.formatShortDate(time)} ${TimeOfDay.fromDateTime(time).format(context)} 重置',
                        style: context.t.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
