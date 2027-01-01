import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Five narrow crests at the trailing edge. Only the 18px canvas repaints.
/// A timer per visible signal caps the paint rate independently of the display.
class RunningSignal extends StatefulWidget {
  const RunningSignal({super.key, required this.color, required this.seed});
  final Color color;
  final int seed;
  @override
  State<RunningSignal> createState() => _RunningSignalState();
}

class _RunningSignalState extends State<RunningSignal>
    with WidgetsBindingObserver {
  final phase = ValueNotifier<double>(0);
  Timer? timer;
  ScrollPosition? scroll;
  bool enabled = false;
  bool foreground =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    update();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    enabled =
        TickerMode.of(context) && !MediaQuery.disableAnimationsOf(context);
    scroll?.removeListener(update);
    scroll = Scrollable.maybeOf(context)?.position;
    scroll?.addListener(update);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) update();
    });
  }

  bool visible() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return true;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      box.paintBounds,
    );
    return rect.overlaps(viewport.paintBounds);
  }

  void update() {
    if (enabled && foreground && visible()) {
      timer ??= Timer.periodic(const Duration(milliseconds: 40), (t) {
        phase.value = (t.tick % 40) / 40;
      });
    } else {
      timer?.cancel();
      timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll?.removeListener(update);
    timer?.cancel();
    phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '进行中',
    child: RepaintBoundary(
      child: CustomPaint(
        size: const Size.square(18),
        painter: _Crests(
          widget.color,
          phase,
          enabled ? (widget.seed % 11) / 11 : null,
        ),
      ),
    ),
  );
}

class _Crests extends CustomPainter {
  _Crests(this.color, this.phase, this.offset) : super(repaint: phase);
  final Color color;
  final ValueNotifier<double> phase;
  final double? offset;
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..color = color
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round;
    final angle = 2 * math.pi * (phase.value + (offset ?? 0));
    for (var i = 0; i < 5; i++) {
      final x = 2.0 + 3.5 * i;
      final crest = 1.0 - (i - 2).abs() * .32;
      final wave = offset == null ? .78 : .5 + .5 * math.sin(angle - i * 1.22);
      final half = 1.2 + crest * (1.8 + 4.7 * wave);
      canvas.drawLine(Offset(x, 9 - half), Offset(x, 9 + half), brush);
    }
  }

  @override
  bool shouldRepaint(_Crests old) =>
      old.color != color || old.offset != offset || old.phase != phase;
}
