import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/chat_preview.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/style.dart';
import 'package:dsh_tide/session_search.dart';
import 'package:dsh_tide/search_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier, TestLink, routing;
import 'session_flow_test.dart' show message;
import 'support/fake_remote.dart' show followSnapshot, logRecord;

typedef Row = Map<String, Object?>;
Row _user(int seq, String text) =>
    logRecord(seq, 'user/message', message('msg-$seq', text));
Row _end(int seq) => logRecord(seq, 'turn/end', {
  'turn': 3,
  'reason': {'kind': 'completed'},
});
Row _tool(int seq) => logRecord(seq, 'tool/call', {
  'callId': 't$seq',
  'name': 'read_file',
  'arguments': '{}',
});

class _Link extends TestLink {
  final follows = <Map>[];
  @override
  void open(String streamId, String endpoint, Row payload) {
    if (endpoint == 'session/follow') {
      follows.add((payload['args'] as Map)['request'] as Map);
    }
    super.open(streamId, endpoint, payload);
  }

  void snapshot(List<Row> rows, {String engine = 'dsh', bool more = false}) {
    final cursor = rows.isEmpty
        ? -1
        : (rows.last['event'] as Map)['seq'] as int;
    push('session/follow', {
      ...followSnapshot('a', cursor: cursor, records: rows),
      'hasMore': more,
      'projections': {'asOfSeq': cursor, ...routing(engine)},
    });
  }
}

class _Host extends FixtureCarrier {
  final pages = <Map>[];
  final calls = <String>[];
  List<Row> tail = [_user(1, '最近的正文'), _end(2)];
  List<Row> older = [];
  bool get hasEarlier => older.isNotEmpty;
  bool fail = false;
  String? version = '0.3.0-rc.4';
  Completer<void>? wait;
  @override
  String? get hostVersion => version;
  _Link get stream => link as _Link;
  @override
  Future<r.DshMuxLink> openLink(r.MuxOptions options) async => link = _Link();

