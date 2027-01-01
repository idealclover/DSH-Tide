part of 'coast.dart';

/// Paint G3 on its original 100-unit grid. The foreground hides the whale
/// as it dives. Keeping its face rigid except for the eyes preserves the grin.
class SwimmingWhale extends CustomPainter {
  const SwimmingWhale(this.seconds, {this.dive = 0});
  final double seconds;
  final double dive;

  @override
  void paint(Canvas canvas, Size size) {
    _Mark.prepare(canvas, size);
    final t = seconds;
    final phase = t * math.pi;
    double interval(double start, double duration) =>
        ((t - start) / duration).clamp(0.0, 1.0);
    double pulse(double center, double radius) {
      final x = ((t % 4 - center) / radius).clamp(-1.0, 1.0);
      return .5 + .5 * math.cos(math.pi * x);
    }

    // A quick peek, a soft landing, then a slower dip with each swell.
    final peek = Curves.easeOutBack.transform(interval(0, .48));
    final bob = 1.9 * math.sin(phase - 1.4);
    final dip = pulse(3.22, .54);
    final depth = 31 * (1 - peek) + bob + 12 * dip + 36 * dive;
    canvas.save();
    // Keep the root tucked inside the silhouette even at full extension.
    canvas.translate(-2.8 - math.max(0, depth) * .22, depth * .74);
    canvas.translate(70, 64);
    canvas.rotate(.19 * math.sin(phase * 2 - .7) - .09 * dip - .15 * dive);
    canvas.translate(-70, -64);
    _Mark.tail(canvas);
    canvas.restore();

    canvas.save();
    canvas.translate(0, depth);
    _Mark.head(canvas);
    _Mark.shine(canvas);
    canvas.save();
    canvas.translate(0, 56.5);
    canvas.scale(1, 1 - .83 * pulse(1.42, .105));
    canvas.translate(0, -56.5);
    _Mark.eyes(canvas);
    canvas.restore();
    _Mark.grin(canvas);
    void droplet(double delay, void Function(Canvas) draw) {
      final spread = Curves.easeOutBack.transform(interval(.15 + delay, .29));
      final scale = spread * (1 - dive) * (1 - .74 * dip);
      if (scale <= 0) return;
      canvas.save();
      canvas.translate(35, 21 + 1.25 * math.sin(phase * 2 - 3 * delay));
      canvas.scale(scale);
      canvas.translate(-35, -21);
      draw(canvas);
      canvas.restore();
    }

    droplet(0, _Mark.leftDrop);
    droplet(.055, _Mark.rightDrop);
    canvas.restore();

    // The same two Béziers as G3. The lip leads the deeper water a touch.
    // Keep endpoints outside the clip so that the corners stay submerged.
    void swell(double lag, bool foam) {
      final a = phase / 2 - lag;
      final x = 8.0 * math.sin(a);
      final lift = 1.55 * math.sin(phase + .4 - lag) - 3 * dive;
      final curl = 3.8 * math.cos(a) + 1.6 * dip;
      final y = (foam ? 74.0 : 79.0) + lift;
      canvas.drawPath(
        Path()
          ..moveTo(-4, y + curl * .52)
          ..cubicTo(
            24 + x,
            y - 6 + curl,
            43 + x,
            y + (foam ? 15.75 : 17.5) - curl,
            73 + x,
            y + 1 - curl * .55,
          )
          ..cubicTo(
            87 + x,
            y - 6 - curl * .35,
            98 + x,
            y - 6 + curl * .4,
            110,
            y - 3 + curl * .52,
          )
          ..lineTo(110, 106)
          ..lineTo(-4, 106)
          ..close(),
        Paint()
          ..color = foam ? const Color(0xfffdfffc) : const Color(0xff79e5d7),
      );
    }

    swell(0, true);
    swell(.24, false);
  }

  @override
  bool shouldRepaint(SwimmingWhale old) =>
      old.seconds != seconds || old.dive != dive;
}

/// Indeterminate activity, with a compact crest for lists and G3 for pairing.
class TideActivity extends StatefulWidget {
  const TideActivity({super.key, this.markSize});
  final double? markSize;
  @override
  State<TideActivity> createState() => _TideActivityState();
}

class _TideActivityState extends State<TideActivity>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      clock.stop();
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.markSize;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final color = Theme.of(context).colorScheme.primary;
    if (size != null && reduced) return TideMark(size: size);
    return Semantics(
      label: size == null ? '加载中' : null,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: clock,
          builder: (_, _) => CustomPaint(
            size: size == null ? const Size(42, 16) : Size.square(size),
            painter: size == null
                ? _WaveDots(reduced ? 0 : clock.value * 3, color)
                : SwimmingWhale(clock.value * 4 + .5),
          ),
        ),
      ),
    );
  }
}

class _WaveDots extends CustomPainter {
  const _WaveDots(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 5; i++) {
      final crest = .5 + .5 * math.cos(2 * math.pi * (t - i * .16));
      paint.color = color.withValues(alpha: .34 + .66 * crest);
      canvas.drawCircle(
        Offset(size.width / 2 + (i - 2) * 8, size.height / 2 + 3 - 6 * crest),
        1.9 + .55 * crest,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveDots old) => old.t != t || old.color != color;
}
