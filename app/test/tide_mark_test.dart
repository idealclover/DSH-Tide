import 'dart:ui' as ui;

import 'package:dsh_tide/coast.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('whale, water and clear corners survive small and large marks', (
    tester,
  ) async {
    for (final size in [26, 35, 80]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: TideMark(size: size.toDouble()),
          ),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final pixels = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        } finally {
          image.dispose();
        }
      });
      expect(pixels, isNotNull);
      Color pixel(double x, double y) {
        final pos = ((size * y).floor() * size + (size * x).floor()) * 4;
        return Color.fromARGB(
          pixels!.getUint8(pos + 3),
          pixels.getUint8(pos),
          pixels.getUint8(pos + 1),
          pixels.getUint8(pos + 2),
        );
      }

      expect(pixel(0, 0).a, 0);
      expect(pixel(.56, .12), const Color(0xffd2f3f1), reason: 'mint sky');
      expect(pixel(.40, .45), const Color(0xff3188fb), reason: 'whale');
      expect(pixel(.75, .35), const Color(0xff134dc7), reason: 'raised tail');
      expect(pixel(.46, .94), const Color(0xff79e5d7), reason: 'water');
      expect(pixel(.235, .13).b, greaterThan(.8), reason: 'spray');
      expect(pixel(.235, .13).r, lessThan(.38), reason: 'spray');
      for (final eye in [.2075, .5575]) {
        expect(pixel(eye, .565).b, lessThan(.55), reason: 'eye at $size px');
      }
      final grin = [
        for (int y = (.585 * size).floor(); y <= .66 * size; y++)
          pixel(.38, (y + .5) / size).b,
      ];
      expect(
        grin.reduce((a, b) => a < b ? a : b),
        lessThan(.72),
        reason: 'smile at $size px',
      );
      final foam = [
        for (int y = (.77 * size).floor(); y < .88 * size; y++)
          pixel(.53, (y + .5) / size).r,
      ];
      expect(
        foam.reduce((a, b) => a > b ? a : b),
        greaterThan(.78),
        reason: 'foam at $size px',
      );
    }
  });
}
