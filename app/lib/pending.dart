import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'desk.dart';
import 'style.dart';

/// A new tap can target the same question again in the split layout.
/// Its identity survives rebuilds while the user is reading or replying.
class RequestTap {
  RequestTap(this.eventId);
  final String eventId;
}

class PendingRow extends StatelessWidget {
  const PendingRow({
    super.key,
    required this.task,
    required this.title,
    required this.onTap,
    this.compact = false,
    this.switcher,
  });
  final Task task;
  final String? title;
  final VoidCallback? onTap;
  final bool compact;
  final Widget? switcher;

  @override
  Widget build(BuildContext ctx) {
    final approval = task.kind == '待批准';
    final kind = Text(
      task.kind,
      maxLines: 1,
      style: ctx.t.bodySmall!.copyWith(
        fontWeight: FontWeight.w700,
        color: ctx.amber,
      ),
    );
    final question = Text(
      task.label,
      key: const ValueKey('request-body'),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: ctx.t.titleMedium!.copyWith(fontSize: 14.5),
    );
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  compact ? 5 : 11,
                  switcher == null ? 15 : 2,
                  compact ? 5 : 11,
                ),
                child: Row(
                  children: [
                    if (compact)
                      kind
                    else
                      SizedBox(
                        width: 33,
                        height: 36,
                        child: approval
                            ? Icon(
                                CupertinoIcons.lock_shield,
                                size: 26,
                                color: ctx.amber,
                              )
                            : CustomPaint(
                                painter: _Bubbles(ctx.amber, ctx.honey),
                              ),
                      ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: compact
                          ? question
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    kind,
                                    if (title != null && title!.isNotEmpty)
                                      Flexible(
                                        child: Text(
                                          '  ·  $title',
                                          key: const ValueKey('request-title'),
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                          style: ctx.t.bodySmall,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                question,
                              ],
                            ),
                    ),
                    if (switcher == null) ...[
                      const SizedBox(width: 7),
                      Icon(
                        CupertinoIcons.chevron_right,
                        size: 15,
                        color: ctx.amber,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        ?switcher,
      ],
    );
  }
}

class _Bubbles extends CustomPainter {
  const _Bubbles(this.ink, this.paper);
  final Color ink, paper;
  @override
  void paint(Canvas c, Size size) {
    final pen = Paint()..color = ink.withValues(alpha: .35);
    c.drawPath(
      Path()
        ..moveTo(19, 9)
        ..cubicTo(35, 7, 37, 23, 29, 26)
        ..lineTo(30, 31)
        ..lineTo(23, 28)
        ..cubicTo(11, 29, 5, 15, 19, 9),
      pen,
    );
    pen.color = ink;
    c.drawPath(
      Path()
        ..moveTo(13, 5)
        ..cubicTo(29, 5, 30, 26, 12, 25)
        ..lineTo(4, 29)
        ..lineTo(5.5, 23)
        ..cubicTo(-4, 17, 1, 5, 13, 5),
      pen,
    );
    pen.color = paper;
    for (var i = 0; i < 3; i++) {
      c.drawCircle(Offset(8 + i * 5.0, 15), 1.45, pen);
    }
  }

  @override
  bool shouldRepaint(_Bubbles old) => ink != old.ink || paper != old.paper;
}
