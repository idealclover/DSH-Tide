import 'dart:async';
import 'dart:convert';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/desk.dart';

Map<String, Object> record(int done, int read, {bool manual = false}) => {
  'sessionId': 'a',
  'completedTurn': done,
  'readTurn': read,
  'manualUnread': manual,
};
Map<String, Object> routing(String id) => {
  'values': {
    'federatedHarness': {
      'selected': {'harness': id},
      'providers': [
        {'id': 'codex'},
        {'id': 'antigravity'},
      ],
    },
  },
};
void main() {
  test('show only the currently negotiated route', () {
    for (final pair in {
      'lan': '局域网直连',
      'p2p': 'P2P 直连',
      'turn': 'TURN 中继',
      'relay': 'Relay 中继',
      'unexpected': '识别中',
    }.entries) {
      final link = r.RemoteConnectionState(
        r.RemoteConnectionPhase.connected,
        hostId: 'h',
        transport: pair.key,
      );
      expect(connectionMode(link, online: true), pair.value);
      expect(connectionMode(link, online: false), '重连中');
    }
    expect(
      connectionMode(
        const r.RemoteConnectionState(
          r.RemoteConnectionPhase.reconnecting,
          hostId: 'h',
          transport: 'p2p',
        ),
        online: true,
      ),
      '重连中',
    );
  });

  test(
    'Together catalog is sanitized and mismatch prevents sending even with a success receipt',
    () async {
      final output = LaunchModel.external('codex', {
        'available': true,
        'models': [
          {'id': 'vendor/main', 'name': 'Main'},
          {'id': 'vendor/main'},
          {'id': '@native'},
          {'id': 'first second'},
          {'id': 'bad\ncommand'},
        ],
      });
      expect(output.single.name, 'Main');
      final calls = <String>[];
      final together = Together((name, args) async {
        calls.add(name);
        if (name == 'commands/execute') {
          expect(args['line'], '/harness codex vendor/main');
          return {
            'result': {'kind': 'success'},
          };
        }
        return routing('codex');
      });
      await expectLater(
        together.select('s', 'codex', model: 'bad model'),
        throwsA(isA<Issue>()),
      );
      expect(calls, isEmpty);
      await expectLater(
        together.select('s', 'codex', model: output.single.id),
        throwsA(isA<Issue>()),
      );
      expect(calls, [
        'session/projections',
        'commands/execute',
        'session/projections',
      ]);
    },
  );

  test(
    'native picker and router require a matching provider and model receipt',
    () async {
      final carrier = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(carrier);
      final desk = Desk('test', client: client);
      addTearDown(() async {
        desk.dispose();
        await client.close();
      });
      final choices = await desk.models('dsh');
      expect(choices.single.name, 'Main');
      await desk.configureNew('a', 'dsh', choices.single);
      expect(carrier.args['session/selectModel']!['request'], {
        'sessionId': 'a',
        'provider': 'p',
        'model': 'm',
      });
      carrier.confirm = false;
      await expectLater(
        desk.configureNew('a', 'dsh', choices.single),
        throwsA(isA<Issue>()),
      );
      await expectLater(
        desk.configureNew(
          'a',
          'dsh',
          const LaunchModel('dsh', 'other', 'Other', provider: 'p'),
        ),
        throwsA(isA<Issue>()),
      );
      expect(carrier.args.containsKey('session/prompt'), isFalse);
    },
  );

  test('classify ownership by Remote id, not title or current provider', () {
    final when = DateTime(2026);
    final first = Topic(
      'session-1',
      '同名',
      'Folder',
      when,
      agent: 'antigravity',
    );
    final native = Topic('acp:2', '同名', 'Folder', when);
    final other = Topic('session-3', '同名', 'Folder', when);
    expect(first.engine, 'antigravity');
    expect(native.engine, 'antigravity');
    expect(foldedCopies([first, native, other]), isEmpty);
    expect(other.engine, unresolved);
    expect(foldedCopies([native]), isEmpty);
    final linked = Topic(
      'dsh-id',
      '同名',
      'Folder',
      when,
      agent: 'antigravity',
      tags: {bindingTag('antigravity', '2'), bindingTag('codex', '3')},
    );
    final separate = Topic('codex:2', '同名', 'Folder', when);
    final codex = Topic('codex:3', '不同标题', 'Folder', when);
    expect(foldedCopies([linked, native, separate, codex, other]), {
      'acp:2',
      'codex:3',
    });
    expect(
      foldedCopies([separate, Topic('s', '同名', 'Folder', when, tags: {})]),
      isEmpty,
    );
    expect(readTags(['wrong']), isNull);
    expect(nativeAgent('codex:xyz'), 'codex');
    expect(nativeAgent('cli:foo'), isNull);
    expect(nativeAgent('session-1'), isNull);
  });
  test(
    'Remote allows the DSH 0.3 and Together calls locally; host still authorizes them',
    () {
      expect(
        r.harnessRemoteAllowlist,
        containsAll([
          'sessionStatus/follow',
          'sessionStatus/mark',
          'commands/execute',
          'session/projections',
        ]),
      );
      expect(
        r.harnessRemoteAllowlist,
        isNot(contains('federatedHarnessModels/selectHarness')),
      );
      final scan = r.parsePairingScan(
        'https://example.org/pair#v1.${base64Url.encode(List.filled(32, 1)).replaceAll("=", "")}',
      );
      expect(scan.origin.origin, 'https://example.org');
      expect(
        () => r.parsePairingScan('https://example.org/pair?token=foo'),
        throwsA(isA<r.PairingException>()),
      );
    },
  );
  test(
    'no writes on stale generation; visible cursor cannot swallow later completion',
    () {
      final feed = ReadFeed();
      expect(() => feed.payload('a', 'read'), throwsA(isA<Issue>()));
      feed.accept({
        'type': 'baseline',
        'items': [record(3, 2)],
      });
      feed.accept({'type': 'changed', 'state': record(4, 2)});
      expect(feed.payload('a', 'acknowledge', visibleTurn: 3), {
        'sessionId': 'a',
        'action': {'type': 'acknowledge', 'throughTurn': 3},
      });
      expect(feed.records['a']!.unread, isTrue);
      feed.accept({'type': 'changed', 'state': record(4, 4, manual: true)});
      expect(feed.records['a']!.unread, isTrue);
      feed.ready = false;
      expect(() => feed.payload('a', 'unread'), throwsA(isA<Issue>()));
      feed.accept({'type': 'baseline', 'items': []});
      expect(feed.records, isEmpty);
    },
  );
  test('agy uses antigravity and read-back is authoritative', () async {
    final calls = <String>[];
    final together = Together((name, args) async {
      calls.add(name);
      if (name == 'commands/execute') {
        expect(args, {
          'agentId': 's',
          'line': '/harness antigravity',
          'submittedAttachments': [],
        });
        return {
          'result': {'kind': 'success'},
        };
      }
      return routing('codex');
    });
    expect((await together.read('s'))!.available, contains('antigravity'));
    await expectLater(
      together.select('s', 'antigravity'),
      throwsA(isA<Issue>()),
    );
    expect(calls.last, 'session/projections');
  });
  test(
    'multiplexed DSH client: workspace, Todo, read writes, route change and prompt',
    () async {
      final transport = FixtureCarrier();
      final client = await r.DshClient.connectCarrier(transport);
      final desk = Desk('test', client: client)..start();
      addTearDown(() async {
        desk.dispose();
        await client.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(desk.canRead, isTrue);
      expect(desk.state('a').unread, isTrue);
      expect(desk.topics.single.folder, '我的项目');
      expect(desk.tasks, isEmpty);
      expect(desk.topics.single.todos.single.content, '校对');
      await desk.mark('a', 'read', through: 3);
      expect(transport.args['sessionStatus/mark'], {
        'sessionId': 'a',
        'action': {'type': 'read', 'throughTurn': 3},
      });
      expect(desk.state('a').unread, isTrue);
      transport.link.push('sessionStatus/follow', {
        'type': 'changed',
        'state': record(3, 3),
      });
      await Future<void>.delayed(Duration.zero);
      expect(desk.state('a').unread, isFalse);
      expect(await desk.create('work'), 'a');
      await desk.switchAgent('a', 'codex');
      expect(
        desk.availableAgents,
        ['dsh', 'codex'],
        reason: 'session metadata must not re-enable an undetected CLI',
      );
      transport.agent = 'antigravity';
      await expectLater(
        desk.send('a', 'hello', 'codex'),
        throwsA(isA<Issue>()),
      );
      expect(transport.args.containsKey('session/prompt'), isFalse);
      await desk.send('a', 'hello', 'antigravity');
      expect((transport.args['session/prompt']!['request'] as Map)['content'], [
        {'type': 'text', 'text': 'hello'},
      ]);
      transport.link.push(r'$events', {
        'type': 'waterfall',
        'event': 'approval/request',
        'agentId': 'a',
        'eventId': 'ask',
        'request': {'toolName': 'read'},
      });
      await Future<void>.delayed(Duration.zero);
      final approval = desk.requests.single.request!;
      transport.link.push(r'$events', {'type': 'cancel', 'eventId': 'ask'});
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        desk.respond(approval, grant: true),
        throwsA(isA<Issue>()),
      );
      expect(transport.args.containsKey(r'$events/result'), isFalse);
      client.mux.reconnect();
      await client.mux.ready(timeout: const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(desk.state('a').unread, isTrue);
      expect(desk.canRead, isTrue);
    },
  );
  testWidgets(
    'scrolling the actual Home list prefetches exactly one more server page',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final carrier = HistoryCarrier(total: 10000);
      final client = await r.DshClient.connectCarrier(carrier);
      final desk = Desk('sample', client: client)..start();
      await tester.pumpWidget(TideApp(start: Home(desk: desk)));
      await tester.pumpAndSettle();
      expect(desk.topics, hasLength(30));
      expect(find.text('会话 28'), findsNothing);
      expect(carrier.reads, 1);
      for (var i = 0; i < 8 && carrier.reads == 1; i++) {
        await tester.drag(
          find.byKey(const ValueKey('session-scroll')),
          const Offset(0, -360),
        );
        await tester.pumpAndSettle();
      }
      expect(carrier.reads, 2);
      expect(desk.topics, hasLength(60));
      expect(desk.topics.map((e) => e.id).toSet(), hasLength(60));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      desk.dispose();
      await client.close();
    },
  );

  test('a host without Together can send as DeepSeek Harness', () async {
    final carrier = HistoryCarrier(total: 1);
    final client = await r.DshClient.connectCarrier(carrier);
    final d = Desk('test', client: client)..start();
    addTearDown(() async {
      d.dispose();
      await client.close();
    });
    await settle(d);
    expect(d.togetherReady, isFalse);
    expect(d.topics.single.engine, 'dsh');
    expect(await d.readAgent('item-0'), 'dsh');
    await d.send('item-0', '继续', 'dsh');
    expect(carrier.args.containsKey('session/prompt'), isTrue);
    expect(carrier.args.containsKey('commands/execute'), isFalse);
  });
  test(
    '10k sessions load only one page and coalesce scroll requests',
    () async {
      final carrier = HistoryCarrier(total: 10000);
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client)..start();
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      await settle(d);
      expect(d.topics, hasLength(30));
      expect(d.hasMore, true);
      expect(carrier.reads, 1);
      await Future.wait([d.loadMore(), d.loadMore(), d.loadMore()]);
      expect(d.topics, hasLength(60));
      expect(carrier.reads, 2);
      expect(carrier.args.containsKey('session/list'), false);
      expect(carrier.args.containsKey('session/projections'), false);
      expect(carrier.link.ids.containsKey('session/follow'), false);
      carrier.failNext = true;
      await d.loadMore();
      expect(d.moreProblem, isNotNull);
      expect(d.topics, hasLength(60));
      await d.loadMore();
      expect(d.moreProblem, isNull);
      expect(d.topics, hasLength(90));
      final pending = d.loadMore();
      d.applyFilters(query: 'item-9876', tab: 'all');
      await pending;
      await settle(d);
      expect(d.topics.single.id, 'item-9876');
      expect(d.hasMore, false);
    },
  );
}

