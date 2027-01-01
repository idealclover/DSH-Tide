import 'package:dsh_remote/dsh_remote.dart' as r;
import 'dart:io';
import 'package:dsh_tide/about.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'protocol_test.dart' show FixtureCarrier, record;
import 'support/fake_remote.dart' show followSnapshot, logRecord;
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:dsh_tide/pick_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a full-height editor cannot acknowledge a hidden reply', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(784, 360);
    addTearDown(t.view.reset);
    final carrier = FixtureCarrier();
    final client = await r.DshClient.connectCarrier(carrier);
    final d = Desk('test', client: client)..start();
    await t.pump(const Duration(milliseconds: 70));
    carrier.link.push('sessionStatus/follow', {
      'type': 'changed',
      'state': record(3, 3),
    });
    await t.pump();
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: 'a'),
      ),
    );
    await t.pump();
    void push(Object record) => carrier.link.push('session/follow', record);
    push(followSnapshot('a', cursor: 10));
    await t.pump();
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 236);
    await t.enterText(find.byType(TextField), '新草稿');
    await t.pumpAndSettle();
    push(logRecord(11, 'turn/start', {'turn': 4}));
    push(
      logRecord(12, 'assistant/message', {
        'turn': 4,
        'step': 1,
        'message': {
          'role': 'assistant',
          'id': 'm',
          'content': [
            {'type': 'text', 'text': '新正文'},
          ],
        },
      }),
    );
    push(
      logRecord(13, 'turn/end', {
        'turn': 4,
        'reason': {'kind': 'completed'},
      }),
    );
    carrier.link.push('sessionStatus/follow', {
      'type': 'changed',
      'state': record(4, 3),
    });
    await t.pump();
    await t.pumpAndSettle();
    expect(find.text('新正文'), findsNothing);
    expect(find.text('有新消息'), findsOneWidget);
    expect(carrier.args['sessionStatus/mark'], isNull);
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(find.text('新正文'), findsOneWidget);
    expect(find.text('新草稿'), findsOneWidget);
    expect(carrier.args['sessionStatus/mark']?['action'], {
      'type': 'acknowledge',
      'throughTurn': 4,
    });
    await t.pumpWidget(const SizedBox());
    d.dispose();
    await client.close();
    await t.pump(const Duration(seconds: 1));
  });

  for (final split in [true, false]) {
    for (final session in [true, false]) {
      testWidgets(
        'high landscape IME keeps editor focused and send reachable, split=$split chat=$session',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(784, 360);
          t.view.padding = const FakeViewPadding(top: 24);
          addTearDown(t.view.reset);
          final d = SampleDesk()..splitPreferred = split;
          await t.pumpWidget(TideApp(start: Home(desk: d)));
          await t.pumpAndSettle();
          if (session) {
            await t.tap(find.text('相册首页用哪种布局？').hitTestable().first);
            await t.pumpAndSettle();
            if (find.byType(Answers).evaluate().isNotEmpty) {
              Navigator.pop(t.element(find.byType(Answers)));
              await t.pumpAndSettle();
            }
            expect(find.byType(Chat), findsOneWidget);
          }
          final field = find.byType(TextField).last;
          final id = session ? 'garden' : '';
          if (session) {
            d.queued[id] = [
              r.QueuedPrompt(
                r.Message(
                  id: 'q',
                  role: r.MessageRole.user,
                  source: const r.MessageSource('user', {}),
                  parts: const [r.TextPart('排队内容')],
                ),
                steering: false,
              ),
            ];
            d.emit();
            await t.pumpAndSettle();
          }
          await t.enterText(field, '草稿文本');
          await t.pumpAndSettle();
          final original = t.widget<TextField>(field).controller!;
          original.selection = const TextSelection.collapsed(offset: 2);
          t.view.viewInsets = const FakeViewPadding(bottom: 236);
          await t.pumpAndSettle();
          d.attach(id, [DraftFile(File('draft'), '草稿.txt', 123, null)]);
          await t.pumpAndSettle();
          expect(t.testTextInput.isVisible, isTrue);
          expect(original.selection.extentOffset, 2);
          expect(t.widget<TextField>(field).controller, same(original));
          final send = find.byTooltip('发送').last;
          expect(t.getBottomRight(send).dy, lessThanOrEqualTo(124));
          expect(t.getBottomRight(field).dy, lessThanOrEqualTo(124));
          expect(send.hitTestable(), findsOneWidget);
          expect(t.getCenter(send).dy, closeTo(t.getCenter(field).dy, 1));
          expect(
            find.byKey(const ValueKey('composer-more')).hitTestable(),
            findsOneWidget,
          );
          await t.tap(find.byKey(const ValueKey('composer-more')));
          t.view.viewInsets = FakeViewPadding.zero;
          await t.pumpAndSettle();
          expect(find.text('草稿.txt'), findsWidgets);
          expect(find.text('添加附件'), findsOneWidget);
          if (session) expect(find.text('排队 · 1'), findsWidgets);
          if (session) expect(find.textContaining('待回复 · 相册'), findsOneWidget);
          Navigator.pop(t.element(find.text('添加附件')));
          await t.pumpAndSettle();
          expect(original.text, '草稿文本');
          expect(d.filesFor(id), hasLength(1));
          await t.pumpWidget(const SizedBox());
          d.dispose();
        },
      );
    }
  }
  testWidgets(
    'photo mode requires consent and the hard limit cannot be overridden',
    (t) async {
      await t.pumpWidget(const TideApp(start: Scaffold(body: Text('ctx'))));
      final ctx = t.element(find.text('ctx'));
      final first = choosePhotoMode(
        ctx,
        const PhotoBudget(11, 310000000, 301989888, true),
      );
      await t.pumpAndSettle();
      expect(find.text('仍发图片'), findsNothing);
      await t.tap(find.text('返回分批'));
      await t.pumpAndSettle();
      expect(await first, isNull);
      final second = choosePhotoMode(
        ctx,
        const PhotoBudget(3, 40000000, 301989888, true),
      );
      await t.pumpAndSettle();
      expect(find.text('仍发图片'), findsOneWidget);
      await t.tap(find.text('改作文件'));
      await t.pumpAndSettle();
      expect(await second, isTrue);
    },
  );
  for (final about in [false, true]) {
    testWidgets('tap targets satisfy both mobile platforms, about=$about', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final sem = t.ensureSemantics();
      final d = SampleDesk();
      try {
        await t.pumpWidget(
          TideApp(start: about ? const AboutTide() : Home(desk: d)),
        );
        await t.pump(const Duration(milliseconds: 500));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox());
        d.dispose();
      }
    });
  }
}
