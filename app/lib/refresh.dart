import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'coast.dart';

/// Flutter owns the gesture and the refresh future. The revealed strip only
/// follows the vertical drag on the top-level session list.
class TideRefresh extends StatefulWidget {
  const TideRefresh({super.key, required this.onRefresh, required this.child});
  final RefreshCallback onRefresh;
  final Widget child;

  @override
  State<TideRefresh> createState() => _TideRefreshState();
}

class _TideRefreshState extends State<TideRefresh>
    with TickerProviderStateMixin {
  late final pull = AnimationController(vsync: this);
  late final swell = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1680),
  );
  late final motion = Listenable.merge([pull, swell]);
  RefreshIndicatorStatus? status;
  double drag = 0;
  bool reduced = false;
  bool visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = MediaQuery.disableAnimationsOf(context);
    visible = TickerMode.of(context);
    sync();
  }

  void sync() {
    if (!reduced &&
        visible &&
        (status == RefreshIndicatorStatus.refresh ||
            status == RefreshIndicatorStatus.snap)) {
      if (!swell.isAnimating) swell.repeat();
    } else {
      swell.stop();
    }
  }

  void change(RefreshIndicatorStatus? next) {
    status = next;
    sync();
    switch (next) {
      case RefreshIndicatorStatus.drag:
        drag = 0;
        pull.stop();
      case RefreshIndicatorStatus.snap:
        settle(.8, 150);
      case RefreshIndicatorStatus.done:
      case RefreshIndicatorStatus.canceled:
        settle(0, 230);
      case RefreshIndicatorStatus.armed:
      case RefreshIndicatorStatus.refresh:
      case null:
        break;
    }
  }

  void settle(double target, int ms) {
    pull.animateTo(
      target,
      duration: reduced ? Duration.zero : Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
    );
  }

  bool update(ScrollNotification n) {
    if (n.depth != 0 ||
        n.metrics.axis != Axis.vertical ||
        (status != RefreshIndicatorStatus.drag &&
            status != RefreshIndicatorStatus.armed)) {
      return false;
    }
    if (n is OverscrollNotification) {
      drag -= n.overscroll;
    } else if (n is ScrollUpdateNotification) {
      drag -= n.scrollDelta ?? 0;
    } else {
      return false;
    }
    final distance = math.max(1.0, n.metrics.viewportDimension / 6);
    pull.value = (drag / distance * .8).clamp(0.0, 1.0);
    return false;
  }

  @override
  void dispose() {
    pull.dispose();
    swell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    return NotificationListener<ScrollNotification>(
      onNotification: update,
      child: AnimatedBuilder(
        animation: motion,
        child: RefreshIndicator.noSpinner(
          onStatusChange: change,
          onRefresh: widget.onRefresh,
          child: widget.child,
        ),
        builder: (ctx, list) {
          final height = pull.value * 72;
          final active =
              status == RefreshIndicatorStatus.refresh ||
              status == RefreshIndicatorStatus.snap;
          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(offset: Offset(0, height), child: list),
                if (height > .5)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: height,
                    child: IgnorePointer(
                      child: Semantics(
                        liveRegion: true,
                        label: active
                            ? '正在刷新'
                            : status == RefreshIndicatorStatus.armed
                            ? '松开刷新'
                            : '下拉刷新',
                        child: RepaintBoundary(
                          child: CustomPaint(
                            key: const ValueKey('refresh-tide'),
                            painter: _Crest(
                              pull.value,
                              reduced ? 0 : swell.value,
                              palette,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Crest extends CustomPainter {
  const _Crest(this.level, this.phase, this.palette);
  final double level, phase;
  final ColorScheme palette;
  @override
  void paint(Canvas c, Size size) {
    c.clipRect(Offset.zero & size);
    final w = size.width, h = size.height, t = phase * math.pi * 2 + level * .9;
    // The boat and both moving shorelines meet at the same water level.
    double surface(double x, double angle) =>
        h - 14 + 3.5 * math.sin((x - w / 2) / 41 + angle);
    void wave(double offset, double angle, Color color) {
      final p = Path()..moveTo(0, h);
      for (double x = 0; x < w + 6; x += 5) {
        p.lineTo(x, surface(x, angle) + offset);
      }
      p
        ..lineTo(w, h)
        ..close();
      c.drawPath(p, Paint()..color = color);
    }

    wave(-4, -t + 1.5, palette.primary.withValues(alpha: .12));
    c.save();
    c.translate(w / 2, surface(w / 2, t));
    c.rotate(.082 * math.cos(t));
    c.translate(-16, -27);
    SkiffPainter(
      palette.primary,
      palette.brightness == Brightness.dark,
    ).paint(c, const Size(32, 34));
    c.restore();
    wave(0, t, palette.primary.withValues(alpha: .20));
    wave(6, t - 1.2, seaFoam.withValues(alpha: .60));
  }

  @override
  bool shouldRepaint(_Crest old) =>
      old.level != level || old.phase != phase || old.palette != palette;
}
