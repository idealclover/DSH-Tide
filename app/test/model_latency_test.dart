import 'dart:async';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/quota.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _SlowDesk extends SampleDesk {
  final catalog = Completer<List<LaunchModel>>();
  final limits = Completer<List<Allowance>>();

  @override
  Future<List<LaunchModel>> models(String engine, {bool force = false}) =>
      engine == 'codex' ? catalog.future : super.models(engine, force: force);

  @override
  Future<List<Allowance>> allowance(String engine) =>
      engine == 'codex' ? limits.future : super.allowance(engine);
}

void main() {
  final header = find.text('选择 Agent 和模型');
  final codex = find.widgetWithText(ChoiceChip, 'Codex');
  final agy = find.widgetWithText(ChoiceChip, 'Antigravity CLI');
  const testModel = LaunchModel('codex', 'sample', '测试模型');

  Future<_SlowDesk> open(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = _SlowDesk();
    await t.pumpWidget(TideApp(start: Home(desk: d)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('选择模型')));
    await t.pumpAndSettle();
    return d;
  }

  testWidgets(
    'a late previous catalog cannot change the panel or the active agent',
    (t) async {
      final d = await open(t);
      final start = t.getRect(header);
      await t.ensureVisible(codex);
      await t.pump();
      await t.tap(codex);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(t.getRect(header), start);
      await t.ensureVisible(agy);
      await t.pump();
      await t.tap(agy);
      await t.pumpAndSettle();
      d.catalog.complete([testModel]);
      await t.pumpAndSettle();
      expect(t.getRect(header), start);
      expect(find.text('Gemini 3 Flash'), findsOneWidget);
      expect(find.text(testModel.name), findsNothing);
    },
  );

  testWidgets('a pending quota never delays selection or reopens the panel', (
    t,
  ) async {
    final d = await open(t);
    await t.ensureVisible(codex);
    await t.pump();
    await t.tap(codex);
    await t.pump();
    d.catalog.complete([testModel]);
    await t.pumpAndSettle();
    await t.tap(find.text(testModel.name));
    await t.pumpAndSettle();
    expect(d.newModel?.id, testModel.id);
    expect(header, findsNothing);
    d.limits.complete(const [Allowance(42)]);
    await t.pumpAndSettle();
    expect(header, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('an old quota response cannot appear on a different tab', (
    t,
  ) async {
    final d = await open(t);
    d.catalog.complete([testModel]);
    await t.ensureVisible(codex);
    await t.pump();
    await t.tap(codex);
    await t.pumpAndSettle();
    await t.ensureVisible(agy);
    await t.pump();
    await t.tap(agy);
    await t.pumpAndSettle();
    d.limits.complete(const [Allowance(42)]);
    await t.pumpAndSettle();
    expect(find.text('余 42%'), findsNothing);
    expect(find.text('Gemini 3 Pro'), findsOneWidget);
  });
}
