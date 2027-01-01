import 'dart:math' as math;
import 'package:flutter/material.dart';

part 'tide_mark.g.dart';
part 'whale.dart';
part 'download_wave.dart';

// G3's sea and sky are light accents. Use deeper teal under white text.
const ocean = Color(0xff00766e);
const seaFoam = Color(0xff79e5d7);
const mintSky = Color(0xffd2f3f1);

/// The whale and tide curves come from tools/icons.swift, as do the native icons.
class TideMark extends StatelessWidget {
  const TideMark({super.key, this.size = 36});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _Mark());
}

/// Animated only while visible. The scene has its own layer and paint clock.
class Coast extends StatefulWidget {
  const Coast({super.key, this.night, this.motion = true});
  final bool? night;
  final bool motion;
  @override
  State<Coast> createState() => _CoastState();
}

class _CoastState extends State<Coast> with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  void sync() {
    if (widget.motion &&
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!clock.isAnimating) clock.repeat();
    } else {
      clock.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(Coast old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _Harbor(
        clock,
        widget.night ?? Theme.of(context).brightness == Brightness.dark,
      ),
      size: Size.infinite,
    ),
  );
}

class _Harbor extends CustomPainter {
  _Harbor(this.clock, this.night) : super(repaint: clock);
  final Animation<double> clock;
  final bool night;
  @override
  bool shouldRepaint(_Harbor old) => old.clock != clock || old.night != night;
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final t = clock.value * math.pi * 2;
    const w = 400.0, h = 235.0;
    c.clipRect(Offset.zero & size);
    c.scale(size.width / w, size.height / h);
    final ratio = (size.height / h) / (size.width / w);
    final sky = night
        ? const [Color(0xff092736), Color(0xff155267), Color(0xff64959d)]
        : const [Color(0xffd9f4f5), Color(0xfff8f6e8), Color(0xffffddae)];
    final water = night
        ? const [Color(0xff307081), Color(0xff0c414f), Color(0xff062631)]
        : const [Color(0xff77c8c3), Color(0xff29989f), Color(0xff006875)];
    Paint solid(Color color) => Paint()..color = color;
    void gradient(Rect rect, List<Color> colors) {
      c.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: colors,
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(rect),
      );
    }

    void dot(double x, double y, double r, Color col) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: r * 2 * ratio.clamp(.70, 1.15),
          height: r * 2,
        ),
        solid(col),
      );
    }

    void stroke(Path p, Color col, double width) {
      c.drawPath(
        p,
        Paint()
          ..color = col
          ..strokeWidth = width
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    void rect(double x, double y, double width, double height, Color color) =>
        c.drawRect(Rect.fromLTWH(x, y, width, height), solid(color));
    void poly(List<double> v, Color color) {
      final path = Path()..moveTo(v[0], v[1]);
      for (var i = 2; i < v.length; i += 2) {
        path.lineTo(v[i], v[i + 1]);
      }
      c.drawPath(path..close(), solid(color));
    }

    gradient(const Rect.fromLTWH(0, 0, w, 145), sky);
    final light = night ? const Color(0xfffff0cc) : const Color(0xffff9b51);
    if (night) {
      for (int i = 0; i < 25; i++) {
        dot(
          (i * 87 + 32) % 400.0,
          (i * 23) % 90.0 + 6,
          .6 + math.sin(i * 43 + t * 2) * .22,
          Colors.white70,
        );
      }
    }
    dot(116, 93, 45, light.withValues(alpha: .09));
    dot(116, 93, 34, light.withValues(alpha: .19));
    dot(116, 93, 26, light);
    for (int i = 0; i < 6; i++) {
      final dx = i * 81 % 360 + math.sin(t + i) * 8;
      final y = 38.0 + (i * 43) % 66;
      stroke(
        Path()
          ..moveTo(dx, y)
          ..relativeLineTo(15 + i * 4, 0),
        Colors.white.withValues(alpha: night ? .1 : .65),
        1.2,
      );
    }
    // Two distant headlands and a clear channel for the sun's reflection.
    poly([
      0,
      95,
      18,
      99,
      33,
      109,
      47,
      109,
      71,
      120,
      83,
      119,
      116,
      133,
      140,
      138,
      0,
      141,
    ], night ? const Color(0xff215267) : const Color(0xff9abcb6));
    poly([
      0,
      113,
      18,
      114,
      35,
      122,
      53,
      125,
      80,
      137,
      0,
      144,
    ], night ? const Color(0xff123949) : const Color(0xff608f92));
    poly([
      168,
      139,
      199,
      129,
      220,
      127,
      240,
      119,
      253,
      121,
      289,
      94,
      310,
      107,
      336,
      106,
      380,
      78,
      400,
      73,
      400,
      145,
    ], night ? const Color(0xff204c60) : const Color(0xff99bbb6));
    poly([
      224,
      139,
      247,
      130,
      268,
      132,
      310,
      111,
      340,
      117,
      360,
      103,
      380,
      102,
      400,
      96,
      400,
      145,
    ], night ? const Color(0xff113d50) : const Color(0xff5e9497));
    gradient(const Rect.fromLTWH(0, 138, w, 98), water);
    for (int i = 0; i < 64; i++) {
      final y = 139.5 + (i * 37) % 44;
      final dx = (i * 89) % 404 + math.sin(t * 2 + i) * 5;
      rect(dx, y, 3 + (i * 13) % 17, .7, Colors.white.withValues(alpha: .17));
    }
    for (int i = 0; i < 21; i++) {
      final y = 139.0 + i * 2.12;
      final len = 6.0 + (i * 17) % 26;
      final x = 116 + math.sin(i * 13 + t * 3) * 11;
      rect(x - len / 2, y, len, 1, light.withValues(alpha: .85 - i * .028));
    }
    const rock = Color(0xff114455);
    final dark = night ? const Color(0xff062937) : rock;
    // Lighthouse, lamp, roof, platform and windows.
    c.save();
    c.translate(306, 132);
    c.scale(ratio.clamp(.78, 1.18), 1);
    if (night) {
      c.drawPath(
        Path()
          ..moveTo(0, -63)
          ..lineTo(-242, -60 + math.sin(t * 2) * 26)
          ..lineTo(-240, -90 + math.sin(t * 2) * 26)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            colors: [light.withValues(alpha: 0), light.withValues(alpha: .4)],
          ).createShader(const Rect.fromLTWH(-225, -100, 225, 65)),
      );
    }
    const white = Color(0xfffff4da);
    final red = night ? const Color(0xffc16d51) : const Color(0xffe36d42);
    poly([-11, 1, -6, -53, 6, -53, 11, 1], white);
    poly([-7.4, -40, 7.4, -40, 8.3, -28, -8.3, -28], red);
    poly([1, -53, 6, -53, 11, 1, 2, 1], dark.withValues(alpha: .23));
    rect(-10, -56, 20, 4, dark);
    rect(-6, -67, 12, 11, dark);
    rect(-4, -65, 8, 8, light);
    poly([-9, -67, 0, -75, 9, -67], red);
    rect(-.6, -79, 1.2, 5, dark);
    for (int i = 0; i < 3; i++) {
      rect(-3, -49 + i * 15, 2.6, 5, dark);
    }
    for (int i = 0; i <= 4; i++) {
      rect(-9 + i * 4.3, -61, 1, 6, dark);
    }
    rect(-9, -61, 18, .9, dark);
    dot(0, -61, 9, light.withValues(alpha: .19 + math.sin(t * 4) * .12));
    rect(10, -13, 17, 14, white);
    poly([7, -12, 17, -21, 29, -12], red);
    rect(17, -8, 4, 8, dark);
    c.restore();
    poly([
      216,
      153,
      240,
      145,
      247,
      140,
      266,
      137,
      275,
      130,
      296,
      125,
      328,
      128,
      345,
      120,
      377,
      125,
      400,
      117,
      400,
      157,
    ], dark);
    poly([
      252,
      150,
      270,
      142,
      298,
      141,
      318,
      131,
      338,
      134,
      351,
      127,
      387,
      139,
      400,
      134,
      400,
      159,
    ], night ? const Color(0xff0a303c) : const Color(0xff1d5862));
    for (final bird in [
      [173.0, 53.0, 1.0],
      [198.0, 46.0, .65],
      [214.0, 62.0, .47],
    ]) {
      c.save();
      c.translate(
        bird[0] + math.sin(t) * 8,
        bird[1] + math.sin(t * 2 + bird[0]) * 2,
      );
      c.scale(bird[2]);
      stroke(
        Path()
          ..moveTo(-8, -3)
          ..quadraticBezierTo(-2, -4, 0, 1)
          ..quadraticBezierTo(3, -4, 9, -3),
        night ? white : rock,
        1.45,
      );
      c.restore();
    }
    c.save();
    c.translate(173 + math.cos(t) * 10, 164 + math.sin(t * 4) * 1.6);
    c.rotate(math.sin(t * 4) * .035);
    poly([-11, 0, 12, 0, 7, 3, -8, 3], dark);
    rect(-1, -24, 1, 24, dark);
    poly([-2, -22, -2, -3, -11, -3], white);
    poly([1, -18, 10, -3, 1, -4], red);
    c.restore();
    for (int i = 0; i < 4; i++) {
      final base = 173.0 + i * 15;
      final off = math.sin(t * (i.isEven ? 1 : 2) + i * 2) * 26;
      final p = Path()
        ..moveTo(-5, base)
        ..cubicTo(
          92 + off,
          base - 28,
          143 - off,
          base + 27,
          242 + off,
          base + 6,
        )
        ..quadraticBezierTo(335 - off, base - 16, 410, base + 2);
      final fill = night
          ? [0xff1e6472, 0xff115261, 0xff0b404e, 0xff092f3c]
          : [0xff68c8bf, 0xff25a4a5, 0xff097e88, 0xff006073];
      c.drawPath(
        Path.from(p)
          ..lineTo(410, 240)
          ..lineTo(-5, 240)
          ..close(),
        solid(Color(fill[i])),
      );
      stroke(p, Colors.white.withValues(alpha: night ? .16 : .55), 1);
    }
  }
}

