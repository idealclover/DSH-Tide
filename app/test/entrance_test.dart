import 'package:dsh_tide/coast.dart';
import 'package:dsh_tide/entrance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final whale = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is SwimmingWhale,
  );
  Widget app(String? status, {bool reduced = false, Widget? page}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TideEntrance(status: status, child: page ?? const Text('会话')),
        ),
      );

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('one continuous peek through first sync, no early dismissal', (
    tester,
  ) async {
    await tester.pumpWidget(app('正在连接'));
    await frames(tester, 56);
    expect(find.text('正在连接'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tapAt(const Offset(320, 310));
    await tester.pump();
    expect(whale, findsOneWidget);
    final time =
        (tester.widget<CustomPaint>(whale).painter as SwimmingWhale).seconds;
    await tester.pumpWidget(app('正在同步会话'));
    await frames(tester, 4);
    expect(find.text('正在同步会话'), findsOneWidget);
    expect(
      (tester.widget<CustomPaint>(whale).painter as SwimmingWhale).seconds,
      greaterThan(time),
    );
    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    expect(whale, findsNothing);
    expect(find.text('会话'), findsOneWidget);
    await tester.pumpWidget(app(null));
    expect(whale, findsNothing);
    await tester.pumpWidget(app('正在连接'));
    await frames(tester, 16);
    expect(find.text('正在连接'), findsOneWidget);
    await tester.pumpWidget(app(null, page: const Text('重试')));
    await tester.pumpAndSettle();
    expect(whale, findsNothing);
    expect(find.text('重试').hitTestable(), findsOneWidget);
  });

  testWidgets('quick restore never flashes connection copy', (tester) async {
    await tester.pumpWidget(app('正在连接'));
    await frames(tester, 2);
    await tester.pumpWidget(app(null));
    await frames(tester, 9);
    expect(whale, findsOneWidget);
    expect(find.text('正在连接'), findsNothing);
    await tester.pumpAndSettle();
    expect(whale, findsNothing);
  });

  testWidgets(
    'reduced motion keeps accessible feedback and no running ticker',
    (tester) async {
      await tester.pumpWidget(app('正在连接', reduced: true));
      await tester.pumpAndSettle();
      expect(whale, findsNothing);
      expect(find.byType(TideMark), findsOneWidget);
      expect(find.bySemanticsLabel('正在连接'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(app('正在同步会话', reduced: true));
      expect(find.text('正在同步会话'), findsOneWidget);
      await tester.pumpWidget(app(null, reduced: true));
      expect(find.byType(TideMark), findsNothing);
      expect(find.text('会话').hitTestable(), findsOneWidget);
      await tester.pumpWidget(app('正在连接'));
      await frames(tester, 7);
      await tester.pumpWidget(app('正在连接', reduced: true));
      await tester.pumpAndSettle();
      expect(whale, findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('confirmation stays above a pending connection', (tester) async {
    await tester.pumpWidget(app('正在连接'));
    await frames(tester, 10);
    final result = showDialog<bool>(
      context: tester.element(find.byType(TideEntrance)),
      builder: (ctx) => AlertDialog(
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('核对指纹'),
          ),
        ],
      ),
    );
    await frames(tester, 9);
    await tester.tap(find.text('核对指纹'));
    await frames(tester, 8);
    expect(await result, isTrue);
    expect(whale, findsOneWidget);
    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    expect(whale, findsNothing);
  });
}
