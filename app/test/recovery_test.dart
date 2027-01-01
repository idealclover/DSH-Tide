import 'dart:async';
import 'dart:io';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier, TestLink;

class _Network extends FixtureCarrier {
  int pages = 0, opens = 0;
  final first = Completer<r.RpcResult>();
  final second = Completer<void>();
  bool blockFirst = true;
  @override
  Future<r.DshMuxLink> openLink(r.MuxOptions options) async {
    opens++;
    if (opens == 2) await second.future;
    return link = TestLink();
  }

  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) {
    if (endpoint == 'tideMobile/page' && ++pages == 1 && blockFirst) {
      return first.future;
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  test(
    'resume never restarts an active handshake, stale downloads do not block fresh rows',
    () async {
      final network = _Network();
      final c = await r.DshClient.connectCarrier(network);
      final d = Desk('Test', client: c)..start();
      addTearDown(() async {
        d.dispose();
        await c.close();
      });
      d.drafts['a'] = '要发的消息';
      d.attach('a', [DraftFile(File('demo'), 'photo.jpg', 392, 'image/jpeg')]);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(network.pages, 1);
      c.mux.reconnect();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(d.online, isFalse);
      await Future.wait([d.resume(), d.resume(force: true), d.resume()]);
      expect(network.opens, 2);
      network.second.complete();
      await c.mux.ready(timeout: const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(d.online && d.canRead, isTrue);
      expect(d.connectionEpoch, 1);
      expect(d.topics.single.folder, '我的项目');
      expect(d.topics.single.title, 'Test');
      expect(d.drafts['a'], '要发的消息');
      expect(d.filesFor('a').single.name, 'photo.jpg');
      expect(d.reconnectStage, ReconnectStage.quiet);
      network.first.complete(
        const r.RpcOk({
          'items': [],
          'next': null,
          'engines': [],
          'unreadCount': 0,
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(d.topics.single.id, 'a');
      expect(network.args.containsKey('session/prompt'), false);
      expect(
        network.link.ids.keys,
        containsAll([
          'workspace/follow',
          'session/control',
          'sessionStatus/follow',
        ]),
      );
    },
  );
  testWidgets(
    'resume and manual retry start fresh visible waits without interrupting the handshake',
    (t) async {
      final network = _Network()..blockFirst = false;
      final c = await r.DshClient.connectCarrier(network);
      final d = Desk('Test', client: c)..start();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pump(const Duration(milliseconds: 60));
      await t.pumpWidget(TideApp(start: Home(desk: d)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '不自动重发');
      d.setForeground(false);
      c.mux.reconnect();
      await t.pump();
      await t.pump(const Duration(minutes: 5));
      expect(d.online, false);
      expect(d.reconnectStage, ReconnectStage.quiet);
      d.setForeground(true);
      await d.resume();
      await t.pump(const Duration(milliseconds: 2999));
      expect(find.text('重连中'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(find.textContaining('连不上'), findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      expect(d.reconnectStage, ReconnectStage.restoring);
      expect(d.drafts[''], '不自动重发');
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('正在恢复连接，草稿已保留'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 8699));
      expect(find.text('重试'), findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('连接用时较长'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pump();
      expect(find.text('正在恢复连接，草稿已保留'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      await t.pump(const Duration(seconds: 12));
      expect(find.text('重试'), findsOneWidget);
      d.setForeground(false);
      await t.pump(const Duration(minutes: 3));
      d.setForeground(true);
      await t.pump();
      expect(find.text('重试'), findsNothing);
      expect(d.reconnectStage, ReconnectStage.quiet);
      expect(network.opens, 2);
      network.second.complete();
      await t.pump();
      await t.pump(const Duration(seconds: 15));
      expect(d.online, isTrue);
      expect(find.text('重连中'), findsNothing);
      expect(find.text('重试'), findsNothing);
      expect(d.drafts[''], '不自动重发');
      expect(network.args.containsKey('session/prompt'), isFalse);
      await t.pumpWidget(const SizedBox());
      d.dispose();
      await c.close();
      await t.pump(const Duration(seconds: 1));
    },
  );
  test('multiple foreground hints share one health refresh', () async {
    final network = _Network()..blockFirst = false;
    final c = await r.DshClient.connectCarrier(network);
    final d = Desk('Test', client: c)..start();
    addTearDown(() async {
      d.dispose();
      await c.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final count = network.pages;
    await Future.wait([d.resume(), d.resume(), d.resume()]);
    expect(network.pages, count + 1);
    expect(network.opens, 1);
  });
}
