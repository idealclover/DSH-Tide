import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier, HistoryCarrier;
import 'support/fake_remote.dart' show followSnapshot;

class _Draft extends DraftFile {
  _Draft() : super(File('original'), '原附件', 3, null);
  @override
  Future<Uint8List> bytes() async => Uint8List.fromList([1, 2, 3]);
}

class _Delayed extends FixtureCarrier {
  final gate = Completer<void>();
  final ids = <String>[];
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'session/prompt') {
      ids.add((params['request'] as Map)['requestId'] as String);
      if (ids.length == 1) await gate.future;
    }
    if (endpoint == 'fileUploads/upload') {
      return const r.RpcOk({
        'receiptId': 'staged',
        'file': {'name': 'file.png'},
      });
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

class _SlowPage extends HistoryCarrier {
  _SlowPage() : super(total: 10000);
  final gate = Completer<void>();
  final queries = <String>[];
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'tideMobile/page') {
      final req = params['request'] as Map;
      queries.add(req['query'] as String);
      if (req['cursor'] != null) await gate.future;
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  for (final fail in [false, true]) {
    testWidgets(
      'a new page cannot resend a pending draft or lose edits, failure=$fail',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final delay = _Delayed();
        final client = await r.DshClient.connectCarrier(delay);
        final d = Desk('fixture', client: client)..start();
        await t.pump(const Duration(milliseconds: 100));
        Future<void> open() async {
          await t.pumpWidget(
            TideApp(
              start: Chat(desk: d, initial: 'a'),
            ),
          );
          await t.pump();
          delay.link.push('session/follow', followSnapshot('a', cursor: 10));
          await t.pump();
          await t.pump();
        }

        Future<void> close() async {
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(milliseconds: 300));
        }

        Future<void> send() async {
          await t.tap(find.byTooltip('发送'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 100));
        }

        await open();
        await t.enterText(find.byType(TextField), '第一条');
        final old = _Draft();
        final next = DraftFile(File('future'), '新附件', 5, null);
        d.attach('a', [old]);
        await t.pump();
        await send();
        expect(delay.ids, hasLength(1));
        expect(d.sending('a'), isTrue);
        await close();
        await open();
        expect(t.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
        expect(find.text('第一条'), findsNothing);
        await t.enterText(find.byType(TextField), '另写一条');
        d.attach('a', [next]);
        await t.pump();
        await send();
        await expectLater(
          d.send('a', '另写一条', 'dsh', existing: true),
          throwsA(isA<Issue>()),
        );
        expect(delay.ids, hasLength(1));
        if (fail) {
          delay.gate.completeError(const r.DshTransportException('ack lost'));
        } else {
          delay.gate.complete();
        }
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        expect(d.sending('a'), isFalse);
        expect(d.filesFor('a'), [next]);
        expect(d.drafts['a'], '另写一条');
        await close();
        await open();
        expect(find.text('另写一条'), findsOneWidget);
        if (fail) {
          expect(d.heldDraft('a')?.files, [old]);
          await t.tap(find.text('查看草稿'));
          await t.pumpAndSettle();
          await t.tap(find.text('合并到草稿'));
          await t.pumpAndSettle();
          expect(d.filesFor('a'), [old, next]);
          expect(d.drafts['a'], '第一条\n\n另写一条');
          expect(d.heldDraft('a'), isNull);
        } else {
          d.unattach('a', next);
          await t.enterText(find.byType(TextField), '第一条');
          await t.pump();
          await send();
          expect(delay.ids.toSet(), hasLength(2));
        }
        await close();
        d.dispose();
        await client.close();
        await t.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets(
    'a debounced search supersedes a stalled page and ignores its completion',
    (t) async {
      final c = _SlowPage();
      final client = await r.DshClient.connectCarrier(c);
      final d = Desk('test', client: client)..start();
      await t.pump(const Duration(milliseconds: 80));
      expect(d.topics, hasLength(30));
      final page = d.loadMore();
      await t.pump();
      d.applyFilters(query: 'item-9', tab: 'all');
      await t.pump(const Duration(milliseconds: 130));
      d.applyFilters(query: 'item-9876', tab: 'all');
      await t.pump(const Duration(milliseconds: 200));
      expect(c.queries, ['', '']);
      await t.pump(const Duration(milliseconds: 100));
      expect(c.queries, ['', '', 'item-9876']);
      expect(d.topics.single.id, 'item-9876');
      expect(d.filtering || d.fetchingMore, isFalse);
      c.gate.complete();
      await t.pump(const Duration(milliseconds: 30));
      await page;
      expect(d.topics.single.id, 'item-9876');
      expect(d.moreProblem, isNull);
      expect(d.hasMore, isFalse);
      d.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );
}
