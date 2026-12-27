import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'coast.dart';

/// Stays under the Navigator's dialogs so pairing and trust prompts can
/// interrupt it. The first page lays out behind the water before the reveal.
class TideEntrance extends StatefulWidget {
  const TideEntrance({super.key, required this.child, this.status});
  final Widget child;
  final String? status;
  @override
  State<TideEntrance> createState() => _TideEntranceState();
}

class _TideEntranceState extends State<TideEntrance>
    with SingleTickerProviderStateMixin {
  static const peek = .54, reveal = .48;
  late final ticker = createTicker(_tick);
  final clock = ValueNotifier(0.0);
  Duration? previous;
  double? leaving;
  String? caption;
  bool finished = false;
  bool reduced = false;

  @override
  void initState() {
    super.initState();
    caption = widget.status;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      ticker.stop();
      previous = null;
      finished = widget.status == null;
    } else if (!finished && !ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void didUpdateWidget(TideEntrance old) {
    super.didUpdateWidget(old);
    if (widget.status != null) {
      caption = widget.status;
      leaving = null;
      if (finished) {
        clock.value = 0;
        previous = null;
        finished = false;
        if (!reduced) ticker.start();
      }
    } else {
      if (clock.value < .34) caption = null;
      if (reduced) finished = true;
    }
  }

  void _tick(Duration now) {
    final last = previous;
    previous = now;
    if (last == null) return;
    // Do not let a stalled first raster or a background pause eat the peek.
    final seconds =
        clock.value + (now - last).inMicroseconds.clamp(0, 50000) / 1e6;
    if (widget.status == null) {
      leaving ??= math.max(peek, clock.value);
      if (seconds >= leaving! + reveal) {
        finish();
        return;
      }
    }
    clock.value = seconds;
  }

  void finish() {
    if (finished || widget.status != null) return;
    ticker.stop();
    setState(() => finished = true);
  }

  @override
  void dispose() {
    ticker.dispose();
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(excluding: !finished, child: widget.child),
      if (!finished)
        Positioned.fill(
          child: Semantics(
            liveRegion: true,
            label: widget.status,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.status == null ? finish : null,
              child: AbsorbPointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: clock,
                    builder: (ctx, t, _) {
                      final exit = leaving == null
                          ? 0.0
                          : ((t - leaving!) / reveal).clamp(0.0, 1.0);
                      // Suppress a flash of copy on a fast launch.
                      final label = reduced || (leaving ?? t) > .34
                          ? caption
                          : null;
                      return _Arrival(t, exit, label, reduced);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Arrival extends StatelessWidget {
  const _Arrival(this.t, this.exit, this.status, this.reduced);
  final double t, exit;
  final String? status;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.colorScheme;
    final sweep = const Interval(
      .16,
      1,
      curve: Curves.easeInOutSine,
    ).transform(exit);
    final dive = const Interval(
      0,
      .54,
      curve: Curves.easeInOutSine,
    ).transform(exit);
    final fade =
        1 - const Interval(.28, .59, curve: Curves.easeOut).transform(exit);
    final scene = ColoredBox(
      color: palette.surface,
      child: Center(
        child: SizedBox(
          width: 340,
          height: 196,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (!reduced && fade > 0)
                Positioned.fill(
                  child: Opacity(
                    opacity: fade,
                    child: CustomPaint(painter: _Ripples(t, palette.primary)),
                  ),
                ),
              Opacity(
                opacity: fade,
                child: Transform.translate(
                  offset: Offset(0, 9 * dive),
                  child: reduced
                      ? const TideMark(size: 94)
                      : CustomPaint(
                          size: const Size.square(94),
                          painter: SwimmingWhale(t, dive: dive),
                        ),
                ),
              ),
              if (status != null)
                Positioned(
                  top: 159,
                  left: 0,
                  right: 0,
                  child: Opacity(
                    opacity: reduced
                        ? 1
                        : ((t - .34) / .16).clamp(0.0, 1.0) * (1 - dive),
                    child: Text(
                      status!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: palette.onSurfaceVariant,
                        letterSpacing: .7,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (sweep == 0) return scene;
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipPath(
          clipper: _Waterline(sweep, -28),
          child: ColoredBox(color: palette.primary.withValues(alpha: .30)),
        ),
        ClipPath(
          clipper: _Waterline(sweep, -13),
          child: ColoredBox(color: seaFoam.withValues(alpha: .66)),
        ),
        ClipPath(clipper: _Waterline(sweep), child: scene),
      ],
    );
  }
}

class _Waterline extends CustomClipper<Path> {
  const _Waterline(this.t, [this.offset = 0]);
  final double offset;
  final double t;
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height, dy = (h + 180) * t - 90 + offset;
    return Path()
      ..moveTo(0, dy)
      ..cubicTo(.32 * w, dy - 63, .66 * w, dy + 68, w, dy - 8)
      ..lineTo(w, h + 1)
      ..lineTo(0, h + 1)
      ..close();
  }

  @override
  bool shouldReclip(_Waterline old) => t != old.t || offset != old.offset;
}

class _Ripples extends CustomPainter {
  const _Ripples(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas c, Size size) {
    final a = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (int n = 0; n < 3; n++) {
      // An expanding wake on each swell. Stagger and overlap the rings
      // so the water stays alive during a slow connection.
      final age = t - n * .31;
      if (age < 0) continue;
      final f = (age % 1.84) / 1.63;
      if (f >= 1) continue;
      final r = 51 + f * 100;
      a.color = color.withValues(alpha: .20 * math.sin(math.pi * f));
      c.drawOval(
        Rect.fromCenter(
          center: Offset(size.width / 2, size.height / 2 + 39),
          width: r * 2,
          height: r * .29,
        ),
        a,
      );
    }
  }

  @override
  bool shouldRepaint(_Ripples old) => old.t != t || old.color != color;
}