class FixtureCarrier extends r.DshCarrier {
  final args = <String, Map<String, Object?>>{};
  String agent = 'dsh';
  bool confirm = true;
  late TestLink link;
  @override
  String get kind => 'test';
  @override
  r.DshTracer? get tracer => null;
  @override
  Future<r.DshMuxLink> openLink(r.MuxOptions options) async =>
      link = TestLink();
  @override
  Future<void> close() async {}
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    args[endpoint] = params;
    if (endpoint == 'commands/execute') {
      agent = (params['line'] as String).split(' ').last;
    }
    return r.RpcOk(switch (endpoint) {
      'tideMobile/page' => {
        'next': null,
        'unreadCount': 1,
        'engines': ['dsh'],
        'providers': ['codex'],
        'items': [
          {
            'sessionId': 'a',
            'engine': 'dsh',
            'projections': {
              'values': {
                'title': 'Test',
                'todos': [
                  {'content': '校对', 'status': 'pending'},
                ],
              },
            },
          },
        ],
      },
      'models/catalog' || 'session/modelCatalog' => {
        'groups': [
          {
            'id': 'p',
            'name': 'Vendor',
            'models': [
              {'id': 'm', 'name': 'Main'},
            ],
          },
          {
            'id': 'unavailable',
            'models': [
              {'id': 'other'},
            ],
          },
        ],
        'routableProviders': ['p'],
      },
      'session/selectModel' => {
        'selected': {'provider': confirm ? 'p' : 'other', 'model': 'm'},
      },
      'session/create' => {'sessionId': 'a'},
      'session/projections' => routing(agent),
      'commands/execute' => {
        'result': {'kind': 'success'},
      },
      _ => null,
    });
  }
}

