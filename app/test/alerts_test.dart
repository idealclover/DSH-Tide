import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/alerts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/chat.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier, record;

const _uuid = '550e8400-e29b-41d4-a716-446655440000';
const _mnemon = [
  'mnemon-review-v1-$_uuid',
  'mnemon-review-owner-v1-$_uuid',
  'mnemon-run-v1-$_uuid',
  'mnemon-task-v1-$_uuid',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late TideAlerts hub;
  late List<MethodCall> calls;
  late r.MemorySecretStore store;
  late bool allowed;
  String? launch;
  const question = (id: 'abc', request: '42', kind: AlertKind.question);
  setUp(() {
    launch = null;
    allowed = true;
    store = r.MemorySecretStore();
    hub = TideAlerts(store, 'accountA');
    calls = [];
    messenger.setMockMethodCallHandler(TideAlerts.channel, (c) async {
      calls.add(c);
      if (c.method == 'request' || c.method == 'allowed') return allowed;
      if (c.method == 'take') {
        final tag = launch;
        launch = null;
        return tag;
      }
      return null;
    });
  });
  testWidgets('foreground card opens the intended session above the composer', (
    t,
  ) async {
    await hub.enable(true);
    final desk = SampleDesk(alerts: hub);
    t.view.physicalSize = const Size(360, 790);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(TideApp(start: Home(desk: desk)));
    await t.pumpAndSettle();
    hub.baselineReady();
    hub.read('week', 1, 0);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 210));
    final card = find.byKey(const ValueKey('tide-alert'));
    expect(
      t.getBottomLeft(card).dy,
      lessThan(t.getTopLeft(find.byType(TextField)).dy),
    );
    await t.tap(card);
    await t.pumpAndSettle();
    expect(t.widget<Chat>(find.byType(Chat)).initial, 'week');
    expect(card, findsNothing);
    hub.read('ios', 2, 1);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 210));
    await t.drag(card, const Offset(0, -130));
    await t.pumpAndSettle();
    expect(card, findsNothing);
    await t.pumpWidget(const SizedBox());
    desk.dispose();
  });

  testWidgets('internal tasks never join grouped alerts or system posts', (
    t,
  ) async {
    await hub.enable(true);
    final shown = <TideAlert>[];
    hub.show = shown.add;
    hub.baselineReady();
    for (final id in [..._mnemon, 'fedsa-test']) {
      hub.read(id, 1, 0);
    }
    hub.read('normal', 1, 0);
    await t.pump(const Duration(milliseconds: 400));
    expect(shown.map((a) => a.id), ['normal']);
    hub.foreground = false;
    hub.requests([
      for (final id in _mnemon)
        (id: id, request: 'q', kind: AlertKind.question),
      (id: _mnemon.first, request: 'approve', kind: AlertKind.approval),
    ]);
    for (final id in _mnemon) {
      hub.read(id, 2, 0, failed: true);
    }
    hub.requests([
      ..._mnemon.map((id) => (id: id, request: 'q', kind: AlertKind.question)),
      question,
    ]);
    await t.pump(const Duration(milliseconds: 400));
    final payload =
        calls.singleWhere((c) => c.method == 'show').arguments as Map;
    expect(payload['title'], AlertKind.question.label);
  });

  testWidgets(
    'real messages about Mnemon and ordinary off-page chats stay eligible',
    (t) async {
      final host = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(host);
      final desk = Desk('test', client: client, alerts: hub);
      final shown = <TideAlert>[];
      hub.show = shown.add;
      await hub.enable(true);
      desk.start();
      await t.pump(const Duration(milliseconds: 100));
      host.link.push(r'$events', {
        'type': 'emit',
        'event': 'api-session/added',
        'args': [
          {
            'sessionId': 'mnemon-project',
            'projections': {
              'values': {'title': 'Mnemon · Idle review'},
            },
          },
        ],
      });
      for (final id in [
        _mnemon.first,
        'mnemon-project',
        'mnemon-review-v1-not-a-task',
        'off-page',
      ]) {
        host.link.push('sessionStatus/follow', {
          'type': 'changed',
          'state': {...record(1, 0), 'sessionId': id},
        });
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(shown.map((a) => a.id), [
        'mnemon-project',
        'mnemon-review-v1-not-a-task',
        'off-page',
      ]);
      expect(desk.state(_mnemon.first).unread, isTrue);
      expect(host.args, isNot(contains('sessionStatus/mark')));
      expect(host.args, isNot(contains('session/list')));
      expect(host.args, isNot(contains('session/follow')));
      host.link.push(r'$events', {
        'type': 'emit',
        'event': 'api-session/error',
        'args': [_mnemon.last, 'failed'],
      });
      await t.pump();
      expect(desk.problem, isNull);
      host.link.push(r'$events', {
        'type': 'emit',
        'event': 'api-session/error',
        'args': ['a', 'failed'],
      });
      await t.pump();
      expect(desk.problem, isNotNull);
      desk.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'archive, removal and late child metadata cancel pending and delivered alerts',
    (t) async {
      final host = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(host);
      final desk = Desk('test', client: client, alerts: hub);
      final shown = <TideAlert>[], dismissed = <String>[];
      hub.show = shown.add;
      hub.dismiss = dismissed.add;
      await hub.enable(true);
      desk.start();
      await t.pump(const Duration(milliseconds: 100));
      void status(String id, int turn) =>
          host.link.push('sessionStatus/follow', {
            'type': 'changed',
            'state': {...record(turn, 0), 'sessionId': id},
          });
      void archive(List<String> ids) => host.link.push('workspace/follow', {
        'type': 'archived',
        'archivedSessionIds': ids,
      });
      void emit(String name, Object arg) => host.link.push(r'$events', {
        'type': 'emit',
        'event': 'api-session/$name',
        'args': [arg],
      });
      for (final id in [
        'archived',
        'during',
        'child',
        'has-parent',
        'to-remove',
        'live',
      ]) {
        status(id, 1);
      }
      await t.pump();
      archive(['archived', 'during']);
      emit('added', {'sessionId': 'child', 'origin': 'subagent'});
      emit('added', {'sessionId': 'has-parent', 'parentSessionId': 'owner'});
      emit('removed', 'to-remove');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(shown.map((e) => e.id), ['live']);
      archive(['live']);
      await t.pump();
      expect(dismissed, ['live']);
      hub.foreground = false;
      status('during', 1);
      status('live', 2);
      status('to-remove', 2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(calls.where((c) => c.method == 'show'), isEmpty);
      status('during', 2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final shownTag =
          (calls.singleWhere((c) => c.method == 'show').arguments
              as Map)['tag'];
      archive(['during']);
      await t.pump();
      expect(
        calls.singleWhere((c) => c.method == 'cancel').arguments,
        shownTag,
      );
      launch = shownTag;
      await hub.attach();
      expect(hub.resolve(['during'], {}), isNull);
      expect(hub.pending, isFalse);
      archive([]);
      await t.pump();
      status('during', 3);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(calls.where((c) => c.method == 'show'), hasLength(2));
      desk.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'reconnect keeps internal history quiet and surfaces real approvals',
    (t) async {
      final host = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(host);
      final desk = Desk('test', client: client, alerts: hub);
      final shown = <TideAlert>[];
      hub.show = shown.add;
      await hub.enable(true);
      desk.start();
      await t.pump(const Duration(milliseconds: 100));
      expect(desk.canRead, isTrue);
      for (var pass = 0; pass < 2; pass++) {
        host.link.push('sessionStatus/follow', {
          'type': 'baseline',
          'items': [
            record(3, 2),
            for (final id in _mnemon) {...record(pass + 1, 0), 'sessionId': id},
          ],
        });
        await t.pump();
      }
      for (final id in [_mnemon[1], 'a']) {
        host.link.push(r'$events', {
          'type': 'waterfall',
          'event': 'approval/request',
          'agentId': id,
          'eventId': 'ask-$id',
          'request': {'toolName': 'read'},
        });
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(shown.single, (
        id: 'a',
        request: 'ask-a',
        kind: AlertKind.approval,
      ));
      expect(desk.state(_mnemon.first).completed, 2);
      expect(
        desk.requests,
        hasLength(2),
        reason:
            'Silencing a notification must never answer or remove an approval',
      );
      expect(host.args, isNot(contains(r'$events/result')));
      expect(host.args, isNot(contains('sessionStatus/mark')));
      desk.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );

  tearDown(() {
    hub.dispose();
    messenger.setMockMethodCallHandler(TideAlerts.channel, null);
  });
  testWidgets('notifications are opt-in and denied permission is never saved', (
    t,
  ) async {
    await hub.attach();
    expect(calls.any((c) => c.method == 'request'), false);
    allowed = false;
    expect(await hub.enable(true), false);
    expect(store.values, isEmpty);
    hub.baselineReady();
    hub.read('abc', 1, 0);
    await t.pump(const Duration(seconds: 1));
    expect(calls.any((c) => c.method == 'show'), false);
  });
  testWidgets(
    'skip history/manual unread/resync, suppress visible chat, cancel on read and answer',
    (t) async {
      final shown = <TideAlert>[];
      final closed = <String>[];
      hub.show = shown.add;
      hub.dismiss = closed.add;
      await hub.enable(true);
      hub.read('abc', 2, 0);
      hub.requests([question]);
      hub.baselineReady();
      hub.read('abc', 2, 2);
      hub.read('abc', 2, 0);
      hub.requests([]);
      hub.requests([question]);
      hub.visible = 'abc';
      hub.read('abc', 3, 2);
      hub.visible = null;
      await t.pump(const Duration(milliseconds: 400));
      expect(shown, isEmpty);
      hub.read('abc', 4, 2);
      hub.read('abc', 4, 4);
      await t.pump(const Duration(milliseconds: 400));
      expect(shown, isEmpty);
      hub.read('abc', 5, 4);
      hub.read('abc', 5, 4);
      await t.pump(const Duration(milliseconds: 400));
      expect(shown.single.kind, AlertKind.reply);
      hub.read('abc', 5, 5);
      expect(closed, ['abc']);
      hub.requests([(id: 'abc', request: '43', kind: AlertKind.approval)]);
      await t.pump(const Duration(milliseconds: 400));
      expect(shown.last.kind, AlertKind.approval);
      hub.requests([]);
      expect(closed.length, 2);
      expect(calls.any((c) => c.method == 'show'), false);
    },
  );
  testWidgets(
    'opaque notification taps only resolve on the right computer and once',
    (t) async {
      await hub.enable(true);
      hub.foreground = false;
      hub.baselineReady();
      hub.requests([question]);
      await t.pump(const Duration(milliseconds: 400));
      final payload =
          calls.singleWhere((m) => m.method == 'show').arguments as Map;
      expect(payload.keys.toSet(), {'tag', 'title'});
      final tag = payload['tag'] as String;
      expect(tag.length, 64);
      expect(payload['title'], AlertKind.question.label);
      launch = tag;
      final other = TideAlerts(store, 'accountB');
      await other.enable(true);
      await other.attach();
      expect(other.resolve(['abc'], {}), isNull);
      other.dispose();
      launch = tag;
      await hub.attach();
      expect(hub.resolve(['else'], {}), isNull);
      expect(hub.resolve(['abc'], {'abc': '42'}), (id: 'abc', request: '42'));
      expect(hub.resolve(['abc'], {}), isNull);
      await hub.enable(false);
      expect(store.values.containsKey('accountA'), false);
      expect(calls.last.method, 'clear');
    },
  );
  for (final reverse in [false, true]) {
    testWidgets(
      'approval beats a reply in either order and surviving requests stay visible, reverse=$reverse',
      (t) async {
        const approval = (id: 'abc', request: 'A', kind: AlertKind.approval);
        final shown = <TideAlert>[], closed = <String>[];
        hub.show = shown.add;
        hub.dismiss = closed.add;
        await hub.enable(true);
        hub.baselineReady();
        if (reverse) hub.read('abc', 1, 0);
        hub.requests([question, approval]);
        if (!reverse) hub.read('abc', 1, 0);
        await t.pump(const Duration(milliseconds: 350));
        expect(shown.single, approval);
        expect(hub.title(shown.single), '2 项待处理');
        hub.read('abc', 1, 1);
        hub.requests([question]);
        await t.pump(const Duration(milliseconds: 350));
        expect(closed, isEmpty);
        expect(shown.last, question);
        hub.requests([]);
        expect(closed, ['abc']);
      },
    );
  }

  testWidgets(
    'background notification replacements update silently, then fall back to the unread reply',
    (t) async {
      await hub.enable(true);
      hub.baselineReady();
      hub.foreground = false;
      hub.read('abc', 2, 1);
      await t.pump(const Duration(milliseconds: 350));
      hub.requests([question]);
      await t.pump(const Duration(milliseconds: 350));
      hub.requests([]);
      await t.pump(const Duration(milliseconds: 350));
      final notices = calls
          .where((m) => m.method == 'show')
          .map((m) => m.arguments as Map)
          .toList();
      expect(notices.map((m) => m['tag']).toSet(), hasLength(1));
      expect(notices.map((m) => m['title']), ['有新回复', '有问题等你回复', '有新回复']);
      expect(notices.map((m) => m['silent']), [null, true, true]);
      hub.read('abc', 2, 2);
      expect(calls.last.method, 'cancel');
    },
  );

  testWidgets(
    'grouped banners open a live list and route to the remaining chat',
    (t) async {
      await hub.enable(true);
      final d = SampleDesk(alerts: hub);
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(TideApp(start: Home(desk: d)));
      await t.pumpAndSettle();
      hub.baselineReady();
      hub.read('week', 1, 0);
      hub.read('ios', 2, 1);
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      await t.tap(find.text('2 个会话有新回复'));
      await t.pumpAndSettle();
      expect(find.text('有新回复'), findsNWidgets(2));
      hub.read('week', 1, 1);
      await t.pumpAndSettle();
      expect(find.text('有新回复'), findsOneWidget);
      await t.tap(find.text('有新回复'));
      await t.pumpAndSettle();
      expect(t.widget<Chat>(find.byType(Chat)).initial, 'ios');
      await t.pumpWidget(const SizedBox());
      d.dispose();
    },
  );
}
