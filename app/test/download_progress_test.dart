import 'dart:ui' as ui;

import 'package:dsh_tide/download_progress.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the forward sail stays visible across the track in both sizes', (
    t,
  ) async {
    const width = 260.0;
    for (final compact in [false, true]) {
      final key = GlobalKey();
      Future<double> sailPosition(double? fraction) async {
        await t.pumpWidget(
          MaterialApp(
            theme: theme(compact ? Brightness.dark : Brightness.light),
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Center(
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: width,
                    child: DownloadWave(fraction, compact: compact),
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final columns = <int>{};
        await t.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            // Locate the apricot foresail, independent of light or dark water.
            for (int i = 0; i < bytes.lengthInBytes; i += 4) {
              if (bytes.getUint32(i) == 0xffa25dff) {
                columns.add((i ~/ 4) % image.width);
              }
            }
          } finally {
            image.dispose();
          }
        });
        expect(columns.length, greaterThan(6));
        expect(columns, everyElement(inExclusiveRange(0, width.toInt() - 1)));
        return columns.reduce((a, b) => a < b ? a : b).toDouble();
      }

      final start = await sailPosition(0);
      final middle = await sailPosition(.5);
      final end = await sailPosition(1);
      expect(start, lessThan(width / 4));
      expect(end, greaterThan(width * .75));
      expect(middle, closeTo((start + end) / 2, 1));
      expect(await sailPosition(null), middle);
    }
  });

  test(
    'an exact binary window still shows decimal MB and cannot round up to complete',
    () {
      expect(readableBytes(0), '0 B');
      expect(readableBytes(1024 * 1024), '1.05 MB');
      expect(readableBytes(1024 * 1024 * 40), '41.94 MB');
      expect(downloadPercent(2399, 10000), '23.9%');
      expect(downloadPercent(999999, 1000000), '99.9%');
      expect(downloadPercent(1, 1), '100%');
      expect(downloadPercent(0, 0), isNull);
      expect(downloadPercent(5, null), isNull);
    },
  );
  for (final reduced in [false, true]) {
    testWidgets('wave only interpolates confirmed bytes, reduced=$reduced', (
      t,
    ) async {
      Widget view(int count, {int? total = 10000000}) => MaterialApp(
        theme: theme(Brightness.dark),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(1.4),
            ),
            child: SizedBox(
              width: 260,
              child: DownloadProgress(received: count, total: total),
            ),
          ),
        ),
      );
      double? fraction() =>
          t.widget<DownloadWave>(find.byType(DownloadWave)).fraction;
      await t.pumpWidget(view(0));
      await t.pumpWidget(view(5000000));
      await t.pump(const Duration(milliseconds: 80));
      if (reduced) {
        expect(fraction(), .5);
      } else {
        expect(fraction(), inExclusiveRange(0, .5));
      }
      await t.pump(const Duration(seconds: 2));
      expect(fraction(), .5);
      expect(find.text('5.00 MB / 10.00 MB'), findsOneWidget);
      expect(find.text('50.0%'), findsOneWidget);
      expect(t.binding.transientCallbackCount, reduced ? 0 : greaterThan(0));
      await t.pumpWidget(view(5000000, total: null));
      await t.pump(const Duration(milliseconds: 300));
      expect(fraction(), isNull);
      expect(find.textContaining('%'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
}
