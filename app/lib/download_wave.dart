part of 'coast.dart';

/// The tide marks received bytes. The skiff moves only with progress and
/// waits in the center when the total is unknown.
class DownloadWave extends StatefulWidget {
  const DownloadWave(this.fraction, {super.key, this.compact = false});
  final double? fraction;
  final bool compact;

  @override
  State<DownloadWave> createState() => _DownloadWaveState();
}

class _DownloadWaveState extends State<DownloadWave>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  void _sync() {
    if (TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        widget.fraction != 1) {
      if (!_clock.isAnimating) _clock.repeat();
    } else {
      _clock.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(DownloadWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: double.infinity,
      height: widget.compact ? 52 : 74,
      child: CustomPaint(
        painter: _WavePainter(
          _clock,
          widget.fraction,
          Theme.of(context).colorScheme,
          MediaQuery.disableAnimationsOf(context),
        ),
      ),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.clock, this.fraction, this.colors, this.reduced)
    : super(repaint: clock);
  final Animation<double> clock;
  final double? fraction;
  final ColorScheme colors;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final phase = reduced ? 0.0 : clock.value * 2 * math.pi;
    final water = size.height - 11;
    final scale = math.min((size.height - 15) / 36, size.width / 80);
    final edge = 17 * scale;
    final x = edge + (size.width - 2 * edge) * (fraction ?? .5);
    double surface(double dx) {
      final angle = dx / 22 - 2 * phase;
      return water + 2 * math.sin(angle) + .72 * math.sin(2 * angle + phase);
    }

    final track = Color.alphaBlend(
      colors.primary.withValues(alpha: .15),
      colors.surface,
    );
    final front = Path()..moveTo(0, size.height);
    final back = Path()..moveTo(0, size.height);
    for (double dx = 0; dx < size.width + 3; dx += 2) {
      front.lineTo(dx, surface(dx));
      back.lineTo(dx, water - 2.5 + 2.4 * math.sin(dx / 23 - 2 * phase + 1.9));
    }
    for (final path in [front, back]) {
      path
        ..lineTo(size.width + 3, size.height)
        ..lineTo(0, size.height)
        ..close();
    }
    final bounds = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(bounds);
    canvas.drawPath(back, Paint()..color = track);
    // Use the same surface as the foreground so the hull follows the swell
    // rather than bobbing independently of it.
    final stern = surface(x - 10 * scale);
    final bow = surface(x + 10 * scale);
    final pitch = reduced ? 0.0 : math.atan2(bow - stern, 20 * scale);
    canvas.save();
    canvas.translate(x, surface(x));
    canvas.rotate(pitch * .72);
    canvas.scale(scale);
    canvas.translate(-17, -28);
    SkiffPainter(
      colors.primary,
      colors.brightness == Brightness.dark,
    )._paintBoat(canvas);
    canvas.restore();
    canvas.drawPath(front, Paint()..color = track);
    if (fraction != null) {
      final boundary = size.width * fraction!;
      canvas.clipRect(Rect.fromLTWH(0, 0, boundary, size.height));
      canvas.drawPath(front, Paint()..color = colors.primary);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.fraction != fraction ||
      old.colors != colors ||
      old.reduced != reduced;
}