  @override
  Future<r.RpcResult> call(
    String endpoint,
    Row params, {
    Duration? timeout,
  }) async {
    calls.add(endpoint);
    if (endpoint == 'session/page') {
      final query = params['request'] as Map;
      pages.add(query);
      await wait?.future;
      if (fail) throw const r.DshTransportException('preview failed');
      final before = query.containsKey('beforeSeq');
      return r.RpcOk({
        'records': before ? older : tail,
        'cursor': 2,
        'hasMore': !before && hasEarlier,
      });
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

r.RemoteConnectionState _link(String transport) => r.RemoteConnectionState(
  r.RemoteConnectionPhase.connected,
  hostId: 'h',
  transport: transport,
);

Future<Desk> _desk(
  WidgetTester t,
  _Host host, {
  String transport = 'relay',
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 844);
  addTearDown(t.view.reset);
  final client = await r.DshClient.connectCarrier(host);
  final d = Desk('test', client: client)..start();
  await t.pump(const Duration(milliseconds: 100));
  d.link = _link(transport);
  return d;
}

Future<void> _open(WidgetTester t, Desk d) async {
  await t.pumpWidget(
    TideApp(
      start: Chat(desk: d, initial: 'a'),
    ),
  );
  await t.pump();
  await t.pump();
}

Future<void> _close(WidgetTester t, Desk d) async {
  await t.pumpWidget(const SizedBox());
  d.dispose();
  await d.client!.close();
  await t.pump(const Duration(seconds: 1));
}

// A paged Remote connection. Keep sequence numbers deterministic, including
// tool rows, so every request must continue from the oldest loaded event.
class _PagedHost extends _Host {
  _PagedHost({this.count = 420, this.tools = false}) {
    tail = rows(count - 11, count);
  }
  final int count;
  final bool tools;
  @override
  bool get hasEarlier => count > 12;
  final boundaries = <int>[];
  Completer<void>? pausedPage;
  bool rejectNext = false, stuck = false;
  int active = 0, parallel = 0;
  List<Row> rows(int start, int end) => [
    for (int i = start; i <= end; i++)
      if (tools && i % 100 != 0) _tool(i) else _user(i, '历史第$i条'),
  ];
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Row params, {
    Duration? timeout,
  }) async {
    if (endpoint != 'session/page' ||
        !(params['request'] as Map).containsKey('beforeSeq')) {
      return super.call(endpoint, params, timeout: timeout);
    }
    final q = params['request'] as Map;
    final before = q['beforeSeq'] as int;
    boundaries.add(before);
    active++;
    if (active > parallel) parallel = active;
    try {
      await pausedPage?.future;
      if (rejectNext) {
        rejectNext = false;
        throw const r.DshTransportException('earlier page unavailable');
      }
      final start = (before - (q['maxMessages'] as int)).clamp(1, before);
      return r.RpcOk({
        'records': stuck ? [_user(before, '重叠消息')] : rows(start, before - 1),
        'cursor': count,
        'hasMore': start > 1,
      });
    } finally {
      active--;
    }
  }
}

void main() {
  testWidgets(
    'search loads one older page on demand and keeps the excerpt stable on new events',
    (t) async {
      final host = _PagedHost();
      final d = await _desk(t, host, transport: 'p2p');
      final hit = SessionHit.parse({
        'sessionId': 'a',
        'field': 'prompt',
        'snippet': '历史第187条',
      }, '187');
      await t.pumpWidget(
        TideApp(
          start: Chat(desk: d, initial: 'a', searchHit: hit),
        ),
      );
      await t.pump();
      await t.pump();
      host.stream.snapshot(host.rows(380, 420), more: true);
      await t.pumpAndSettle();
      expect(host.boundaries, isEmpty);
      expect(find.byType(HitContext), findsNothing);
      await t.tap(find.text('向前查找'));
      await t.pumpAndSettle();
      expect(host.boundaries, [380]);
      expect(find.byType(HitContext), findsOneWidget);
      final original = find.descendant(
        of: find.byType(HitContext),
        matching: find.text('历史第187条'),
      );
      expect(original.hitTestable(), findsOneWidget);
      final y = t.getTopLeft(original).dy;
      host.stream.push('session/follow', _user(421, '后来更新的消息'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(original).dy, closeTo(y, 1));
      await t.tap(find.text('有新消息'));
      await t.pumpAndSettle();
      expect(find.byType(HitContext), findsNothing);
      expect(find.text('后来更新的消息'), findsOneWidget);
      await _close(t, d);
    },
  );

  testWidgets(
    'a slow tool-only preview and the primary follow share one older call',
    (t) async {
      final host = _PagedHost(count: 13)..pausedPage = Completer<void>();
      host.tail = [for (int i = 2; i <= 13; i++) _tool(i)];
      final d = await _desk(t, host);
      await _open(t, d);
      expect(host.boundaries, [2]);
      await t.pump(const Duration(milliseconds: 405));
      expect(host.stream.follows, hasLength(1));
      host.stream.snapshot(host.tail, more: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(host.boundaries, [2]);
      host.pausedPage!.complete();
      await t.pumpAndSettle();
      expect(find.text('历史第1条'), findsOneWidget);
      expect(host.parallel, 1);
      await _close(t, d);
    },
  );

  testWidgets(
    'opening direct has no speculative page far from history and a drag preloads once',
    (t) async {
      final host = _PagedHost();
      final d = await _desk(t, host, transport: 'p2p');
      await _open(t, d);
      host.stream.snapshot(host.rows(380, 420), more: true);
      await t.pumpAndSettle();
      expect(host.pages, isEmpty);
      expect(host.boundaries, isEmpty);
      final list = find.byType(ListView).first;
      final scroll = t.widget<ListView>(list).controller!;
      final offset =
          scroll.position.maxScrollExtent -
          scroll.position.viewportDimension * 1.4;
      scroll.jumpTo(offset);
      await t.pumpAndSettle();
      expect(host.boundaries, isEmpty);
      await t.drag(list, const Offset(0, 330));
      await t.pumpAndSettle();
      expect(host.boundaries, [380]);
      await _close(t, d);
    },
  );

  testWidgets(
    'do not read ahead in the background; resume once the chat is visible',
    (t) async {
      final host = _PagedHost();
      final d = await _desk(t, host);
      await _open(t, d);
      t.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      host.stream.snapshot(host.tail, more: true);
      await t.pumpAndSettle();
      expect(host.boundaries, isEmpty);
      t.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(host.boundaries, [409]);
      await _close(t, d);
    },
  );

  testWidgets(
    'a new connection discards the previous pending history including its late error',
    (t) async {
      final host = _PagedHost(count: 100)..pausedPage = Completer<void>();
      final d = await _desk(t, host);
      await _open(t, d);
      host.stream.snapshot(host.tail, more: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(host.active, 1);
      d.online = false;
      d.emit();
      await t.pump();
      d.online = true;
      d.connectionEpoch++;
      d.emit();
      await t.pump();
      host.stream.snapshot([_user(110, '新的快照')]);
      await t.pumpAndSettle();
      host.pausedPage!.completeError(
        const r.DshTransportException('old generation'),
      );
      await t.pumpAndSettle();
      expect(find.text('新的快照'), findsOneWidget);
      expect(find.text('重试加载更早的消息'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await _close(t, d);
    },
  );

  testWidgets(
    'Relay paints the tail first, then fills history and prefetches near the edge',
    (t) async {
      final host = _PagedHost()..pausedPage = Completer<void>();
      final d = await _desk(t, host);
      await _open(t, d);
      expect(find.text('历史第420条'), findsOneWidget);
      expect(host.boundaries, isEmpty);
      host.stream.snapshot([...host.tail, _end(421)], more: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(host.boundaries, [409]);
      expect(find.text('历史第420条'), findsOneWidget);
      expect(host.calls, contains('sessionStatus/mark'));
      host.pausedPage!.complete();
      await t.pumpAndSettle();
      expect(host.boundaries, hasLength(1));
      final scroll = t
          .widget<ListView>(find.byType(ListView).first)
          .controller!;
      expect(scroll.position.maxScrollExtent, greaterThan(3000));
      expect(scroll.offset, 0);
      host.pausedPage = Completer<void>();
      scroll.jumpTo(scroll.position.maxScrollExtent - 200);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(host.boundaries, hasLength(2));
      final boundary = host.boundaries.last;
      final target = [
        for (int i = boundary; i < boundary + 15; i++) find.text('历史第$i条'),
      ].firstWhere((f) => f.hitTestable().evaluate().isNotEmpty);
      final y = t.getTopLeft(target).dy;
      final offset = scroll.offset;
      host.stream.push('session/follow', _user(422, '电脑又回复了'));
      await t.pump();
      expect(host.parallel, 1);
      host.pausedPage!.complete();
      await t.pumpAndSettle();
      expect(host.boundaries, hasLength(2));
      expect(t.getTopLeft(target).dy, closeTo(y, 1));
      expect(scroll.offset, closeTo(offset, 1));
      expect(find.byKey(const ValueKey('new-below')), findsOneWidget);
      for (int n = 0; n < 6; n++) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await t.pumpAndSettle();
        if (find.text('历史第1条').evaluate().isNotEmpty) break;
      }
      expect(find.text('历史第1条'), findsOneWidget);
      expect(host.boundaries, [409, 289, 169, 49]);
      expect(find.text('加载更早的消息'), findsNothing);
      expect(host.parallel, 1);
      await t.tap(find.byKey(const ValueKey('new-below')));
      await t.pumpAndSettle();
      expect(find.text('电脑又回复了'), findsOneWidget);
      await _close(t, d);
    },
  );

  testWidgets(
    'a short or tool-heavy window fills only a bounded number of pages at rest',
    (t) async {
      final host = _PagedHost(count: 2000, tools: true);
      final d = await _desk(t, host);
      await _open(t, d);
      host.stream.snapshot(host.tail, more: true);
      await t.pumpAndSettle();
      expect(host.boundaries.length, inInclusiveRange(2, 3));
      final n = host.boundaries.length;
      expect(host.parallel, 1);
      await t.pump(const Duration(seconds: 10));
      expect(host.boundaries, hasLength(n));
      expect(find.text('历史第2000条'), findsOneWidget);
      await _close(t, d);
    },
  );

  testWidgets(
    'a failed or non-advancing page stops until a retry without covering the composer',
    (t) async {
      final host = _PagedHost(count: 13)..rejectNext = true;
      final d = await _desk(t, host);
      await _open(t, d);
      host.stream.snapshot(host.tail, more: true);
      await t.pumpAndSettle();
      final retry = find.text('重试加载更早的消息');
      expect(find.byType(SnackBar), findsNothing);
      final scroll = t
          .widget<ListView>(find.byType(ListView).first)
          .controller!;
      await t.enterText(find.byType(TextField), '保留草稿');
      await t.pumpAndSettle();
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(host.boundaries, hasLength(1));
      expect(retry.hitTestable(), findsOneWidget);
      host.stuck = true;
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(host.boundaries, hasLength(2));
      expect(find.text('重叠消息'), findsNothing);
      expect(retry, findsOneWidget);
      host.stuck = false;
      await t.tap(retry);
      await t.pumpAndSettle();
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('历史第1条'), findsOneWidget);
      expect(find.text('保留草稿'), findsOneWidget);
      expect(retry, findsNothing);
      await _close(t, d);
    },
  );

  testWidgets(
    'an earlier page resolving after exit cannot fetch the next or mark read',
    (t) async {
      final host = _PagedHost(tools: true, count: 200)
        ..pausedPage = Completer<void>();
      final d = await _desk(t, host);
      await _open(t, d);
      host.stream.snapshot(host.tail, more: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(host.boundaries, hasLength(1));
      await t.pumpWidget(const SizedBox());
      final calls = host.calls.length;
      host.pausedPage!.complete();
      await t.pump(const Duration(seconds: 2));
      expect(host.boundaries, hasLength(1));
      expect(host.calls.length, calls);
      await _close(t, d);
    },
  );

  testWidgets('a visible hint adapts when the keyboard opens in landscape', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(780, 360);
    addTearDown(t.view.reset);
    final d = SampleDesk();
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: 'ios'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('选择模型')));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 215);
    await t.pumpAndSettle();
    final hint = find.text('请等本轮结束后再切换。');
    expect(t.getRect(hint).top, greaterThanOrEqualTo(0));
    expect(
      t.getRect(hint).bottom,
      lessThan(t.getRect(find.byType(TextField)).top),
    );
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
    d.dispose();
  });

  testWidgets('split view shows one hint on the detail side only', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(840, 744);
    addTearDown(t.view.reset);
    final d = SampleDesk()..splitPreferred = true;
    await t.pumpWidget(TideApp(start: Home(desk: d)));
    await t.pumpAndSettle();
    final row = find.text('检查深色模式下的对比度').hitTestable().last;
    await t.ensureVisible(row);
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('选择模型')).hitTestable().last);
    await t.pumpAndSettle();
    final hint = find.text('请等本轮结束后再切换。');
    expect(hint, findsOneWidget);
    expect(
      t.getRect(hint).left,
      greaterThan(t.getRect(find.byKey(const ValueKey('list-pane'))).right),
    );
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
    d.dispose();
  });

