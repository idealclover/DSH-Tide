import 'package:flutter/material.dart';

import 'files.dart';
import 'style.dart';

String? downloadPercent(int count, int? total) {
  if (total == null || total <= 0) return null;
  if (count >= total) return '100%';
  return '${((count * 1000 ~/ total) / 10).toStringAsFixed(1)}%';
}

class DownloadProgress extends StatelessWidget {
  const DownloadProgress({
    super.key,
    required this.received,
    this.total,
    this.compact = false,
  });
  final int received;
  final int? total;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final known = total != null && total! > 0;
    final size = known ? readableBytes(total!) : null;
    final actual = downloadPercent(received, total);
    return Semantics(
      label: '下载进度',
      value: [
        ?actual,
        '已下载${readableBytes(received)}',
        if (size != null) '共$size',
      ].join('，'),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        // Smooth the step between two receipts. Never predict future bytes.
        tween: Tween(begin: received.toDouble(), end: received.toDouble()),
        duration: context.motion(250),
        curve: Curves.easeOutCubic,
        builder: (ctx, value, _) {
          final displayed = value.floor().clamp(0, received);
          final percent = downloadPercent(displayed, total);
          final style = ctx.t.bodyMedium!.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DownloadWave(
                known ? (displayed / total!).clamp(0, 1) : null,
                compact: compact,
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: percent == null
                    ? WrapAlignment.center
                    : WrapAlignment.spaceBetween,
                spacing: 10,
                runSpacing: 3,
                children: [
                  Text(
                    [readableBytes(displayed), ?size].join(' / '),
                    style: style.copyWith(color: ctx.c.onSurfaceVariant),
                  ),
                  if (percent != null)
                    Text(
                      percent,
                      style: style.copyWith(
                        color: ctx.c.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