class TestLink extends r.DshMuxLink {
  late r.DshMuxFrameHandler frame;
  final ids = <String, String>{};
  @override
  void start({
    required r.DshMuxFrameHandler onFrame,
    required r.DshMuxLossHandler onLost,
  }) {
    frame = onFrame;
  }

  void push(String endpoint, Object value) =>
      frame({'type': 'item', 'streamId': ids[endpoint], 'value': value});
  @override
  void open(String streamId, String endpoint, Map<String, Object?> payload) {
    ids[endpoint] = streamId;
    scheduleMicrotask(() {
      if (endpoint == r'$events') {
        push(endpoint, {'type': 'ready', 'clientId': 'phone'});
      }
      if (endpoint == 'sessionStatus/follow') {
        push(endpoint, {
          'type': 'baseline',
          'items': [record(3, 2)],
        });
      }
      if (endpoint == 'workspace/follow') {
        push(endpoint, {
          'type': 'baseline',
          'value': {
            'items': [
              {
                'workspaceId': 'work',
                'title': '我的项目',
                'sessionIds': ['a'],
              },
            ],
            'archivedSessionIds': ['archived'],
          },
        });
      }
    });
  }

  @override
  void sendItem(String streamId, Object? value) {}
  @override
  void endUplink(String streamId) {}
  @override
  void cancel(String streamId) {}
  @override
  Future<void> close(int code, String reason) async {}
}