  testWidgets('no visible or late preview after access is withdrawn', (
    t,
  ) async {
    for (final slow in [false, true]) {
      final host = _Host();
      if (slow) host.wait = Completer<void>();
      final d = await _desk(t, host);
      await _open(t, d);
      expect(find.text('最近的正文'), slow ? findsNothing : findsOneWidget);
      d.needsAccess = true;
      d.emit();
      host.wait?.complete();
      await t.pump();
      await t.pump();
      expect(find.text('最近的正文'), findsNothing);
      expect(host.calls, isNot(contains('sessionStatus/mark')));
      await _close(t, d);
    }
  });

  testWidgets('one acknowledgement clears repeated composer hints', (t) async {
    final d = SampleDesk();
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: 'ios'),
      ),
    );
    await t.pumpAndSettle();
    final ctx = t.element(find.byKey(const ValueKey('选择模型')));
    ctx.tell('上一条');
    await t.pump(const Duration(milliseconds: 80));
    ctx.tell('最新一条');
    await t.pumpAndSettle();
    expect(find.text('上一条'), findsNothing);
    expect(find.text('最新一条'), findsOneWidget);
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
    d.dispose();
  });

  testWidgets(
    'Relay shows a small page without waiting on projections, activation and state arrive once',
    (t) async {
      final host = _Host();
      final d = await _desk(t, host);
      await _open(t, d);
      expect(find.text('最近的正文'), findsOneWidget);
      expect(host.pages.single, {
        'address': {'kind': 'session', 'sessionId': 'a'},
        'maxMessages': 12,
      });
      expect(host.stream.follows.single, containsPair('activate', true));
      expect(host.stream.follows.single, containsPair('maxMessages', 12));
      expect(find.textContaining('正在获取最近'), findsNothing);
      await t.enterText(find.byType(TextField), '下一条');
      await t.pump();
      await t.tap(find.byTooltip('发送'));
      await t.pump(const Duration(milliseconds: 350));
      expect(host.calls, isNot(contains('session/prompt')));
      expect(host.calls, isNot(contains('sessionStatus/mark')));
      expect(host.calls, isNot(contains('session/projections')));
      host.stream.snapshot(host.tail);
      await t.pumpAndSettle();
      expect(find.text('最近的正文'), findsOneWidget);
      expect(find.text('下一条'), findsOneWidget);
      expect(host.stream.follows, hasLength(1));
      expect(host.calls, isNot(contains('session/projections')));
      expect(host.calls.where((e) => e == 'sessionStatus/mark'), hasLength(1));
      await t.tap(find.byTooltip('发送'));
      await t.pumpAndSettle();
      expect(host.calls.where((e) => e == 'session/prompt'), hasLength(1));
      expect(host.calls.where((e) => e == 'session/projections'), hasLength(1));
      await _close(t, d);
    },
  );

  testWidgets(
    'a warm reopen renders committed messages immediately, never uses old model for sending',
    (t) async {
      final host = _Host();
      final d = await _desk(t, host, transport: 'p2p');
      await _open(t, d);
      expect(host.pages, isEmpty);
      expect(host.stream.follows.single['maxMessages'], 240);
      host.stream.snapshot(host.tail, engine: 'codex');
      await t.pumpAndSettle();
      expect(d.selected['a'], 'codex');
      await t.pumpWidget(const SizedBox());
      await t.pump();
      d.link = _link('relay');
      await _open(t, d);
      expect(find.text('最近的正文'), findsOneWidget);
      expect(find.textContaining('正在获取最近'), findsNothing);
      expect(host.pages, isEmpty);
      host.stream.snapshot([_user(3, '电脑上的新内容'), _end(4)]);
      await t.pumpAndSettle();
      expect(d.selected['a'], 'dsh');
      expect(find.text('最近的正文'), findsNothing);
      expect(find.text('电脑上的新内容'), findsOneWidget);
      expect(host.stream.follows, hasLength(2));
      expect(host.calls, isNot(contains('session/projections')));
      await _close(t, d);
    },
  );

  testWidgets(
    'a stalled page cannot hold follow or overwrite a newer snapshot',
    (t) async {
      final host = _Host()..wait = Completer<void>();
      final d = await _desk(t, host);
      await _open(t, d);
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('正在获取最近'), findsNothing);
      await t.pump(const Duration(milliseconds: 200));
      expect(host.stream.follows, hasLength(1));
      host.stream.snapshot([_user(4, '实时正文'), _end(5)]);
      await t.pumpAndSettle();
      host.wait!.complete();
      await t.pumpAndSettle();
      expect(find.text('实时正文'), findsOneWidget);
      expect(find.text('最近的正文'), findsNothing);
      expect(host.stream.follows, hasLength(1));
      await _close(t, d);
    },
  );

  testWidgets(
    'page errors fall back to live follow with no error toast or projection request',
    (t) async {
      final host = _Host()..fail = true;
      final d = await _desk(t, host);
      await _open(t, d);
      expect(host.stream.follows, hasLength(1));
      host.stream.snapshot(host.tail);
      await t.pumpAndSettle();
      expect(find.text('最近的正文'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await _close(t, d);
    },
  );

  testWidgets(
    'a page of tools fetches older context and merges contiguous events exactly once',
    (t) async {
      final host = _Host()
        ..tail = [_tool(2)]
        ..older = [_user(1, '之前的问题')];
      final d = await _desk(t, host);
      await _open(t, d);
      expect(host.pages, hasLength(2));
      expect(host.pages.last, containsPair('beforeSeq', 2));
      expect(host.pages.last, containsPair('throughSeq', 2));
      expect(find.text('之前的问题'), findsOneWidget);
      host.stream.snapshot(host.tail, more: true);
      await t.pumpAndSettle();
      expect(find.text('之前的问题'), findsOneWidget);
      expect(host.pages, hasLength(2));
      expect(find.text('加载更早的消息'), findsNothing);
      await _close(t, d);
    },
  );

  testWidgets('abandoned opening sends no late subscription or read mark', (
    t,
  ) async {
    final host = _Host()..wait = Completer<void>();
    final d = await _desk(t, host);
    await _open(t, d);
    await t.pumpWidget(const SizedBox());
    host.wait!.complete();
    await t.pump(const Duration(seconds: 2));
    expect(host.stream.follows, isEmpty);
    expect(host.calls, isNot(contains('sessionStatus/mark')));
    await _close(t, d);
  });

  testWidgets(
    'live route label follows the workspace across upgrades and link loss',
    (t) async {
      final host = _Host();
      final d = await _desk(t, host);
      await _open(t, d);
      host.stream.snapshot(host.tail);
      await t.pumpAndSettle();
      final folder = find.text('我的项目');
      final route = find.byKey(const ValueKey('chat-connection'));
      expect(t.getRect(folder).right, lessThan(t.getRect(route).left));
      for (final mode in {
        'relay': 'Relay 中继',
        'lan': '局域网直连',
        'p2p': 'P2P 直连',
        'turn': 'TURN 中继',
      }.entries) {
        d.link = _link(mode.key);
        d.emit();
        await t.pump();
        expect(t.widget<Text>(route).data, mode.value);
      }
      d.online = false;
      d.emit();
      await t.pump();
      expect(t.widget<Text>(route).data, '重连中');
      await _close(t, d);
    },
  );

  testWidgets(
    'unknown release stays passive; primary watch with current projections still works',
    (t) async {
      final host = _Host()..version = null;
      final d = await _desk(t, host, transport: 'lan');
      await _open(t, d);
      expect(host.stream.follows.single.containsKey('activate'), isFalse);
      host.stream.snapshot(host.tail);
      await t.pumpAndSettle();
      expect(host.stream.follows, hasLength(1));
      expect(host.calls, isNot(contains('session/projections')));
      await _close(t, d);
    },
  );

  test(
    'bounded text previews are isolated, time-limited and do not retain tool or reasoning data',
    () {
      var now = DateTime(2026);
      final previews = RecentMessages(now: () => now);
      const row = r.AssistantChatItem(
        id: 'a',
        seq: 4,
        text: '可见',
        reasoning: '隐藏',
      );
      for (int i = 0; i < RecentMessages.capacity + 1; i++) {
        previews.remember('id$i', [row], {4: 'codex'});
      }
      expect(previews.read('id0'), isNull);
      expect(RecentMessages().read('id1'), isNull);
      final live = previews.read('id1')!;
      expect((live.rows.single as r.AssistantChatItem).reasoning, isEmpty);
      expect(live.senders[4], 'codex');
      previews.remember('huge', [
        r.AssistantChatItem(
          id: 'a',
          seq: 4,
          text: 'x' * (RecentMessages.textLimit + 1),
          reasoning: '',
        ),
      ], {});
      expect(previews.read('huge'), isNull);
      now = now.add(RecentMessages.lifetime);
      expect(previews.read('id1'), isNull);
    },
  );

  test('history hints never cross a gap, a reset, or a newer cursor', () {
    r.SessionSnapshotEvent snapshot(int seq, {bool resync = false}) =>
        r.SessionSnapshotEvent.fromJson('a', {
          ...followSnapshot('a', cursor: seq, records: [_user(seq, '权威内容')]),
          'hasMore': true,
        }, isResync: resync);
    final page = r.HistoryPage(snapshot(4).events, true);
    expect(earlierPreview(page, snapshot(7)), isNull);
    expect(earlierPreview(page, snapshot(3)), isNull);
    expect(earlierPreview(page, snapshot(5, resync: true)), isNull);
    expect(earlierPreview(page, snapshot(5))!.events.single.seq, 4);
  });

  testWidgets(
    'a blocking message can be acknowledged now, or disappears by itself',
    (t) async {
      final d = SampleDesk();
      await t.pumpWidget(
        TideApp(
          start: Chat(desk: d, initial: 'ios'),
        ),
      );
      await t.pumpAndSettle();
      final selector = find.byKey(const ValueKey('选择模型'));
      await t.tap(selector);
      await t.pumpAndSettle();
      final notice = find.text('请等本轮结束后再切换。');
      expect(notice, findsOneWidget);
      final editor = find.byKey(const ValueKey('compose-line'));
      expect(t.getRect(notice).bottom, lessThan(t.getRect(editor).top));
      expect(selector.hitTestable(), findsOneWidget);
      expect(find.byTooltip('添加附件').hitTestable(), findsOneWidget);
      await t.enterText(find.byType(TextField), '第一行\n第二行\n第三行');
      await t.pumpAndSettle();
      expect(t.getRect(notice).bottom, lessThan(t.getRect(editor).top));
      await t.tap(find.text('知道了'));
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await t.tap(selector);
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await t.pumpWidget(const SizedBox());
      d.dispose();
    },
  );
}