// A small sail drawn in the same palette as the harbor on the welcome page.
class SkiffPainter extends CustomPainter {
  const SkiffPainter(this.teal, this.dark);
  final Color teal;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 34, size.height / 37);
    _paintBoat(canvas);
    canvas.drawPath(
      Path()
        ..moveTo(2, 33)
        ..cubicTo(11, 28, 20, 37, 32, 32),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = teal.withValues(alpha: .68),
    );
  }

  // The download indicator supplies its own waterline. On this 34 × 37
  // grid the hull spans x = 2..32, with the keel at y = 29.
  void _paintBoat(Canvas canvas) {
    void fill(Path p, Color c) => canvas.drawPath(p, Paint()..color = c);
    fill(
      Path()
        ..moveTo(16, 1)
        ..lineTo(16, 22)
        ..lineTo(3, 22)
        ..close(),
      teal,
    );
    fill(
      Path()
        ..moveTo(19, 7)
        ..lineTo(30, 22)
        ..lineTo(19, 22)
        ..close(),
      const Color(0xffffa25d),
    );
    fill(
      Path()
        ..moveTo(2, 24)
        ..lineTo(32, 24)
        ..lineTo(26, 29)
        ..lineTo(9, 29)
        ..close(),
      dark ? Colors.white : const Color(0xff063d49),
    );
  }

  @override
  bool shouldRepaint(SkiffPainter old) => old.teal != teal || old.dark != dark;
}
