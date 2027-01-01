import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/session_flow.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/queue_view.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier, settle;
import 'support/fake_remote.dart' show followSnapshot, logRecord;

Map<String, Object> message(String id, String text, {String kind = 'user'}) => {
  'id': id,
  'role': 'user',
  'source': {'kind': kind, 'rpcId': 'rpc-$id'},
  'content': [
    {'type': 'text', 'text': text},
  ],
};
r.SessionLogEvent event(
  int seq,
  String type, [
  Map<String, Object> data = const {},
]) => r.SessionLogEvent.fromJson({
  'seq': seq,
  'time': seq * 1000,
  'type': type,
  'data': data,
});
r.SessionLogEvent splice(
  int seq, {
  List<Object> add = const [],
  int remove = 0,
  int start = 0,
  bool canceled = false,
  String target = 'next-turn',
}) => event(seq, 'agent/inbox/spliced', {
  'start': start,
  'target': target,
  'removedCount': remove,
  'inserted': add,
  if (canceled) 'outcome': 'canceled',
});

void main() {
  test(
    'an attachment stays before a later switch even without another user message',
    () {
      final items = withDeliveries(
        [
          const r.AssistantChatItem(
            id: '1',
            text: '已完成',
            reasoning: '',
            seq: 5,
          ),
          const r.AssistantChatItem(
            id: '2',
            text: '再看下一步',
            reasoning: '',
            seq: 9,
          ),
        ],
        [
          event(6, 'deliverables/presented', {
            'files': [
              {'path': 'result.md'},
            ],
          }),
          event(10, 'deliverables/presented', {
            'files': [
              {'path': 'result.pdf'},
            ],
          }),
        ],
      );
      final rows = withSwitches(items, const [
        AgentChange(8, 'codex', 'dsh'),
        AgentChange(11, 'dsh', 'codex'),
      ]).toList();
      expect(
        rows.map((row) => row is AgentChange ? row.seq : timelineSequence(row)),
        [5, 6, 8, 9, 10, 11],
      );
    },
  );
  test('step and turn projections cannot display the same prompt twice', () {
    final flow = SessionFlow();
    final one = message('one', 'again'), two = message('two', 'again');
    flow.reset([
      splice(1, add: [one, two]),
      splice(2, add: [one], target: 'next-step'),
    ]);
    expect(flow.waiting.map((q) => q.id), ['one', 'two']);
    expect(flow.waiting.first.steering, true);
    flow.apply(event(3, 'user/message', one));
    expect(flow.waiting.single.id, 'two');
    flow.apply(splice(4, remove: 1, target: 'next-step'));
    expect(flow.visibleEchoes([]), isEmpty);
  });
  testWidgets(
    'content remains at the same vertical position during streaming and appends until returning to the end',
    (t) async {
      final d = SampleDesk();
      final history = d.history['ios'] = [
        for (int i = 0; i < 62; i++) '阅读定位第$i条',
      ];
      t.view.physicalSize = const Size(390, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        TideApp(
          start: Chat(desk: d, initial: 'ios'),
        ),
      );
      await t.pumpAndSettle();
      final list = find.byType(ListView).first;
      await t.drag(list, const Offset(0, 480));
      await t.pumpAndSettle();
      expect(find.byTooltip('回到最新消息'), findsOneWidget);
      final target = [
        for (int i = 0; i < 62; i++) find.text('阅读定位第$i条'),
      ].firstWhere((f) => f.hitTestable().evaluate().isNotEmpty);
      final y = t.getTopLeft(target).dy;
      for (int i = 0; i < 4; i++) {
        history.last = '新的流式输出' * (i * 26 + 1);
        history.addAll(['下一条$i', '最新回答$i']);
        d.emit();
        await t.pump(const Duration(milliseconds: 150));
        expect(t.getTopLeft(target).dy, closeTo(y, .1));
      }
      await t.tap(find.byKey(const ValueKey('new-below')));
      await t.pumpAndSettle();
      expect(find.text('最新回答3'), findsOneWidget);
      expect(find.byKey(const ValueKey('new-below')), findsNothing);
    },
  );
  testWidgets(
    'real watch shows a desktop switch and accepted text before compaction commits',
    (t) async {
      final carrier = FixtureCarrier()..agent = 'codex';
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client)..start();
      await t.pump(const Duration(milliseconds: 50));
      d.selected['a'] = 'codex';
      await t.pumpWidget(
        TideApp(
          start: Chat(desk: d, initial: 'a'),
        ),
      );
      await t.pump();
      void push(Object value) => carrier.link.push('session/follow', value);
      push(followSnapshot('a', cursor: 12216));
      await t.pump();
      await t.pump();
      push(
        logRecord(12217, 'command/run', {
          'name': 'harness',
          'args': 'dsh',
          'commandId': 'c',
        }),
      );
      await t.pump();
      await t.pump();
      expect(find.text('正在切换至'), findsOneWidget);
      carrier.agent = 'dsh';
      push(
        logRecord(12218, 'command/done', {'commandId': 'c', 'kind': 'success'}),
      );
      push(logRecord(12219, 'model/selection', {}));
      final m = message('test', '对照电脑上的显示');
      push(
        logRecord(12220, 'agent/inbox/spliced', {
          'target': 'next-turn',
          'start': 0,
          'inserted': [m],
        }),
      );
      push(logRecord(12221, 'turn/start', {'turn': 71}));
      push(
        logRecord(12222, 'agent/inbox/spliced', {
          'target': 'next-turn',
          'start': 0,
          'removedCount': 1,
          'inserted': [],
        }),
      );
      push(logRecord(12223, 'compaction/start', {}));
      await t.pump();
      await t.pump();
      expect(find.byType(AgentTransition), findsOneWidget);
      expect(find.text('正在整理上下文…'), findsOneWidget);
      expect(find.text('对照电脑上的显示'), findsOneWidget);
      expect(find.byKey(const ValueKey('show-queue')), findsNothing);
      expect(find.byTooltip('加入队列'), findsOneWidget);
      await t.pump(const Duration(seconds: 125));
      expect(find.text('对照电脑上的显示'), findsOneWidget);
      push(logRecord(12224, 'compaction/summary', {}));
      push(
        logRecord(
          12225,
          'user/message',
          message('checkpoint', '非用户内容', kind: 'compact-checkpoint'),
        ),
      );
      push(logRecord(12226, 'compaction/end', {}));
      push(logRecord(12227, 'step/start', {}));
      push(logRecord(12228, 'system/message', {}));
      push(logRecord(12229, 'user/message', m));
      await t.pump();
      await t.pump();
      expect(find.byType(AcceptedPrompt), findsNothing);
      expect(find.text('非用户内容'), findsNothing);
      expect(find.text('对照电脑上的显示'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      d.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );
  test(
    'a desktop switch and claimed prompt remain visible across compaction and resync',
    () {
      final m = message('m', '继续检查');
      final log = [
        event(12217, 'command/run', {
          'name': 'harness',
          'args': 'dsh',
          'commandId': 'c',
        }),
        event(12218, 'command/done', {'commandId': 'c', 'kind': 'success'}),
        event(12219, 'model/selection'),
        splice(12220, add: [m]),
        event(12221, 'turn/start', {'turn': 71}),
        splice(12222, remove: 1),
        event(12223, 'compaction/start'),
        event(12224, 'summary'),
        event(
          12225,
          'user/message',
          message('checkpoint', 'internal', kind: 'compact-checkpoint'),
        ),
      ];
      final flow = SessionFlow();
      flow.apply(log.first, currentAgent: 'codex');
      expect(flow.changes.single.pending, true);
      expect(flow.apply(log[1]), true);
      expect(flow.changes.single.from, 'codex');
      expect(flow.changes.single.pending, false);
      final local = [
        PromptEcho('继续检查', [], DateTime.now(), requestId: 'rpc-m'),
      ];
      for (final e in log.skip(2)) {
        flow.apply(e);
        expect(flow.visibleEchoes(local).length + flow.waiting.length, 1);
      }
      expect(flow.compacting, true);
      expect(flow.waiting, isEmpty);
      expect(flow.visibleEchoes([]).single.text, '继续检查');
      flow.reset(
        log,
        projections: const r.SessionProjections(12225, {
          'inbox': {'next-turn': [], 'next-step': []},
          'federatedHarness': {
            'selected': {'previousHarness': 'codex', 'harness': 'dsh'},
          },
        }),
      );
      expect(flow.changes.single.from, 'codex');
      expect(flow.changes.single.to, 'dsh');
      expect(flow.visibleEchoes(local).single.text, '继续检查');
      flow.apply(event(12226, 'compaction/end'));
      expect(flow.compacting, false);
      flow.apply(event(12229, 'user/message', m));
      flow.apply(log[3]);
      expect(flow.visibleEchoes(local), isEmpty);
      expect(flow.waiting, isEmpty);
      final lines = withSwitches([
        r.UserChatItem(
          seq: 1,
          time: DateTime.now(),
          text: 'before',
          images: [],
          files: [],
        ),
        r.UserChatItem(
          seq: 12229,
          time: DateTime.now(),
          text: 'after',
          images: [],
          files: [],
        ),
      ], flow.changes).toList();
      expect(lines[1], isA<AgentChange>());
    },
  );
  test(
    'canceled commands and canceled prompts do not become accepted bubbles',
    () {
      final flow = SessionFlow()
        ..reset([
          event(1, 'command/run', {
            'commandId': 'c',
            'name': 'harness',
            'args': 'codex',
          }),
          event(2, 'command/done', {'commandId': 'c', 'kind': 'failed'}),
          splice(
            3,
            add: [
              message('a', 'hidden', kind: 'tool'),
              message('b', 'hello'),
            ],
          ),
          splice(
            4,
            start: 1,
            remove: 1,
            canceled: true,
            add: [message('b', 'edited')],
          ),
        ]);
      expect(flow.changes, isEmpty);
      expect(flow.waiting.single.text, 'edited');
      flow.apply(splice(5, start: 1, remove: 1, canceled: true));
      flow.apply(splice(6, add: [message('b', 'edited')], target: 'next-step'));
      expect(flow.waiting.single.steering, true);
      flow.apply(splice(7, target: 'next-step', remove: 1, canceled: true));
      expect(flow.visibleEchoes([]), isEmpty);
      expect(flow.waiting, isEmpty);
    },
  );
  test(
    'the real client queues by default and uses scoped updates for steering, editing and removal',
    () async {
      final carrier = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client)..start();
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      await settle(d);
      Map request(String name) =>
          carrier.args['session/$name']!['request'] as Map;
      await d.send('a', '一', 'dsh');
      expect(request('prompt')['mode'], 'queue');
      expect(d.receipts('a').single.requestId, request('prompt')['requestId']);
      await d.send('a', '二', 'dsh', steer: true);
      expect(request('prompt')['mode'], 'steer');
      const suffix = '\n\n工作区附件\n- "./图表.pdf"';
      final item = r.QueuedPrompt(
        r.Message.fromJson(message('abc', '原文$suffix')),
        steering: false,
      );
      await d.updateQueued('a', item, QueueAction.edit, text: '改后');
      expect(request('updateQueue'), {
        'sessionId': 'a',
        'itemId': 'abc',
        'action': {
          'kind': 'edit',
          'content': [
            {'type': 'text', 'text': '改后$suffix'},
          ],
        },
      });
      for (final action in [QueueAction.steer, QueueAction.remove]) {
        await d.updateQueued('a', item, action);
        expect(request('updateQueue')['action'], {'kind': action.name});
      }
      final binary = r.QueuedPrompt(
        r.Message(
          id: '1',
          role: r.MessageRole.user,
          source: const r.MessageSource('user', {}),
          parts: [
            r.FilePart(r.FileAttachment.fromJson({'name': 'a.pdf'})),
          ],
        ),
        steering: false,
      );
      expect(editablePrompt(binary), false);
      await expectLater(
        d.updateQueued('a', binary, QueueAction.edit, text: 'edit'),
        throwsA(isA<Issue>()),
      );
      await expectLater(
        d.updateQueued('codex:raw', item, QueueAction.remove),
        throwsA(isA<Issue>()),
      );
      expect(carrier.args.containsKey('session/cancel'), false);
    },
  );
  Future<SampleDesk> chat(WidgetTester t, {String id = 'ios'}) async {
    t.view.physicalSize = const Size(320, 680);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = SampleDesk();
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: id),
      ),
    );
    await t.pumpAndSettle();
    return d;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.pump();
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'narrow chat manages queue and keeps independent composer draft',
    (t) async {
      final d = await chat(t);
      await t.enterText(find.byType(TextField), '第一条');
      await tap(t, find.byTooltip('加入队列'));
      expect(d.queued['ios']!.single.text, '第一条');
      await t.enterText(find.byType(TextField), '草稿');
      await tap(t, find.byKey(const ValueKey('show-queue')));
      await tap(t, find.text('编辑'));
      await t.enterText(find.byKey(const ValueKey('edit-queued')), '编辑后');
      await tap(t, find.text('保存修改'));
      expect(d.queued['ios']!.single.text, '编辑后');
      await tap(t, find.text('插队').last);
      expect(d.queued['ios']!.single.steering, true);
      expect(find.byKey(const ValueKey('show-queue')), findsNothing);
      await tap(t, find.text('本轮插队 · 等待下一步'));
      await tap(t, find.text('撤回'));
      await tap(t, find.text('撤回').last);
      expect(d.queued['ios'], isEmpty);
      expect(d.drafts['ios'], '草稿');
      await tap(t, find.byKey(const ValueKey('steer-now')));
      expect(d.queued['ios']!.single.steering, true);
      expect(d.queued['ios']!.single.text, '草稿');
      expect(find.byKey(const ValueKey('show-queue')), findsNothing);
      expect(find.text('本轮插队 · 等待下一步'), findsOneWidget);
      expect(find.text('草稿'), findsOneWidget);
      await t.enterText(find.byType(TextField), '下一条');
      await tap(t, find.byTooltip('加入队列'));
      expect(find.text('排队 · 1'), findsOneWidget);
      expect(find.text('本轮插队 · 等待下一步'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('edits do not overwrite newer changes from a second device', (
    t,
  ) async {
    final d = await chat(t);
    await d.send('ios', '之前', 'dsh', existing: true);
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('show-queue')));
    await tap(t, find.text('编辑'));
    await t.enterText(find.byKey(const ValueKey('edit-queued')), '手机草稿');
    await d.updateQueued(
      'ios',
      d.queued['ios']!.single,
      QueueAction.edit,
      text: '电脑改写',
    );
    await t.pumpAndSettle();
    await tap(t, find.text('保存修改'));
    expect(find.textContaining('其他设备更新'), findsOneWidget);
    expect(find.text('手机草稿'), findsOneWidget);
    expect(d.queued['ios']!.single.text, '电脑改写');
  });
  testWidgets('in-chat handoff and gated features on standalone sessions', (
    t,
  ) async {
    final d = await chat(t, id: 'week');
    await d.switchAgent('week', 'dsh');
    await t.pumpAndSettle();
    expect(find.byType(AgentTransition), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await chat(t, id: 'codex:example');
    expect(find.byKey(const ValueKey('steer-now')), findsNothing);
    expect(find.byType(QueueStrip), findsNothing);
  });
}