Future<void> settle(Desk d) async {
  for (int i = 0; i < 150 && (d.loading || d.filtering); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(d.loading || d.filtering, isFalse);
}

class HistoryCarrier extends FixtureCarrier {
  HistoryCarrier({required this.total});
  final int total;
  int reads = 0;
  bool failNext = false;
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'tideMobile/page') {
      reads++;
      final request = params['request'] as Map;
      final cursor = request['cursor'] as Map?;
      final start = cursor == null
          ? 0
          : 1 + 1786000000000 - (cursor['at'] as int);
      final query = request['query'] as String;
      final end = (start + 30).clamp(0, total);
      await Future<void>.delayed(const Duration(milliseconds: 8));
      if (failNext) {
        failNext = false;
        throw const r.DshCarrierLostException('offline');
      }
      final indices = query.isNotEmpty
          ? [int.parse(query.split('-').last)]
          : [for (int i = start; i < end; i++) i];
      return r.RpcOk({
        'engines': ['dsh', 'antigravity'],
        'unreadCount': 0,
        'providers': null,
        'next': end == total || query.isNotEmpty
            ? null
            : {'at': 1786000000000 - end + 1, 'id': 'item-${end - 1}'},
        'items': [
          for (final i in indices)
            {
              'sessionId': 'item-$i',
              'updatedAt': 1786000000000 - i,
              'engine': i == 24 ? 'antigravity' : 'dsh',
              'projections': {
                'values': {'title': '会话 $i'},
              },
            },
        ],
      });
    }
    if (endpoint == 'session/projections') {
      args[endpoint] = params;
      return const r.RpcOk({'values': <String, dynamic>{}});
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}
