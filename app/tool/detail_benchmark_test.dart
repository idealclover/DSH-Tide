// Opt-in first-content regression replay. A deterministic serialized link, not
// a prediction of internet latency. All entries are synthetic.
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../test/protocol_test.dart' show FixtureCarrier, TestLink, routing;
import '../test/session_flow_test.dart' show message;
import '../test/support/fake_remote.dart' show logRecord, followSnapshot;

typedef Json = Map<String, Object?>;

class _Wire extends FixtureCarrier {
  _Wire(this.t, this.speed, this.rtt);
  final WidgetTester t;
  final int speed, rtt;
  @override
  String get hostVersion => '0.3.0-rc.4';
  int follows = 0,
      pages = 0,
      separate = 0,
      transferred = 0,
      transmitted = 0,
      active = 0;
  int get now => t.binding.clock.now().millisecondsSinceEpoch;
  int free = 0;
  late final projection = {
    'asOfSeq': 500,
    'values': {
      'federatedHarness': {
        ...(routing('codex')['values'] as Map)['federatedHarness'] as Map,
        'answers': {
          for (int i = 0; i < 4007; i++)
            'past-response-${i.toString().padLeft(24, "0")}': {
              'harness': 'codex',
              'model': 'fixture-model',
              'effort': 'high',
            },
        },
      },
    },
  };
  Json page(int count, {int? before}) {
    final end = before == null ? 96 : before ~/ 5;
    final start = max(0, end - count);
    final events = <Json>[];
    for (int i = start; i < end; i++) {
      final seq = i * 5;
      final id = 'step-$i';
      events.addAll([
        logRecord(seq, 'step/start', {'turn': 3, 'step': i}),
        logRecord(seq + 1, 'tool/call', {
          'name': 'ls',
          'callId': id,
          'arguments': 'x' * 400,
        }),
        logRecord(seq + 2, 'tool/result', {
          'callId': id,
          'message': {
            'role': 'toolResult',
            'content': [
              {'type': 'text', 'text': 'v' * 450},
            ],
          },
        }),
        logRecord(seq + 3, 'step/end', {'turn': 3, 'step': i}),
        logRecord(
          seq + 4,
          'user/message',
          message(id, i == 95 ? '正文已出现' : 'row$i'),
        ),
      ]);
    }
    if (before == null) {
      events.add(
        logRecord(480, 'turn/end', {
          'turn': 3,
          'reason': {'kind': 'completed'},
        }),
      );
    }
    return {'cursor': 480, 'records': events, 'hasMore': start > 0};
  }

  void enqueue(Object body, void Function() deliver) {
    final bytes = utf8.encode(jsonEncode(body)).length;
    final ms = (1000 * bytes / speed).ceil();
    free = max(free, now + rtt) + ms;
    transmitted += bytes;
    Timer(Duration(milliseconds: free - now), () {
      transferred += bytes;
      deliver();
    });
  }

  @override
  Future<r.DshMuxLink> openLink(r.MuxOptions options) async =>
      link = _Stream(this);
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Json params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'sessionStatus/mark') active = now;
    if (endpoint == 'session/projections' || endpoint == 'session/page') {
      final c = Completer<r.RpcResult>();
      final arg = params['request'] as Map;
      final result = endpoint == 'session/page'
          ? page(
              min(arg['maxMessages'] as int, 96),
              before: arg['beforeSeq'] as int?,
            )
          : projection;
      if (endpoint == 'session/page') {
        pages++;
      } else {
        separate++;
      }
      enqueue(result, () => c.complete(r.RpcOk(result)));
      return c.future;
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

class _Stream extends TestLink {
  _Stream(this.wire);
  final _Wire wire;
  @override
  void open(String streamId, String endpoint, Json payload) {
    super.open(streamId, endpoint, payload);
    if (endpoint != 'session/follow') return;
    wire.follows++;
    final args = (payload['args'] as Map)['request'] as Map;
    final data = {
      'type': 'item',
      'streamId': streamId,
      'value': {
        ...followSnapshot('a'),
        ...wire.page(min(args['maxMessages'] as int, 96)),
        'projections': wire.projection,
      },
    };
    wire.enqueue(data, () => frame(data));
  }
}

void main() {
  for (final line in [
    ('relay', 256, 100),
    ('relay', 1024, 100),
    ('p2p', 10240, 30),
  ]) {
    testWidgets('Detail ${line.$1} ${line.$2} KiB/s', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final w = _Wire(t, line.$2 * 1024, line.$3);
      final c = await r.DshClient.connectCarrier(w);
      final d = Desk('fixture', client: c)..start();
      await t.pump(const Duration(milliseconds: 100));
      d.link = r.RemoteConnectionState(
        r.RemoteConnectionPhase.connected,
        transport: line.$1,
        hostId: 'test',
      );
      for (final pass in ['cold', 'warm']) {
        w.active = w.transmitted = w.transferred = w.separate = w.follows =
            w.pages = 0;
        final start = w.now;
        await t.pumpWidget(
          TideApp(
            start: Chat(desk: d, initial: 'a'),
          ),
        );
        int? first, received;
        for (int i = 0; i < 1450; i++) {
          if (first == null && find.text('正文已出现').evaluate().isNotEmpty) {
            first = w.now - start;
            received = w.transferred;
          }
          if (w.active != 0 && first != null && w.now >= w.free + 100) break;
          await t.pump(const Duration(milliseconds: 10));
        }
        expect(first, isNotNull);
        expect(w.active, greaterThan(0));
        final list = t.widget<ListView>(find.byType(ListView).first);
        final loaded = list.childrenDelegate.estimatedChildCount;
        expect(
          loaded,
          192,
          reason: '96 messages and 96 tool groups before scrolling',
        );

        debugPrint(
          'OBS mode=${line.$1} speed=${line.$2} pass=$pass visibleMs=$first received=$received syncAckMs=${w.active - start} total=${w.transmitted} follow=${w.follows} pages=${w.pages} rows=$loaded projections=${w.separate}',
        );
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds: 800));
      }
      d.dispose();
      await c.close();
      await t.pump(const Duration(seconds: 1));
    });
  }
}
