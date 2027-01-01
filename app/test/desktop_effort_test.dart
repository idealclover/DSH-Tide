import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier;
import 'support/fake_remote.dart' show followSnapshot;

class _Desktop extends FixtureCarrier {
  String? effort = 'low';
  bool implicit = false;
  int seq = 4;
  int writes = 0;
  Completer<void>? wait;
  final levels = const [
    {'id': 'low'},
    {'id': 'high'},
    {'id': 'max'},
  ];
  Map<String, Object> get projection => {
    'selected': {
      'harness': 'codex',
      if (!implicit) 'model': 'main',
      if (effort != null) 'effort': effort,
    },
    'providers': [
      {'id': 'codex'},
    ],
  };

  void change(String? next, {int? event}) {
    final value = effort;
    effort = next;
    link.push('session/control', {
      'type': 'projection',
      'sessionId': 'a',
      'seq': event ?? ++seq,
      'changes': [
        {'key': 'federatedHarness', 'val': projection},
      ],
    });
    if (event != null) effort = value;
  }

  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'tideMobile/page') {
      return const r.RpcOk({
        'items': [
          {
            'sessionId': 'a',
            'engine': 'codex',
            'projections': {
              'values': {'title': '测试'},
            },
          },
        ],
        'next': null,
        'engines': ['codex'],
        'providers': ['codex'],
        'unreadCount': 0,
        'inherited': {'engine': 'codex', 'id': 'main', 'effort': 'max'},
        'favorites': [
          {'engine': 'codex', 'id': 'second', 'name': 'Writer'},
        ],
      });
    }
    if (endpoint == 'tideMobile/models') {
      if ((params['request'] as Map)['quotaOnly'] == true) {
        return const r.RpcOk({'windows': []});
      }
      return r.RpcOk({
        'available': true,
        'models': [
          {
            'id': 'main',
            'name': 'Main',
            'reasoningEfforts': levels,
            'rememberedEffort': 'high',
            'defaultReasoningEffort': 'low',
          },
          {
            'id': 'second',
            'name': 'Writer',
            'reasoningEfforts': levels,
            'rememberedEffort': 'high',
            'defaultReasoningEffort': 'low',
          },
          {
            'id': 'third',
            'name': 'Reader',
            'reasoningEfforts': levels,
            'rememberedEffort': 'bad',
            'defaultReasoningEffort': 'low',
          },
        ],
      });
    }
    if (endpoint == 'session/projections') {
      final snapshot = {
        'asOfSeq': seq,
        'values': {'federatedHarness': projection},
      };
      final gate = wait;
      if (gate != null) await gate.future;
      return r.RpcOk(snapshot);
    }
    if (endpoint == 'commands/execute' || endpoint == 'session/selectModel') {
      writes++;
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  final selector = find.byKey(const ValueKey('选择模型'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.pump();
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<Desk> mount(
    WidgetTester t,
    _Desktop desktop, {
    bool home = false,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final client = await r.DshClient.connectCarrier(desktop);
    final desk = Desk('test', client: client)..start();
    addTearDown(() async {
      desk.dispose();
      await client.close();
    });
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpWidget(
      TideApp(
        start: home ? Home(desk: desk) : Chat(desk: desk, initial: 'a'),
      ),
    );
    await t.pump();
    if (!home) {
      desktop.link.push('session/follow', followSnapshot('a', cursor: 4));
    }
    await t.pumpAndSettle();
    return desk;
  }

  testWidgets(
    'desktop changes update an open picker and a draft even when a stale response arrives',
    (t) async {
      final desktop = _Desktop();
      final desk = await mount(t, desktop);
      expect(find.text(' · 低'), findsOneWidget);
      await t.enterText(find.byType(TextField), '还没写完');
      await tap(t, selector);
      await tap(t, find.text('思考 · 低'));
      final wait = desktop.wait = Completer<void>();
      final pending = desk.readAgent('a');
      await t.pump();
      desktop.change('max');
      await t.pumpAndSettle();
      wait.complete();
      await pending;
      desktop.wait = null;
      desktop.change('high', event: 3);
      await t.pumpAndSettle();
      expect(desk.sessionModels['a']!.effort, 'max');
      expect(find.text('思考 · 最高'), findsOneWidget);
      expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '最高')).selected,
        isTrue,
      );
      expect(find.text(' · 最高'), findsOneWidget);
      expect(desk.drafts['a'], '还没写完');
      expect(desktop.writes, 0);
      desktop.change(null);
      await t.pumpAndSettle();
      expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '默认')).selected,
        isTrue,
      );
      expect(find.text(' · 最高'), findsNothing);
      await t.tapAt(const Offset(3, 4));
      await t.pumpAndSettle();
      expect(find.text('还没写完'), findsOneWidget);
      expect(desktop.writes, 0);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    },
  );
  testWidgets('resume recovers missing effort changes and retains a draft', (
    t,
  ) async {
    final desktop = _Desktop();
    final desk = await mount(t, desktop);
    await t.enterText(find.byType(TextField), 'keep me');
    await t.pumpAndSettle();
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    desktop.effort = 'xhigh';
    desktop.seq++;
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(' · 极高'), findsOneWidget);
    expect(desk.drafts['a'], 'keep me');
    expect(desktop.writes, 0);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'default external model may have a live effort without an explicit model ID',
    (t) async {
      final desktop = _Desktop()..implicit = true;
      final desk = await mount(t, desktop);
      expect(desk.sessionModels['a'], isNull);
      expect(find.text(' · 低'), findsOneWidget);
      desktop.change('max');
      await t.pumpAndSettle();
      expect(find.text(' · 最高'), findsOneWidget);
      expect(desktop.writes, 0);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    },
  );
  testWidgets(
    'follow computer previews its last choice but does not write it back; remembered favorites apply',
    (t) async {
      final desktop = _Desktop();
      final desk = await mount(t, desktop, home: true);
      expect(desk.newAgent, isNull);
      expect(desk.newModel, isNull);
      expect(desk.computerModel?.effort, 'max');
      expect(
        find.descendant(of: selector, matching: find.textContaining('最高')),
        findsNothing,
      );
      await tap(t, selector);
      expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Codex')).selected,
        true,
      );
      expect(find.text('思考 · 最高'), findsOneWidget);
      expect(find.text('思考 · 高'), findsOneWidget);
      await tap(t, find.text('思考 · 最高'));
      expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '最高')).selected,
        true,
      );
      await tap(t, find.widgetWithText(ChoiceChip, '收藏'));
      await tap(t, find.text('Writer'));
      expect(desk.newModel!.effort, 'high');
      expect(desk.newModel!.id, 'second');
      expect(desktop.writes, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'an explicit reset overrides model memory, and disabled levels cannot be selected',
    (t) async {
      final desktop = _Desktop();
      final d = await mount(t, desktop, home: true);
      await tap(t, selector);
      await tap(t, find.text('思考 · 高'));
      await tap(t, find.widgetWithText(ChoiceChip, '默认'));
      expect(d.newModel!.resetEffort, isTrue);
      expect(d.newModel!.effort, isNull);
      await tap(t, selector);
      await tap(t, find.text('Reader'));
      expect(d.newModel!.id, 'third');
      expect(d.newModel!.effort, 'low');
      expect(desktop.writes, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a narrow running session gives the model one line and keeps all actions',
    (t) async {
      final d = SampleDesk();
      d.sessionModels['ios'] = const LaunchModel(
        'dsh',
        'model',
        'DeepSeek V4 Pro',
        effort: 'max',
      );
      t.view.physicalSize = const Size(320, 650);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        TideApp(
          start: Chat(desk: d, initial: 'ios'),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'draft');
      await t.pumpAndSettle();
      expect(find.textContaining('最高'), findsNothing);
      expect(t.widget<Text>(find.text('DeepSeek V4 Pro')).maxLines, 1);
      expect(d.sessionModels['ios']!.effort, 'max');
      expect(find.text('插队'), findsOneWidget);
      expect(find.text('排队'), findsOneWidget);
      expect(find.byTooltip('添加附件'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
