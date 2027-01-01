import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier, TestLink;
import 'support/fake_remote.dart' show followSnapshot;

class _Connection extends FixtureCarrier {
  int reads = 0, sends = 0, links = 0, failReads = 0;
  bool failSend = false;
  Completer<r.RpcResult>? pendingRead;
  Completer<void>? waitForReconnect;

  @override
  Future<r.DshMuxLink> openLink(r.MuxOptions options) async {
    if (++links > 1) await waitForReconnect?.future;
    return link = TestLink();
  }

  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'session/projections') {
      reads++;
      final pending = pendingRead;
      pendingRead = null;
      if (pending != null) return pending.future;
      if (reads <= failReads) {
        throw const r.DshTransportException('interrupted');
      }
    }
    if (endpoint == 'session/prompt') {
      sends++;
      if (failSend) {
        throw const r.DshTransportException(
          'lost ack',
          r.RemoteRpcException('RPC_TIMEOUT', 'timeout', isLocal: true),
        );
      }
    }
    return super.call(endpoint, params, timeout: timeout);
  }

  void snapshot() =>
      link.push('session/follow', followSnapshot('a', cursor: 10));
  void failWatch(String code) => link.frame({
    'type': 'error',
    'streamId': link.ids['session/follow'],
    'error': {'code': code, 'message': 'fixture'},
  });
}

void main() {
  test(
    'a late preflight cannot send a draft through a replacement connection',
    () async {
      final carrier = _Connection();
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client)..start();
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 75));
      final preflight = carrier.pendingRead = Completer<r.RpcResult>();
      d.drafts['a'] = '未发出';
      final old = client.mux.generation;
      final attempt = expectLater(
        d.send('a', '未发出', 'dsh', existing: true),
        throwsA(isA<UnsentPrompt>()),
      );
      client.mux.reconnect();
      await client.mux.ready(timeout: const Duration(seconds: 3));
      expect(client.mux.generation, isNot(same(old)));
      preflight.complete(const r.RpcOk({'asOfSeq': 1, 'values': {}}));
      await attempt;
      expect(carrier.sends, 0);
      expect(d.drafts['a'], '未发出');
    },
  );
  Future<Desk> showChat(WidgetTester t, _Connection carrier) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = await r.DshClient.connectCarrier(carrier);
    final d = Desk('fixture', client: c)..start();
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: 'a'),
      ),
    );
    await t.pump();
    carrier.snapshot();
    await t.pump();
    await t.pump();
    return d;
  }

  Future<void> finish(WidgetTester t, Desk d) async {
    await t.pumpWidget(const SizedBox());
    d.dispose();
    await d.client!.close();
    await t.pump(const Duration(seconds: 1));
  }

  void noSpuriousHint() {
    expect(find.textContaining('暂时无法读取 Agent'), findsNothing);
    expect(find.textContaining('请求未完成'), findsNothing);
    expect(find.textContaining('请检查电脑端'), findsNothing);
  }

  test('specific network messages preserve business and auth failures', () {
    for (final code in [
      'RPC_TIMEOUT',
      'CONNECTION_FAILED',
      'CONNECTION_NOT_FOUND',
      'TRANSPORT_CLOSED',
      'RELAY_UNAVAILABLE',
      'SLOW_CONSUMER',
    ]) {
      final error = r.DshRemoteException(code, 'test');
      expect(transientConnectionError(error), isTrue);
      expect(explain(error), isNot(contains('请求未完成')));
      expect(explain(error), isNot(contains(code)));
    }
    for (final code in [
      'DEVICE_REVOKED',
      'HOST_NOT_TRUSTED',
      'PEER_IDENTITY_MISMATCH',
      'session/not-found',
      'METHOD_NOT_ALLOWED',
    ]) {
      expect(
        transientConnectionError(r.DshRemoteException(code, 'test')),
        isFalse,
      );
    }
  });
  testWidgets(
    'one transient lookup is quiet and retried once on a live connection',
    (t) async {
      final carrier = _Connection()..failReads = 1;
      final d = await showChat(t, carrier);
      expect(carrier.reads, 1);
      noSpuriousHint();
      await t.pump(const Duration(seconds: 1));
      expect(carrier.reads, 2);
      expect(find.text('重试'), findsNothing);
      expect(carrier.sends, 0);
      await finish(t, d);
    },
  );
  testWidgets(
    'repeated lookup failure can retry; a later successful read clears only this hint',
    (t) async {
      final carrier = _Connection()..failReads = 2;
      final d = await showChat(t, carrier);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 3));
      expect(carrier.reads, 2);
      expect(find.textContaining('还没同步当前助手'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pump();
      await t.pump();
      expect(carrier.reads, 3);
      expect(find.textContaining('还没同步当前助手'), findsNothing);
      noSpuriousHint();
      await finish(t, d);
    },
  );
  testWidgets(
    'a failed read racing with link loss is superseded by a fresh snapshot',
    (t) async {
      final request = Completer<r.RpcResult>(), reconnect = Completer<void>();
      final carrier = _Connection()
        ..pendingRead = request
        ..waitForReconnect = reconnect;
      final d = await showChat(t, carrier);
      request.completeError(const r.DshTransportException('closed'));
      d.client!.mux.reconnect();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      noSpuriousHint();
      expect(find.textContaining('重连中'), findsOneWidget);
      expect(carrier.reads, 1);
      reconnect.complete();
      await t.pump();
      carrier.snapshot();
      await t.pump(const Duration(seconds: 1));
      expect(carrier.reads, 2);
      expect(find.text('重试'), findsNothing);
      noSpuriousHint();
      await finish(t, d);
    },
  );
  testWidgets(
    'a transient follow error reopens only the subscription, not the session',
    (t) async {
      final carrier = _Connection();
      final d = await showChat(t, carrier);
      final original = carrier.link.ids['session/follow'];
      carrier.failWatch('TRANSPORT_CLOSED');
      await t.pump();
      noSpuriousHint();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(carrier.link.ids['session/follow'], isNot(original));
      expect(carrier.links, 1);
      carrier.snapshot();
      await t.pump();
      expect(find.text('重试'), findsNothing);
      carrier.failWatch('session/not-found');
      await t.pump();
      await t.pump();
      expect(find.textContaining('会话已不存在'), findsOneWidget);
      await finish(t, d);
    },
  );
  testWidgets(
    'uncertain send stays visible across reconnect, retains draft and never replays',
    (t) async {
      final carrier = _Connection()..failSend = true;
      final d = await showChat(t, carrier);
      await t.enterText(find.byType(TextField), '只发送一次');
      await t.pump();
      await t.tap(find.byTooltip('发送'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('响应超时'), findsOneWidget);
      expect(find.textContaining('再决定是否重发'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      d.client!.mux.reconnect();
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      carrier.snapshot();
      await t.pump(const Duration(seconds: 5));
      expect(carrier.sends, 1);
      expect(d.drafts['a'], '只发送一次');
      expect(find.textContaining('再决定是否重发'), findsOneWidget);
      noSpuriousHint();
      await finish(t, d);
    },
  );
}
