import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/search_results.dart';
import 'package:dsh_tide/search_view.dart';
import 'package:dsh_tide/session_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SessionHit hit(String id, [String snippet = '松阴溪绿道']) => SessionHit.parse({
  'sessionId': id,
  'field': 'response',
  'snippet': snippet,
}, '松阴溪');

Future<void> show(
  WidgetTester t,
  SampleDesk desk, {
  Size size = const Size(390, 844),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(TideApp(start: Home(desk: desk)));
  await t.pumpAndSettle();
  await t.tap(find.byTooltip('搜索'));
  await t.pumpAndSettle();
}

Future<void> type(WidgetTester t, String query) async {
  await t.enterText(find.byType(TextField).first, query);
  await t.pump();
  await t.pump(const Duration(milliseconds: 230));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'a stream ending without done is recoverable, disabled search falls back to the catalog',
    (t) async {
      final d = _MissingIndex();
      await show(t, d);
      await type(t, '骑行');
      expect(find.text('搜索中断了。'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(find.text('电脑未提供全文搜索。'), findsOneWidget);
      await t.tap(find.text('搜会话'));
      await t.pumpAndSettle();
      expect(find.text('周末的松阳骑行路线'), findsOneWidget);
    },
  );

  test(
    'invalid offsets never split emoji, literal fallback handles regex syntax',
    () {
      final result = SessionHit.parse({
        'sessionId': 'a',
        'snippet': '🐳[a] 🐳[A]',
        'highlights': [
          {'start': -1, 'end': 2},
          {'start': 0, 'end': 1},
          {'start': 8, 'end': 999},
        ],
      }, '[a]');
      expect(result.highlights, [(start: 2, end: 5), (start: 8, end: 11)]);
      expect(
        () => SearchFrame.parse({'type': 'done'}, 's'),
        throwsA(isA<r.DshProtocolException>()),
      );
    },
  );

  test('only an unambiguous same-role excerpt can anchor the transcript', () {
    final response = hit('a', '…松阴溪绿道…');
    final user = r.UserChatItem(
      seq: 1,
      time: DateTime.now(),
      text: '松阴溪绿道',
      images: const [],
      files: const [],
    );
    const reply = r.AssistantChatItem(id: 'a', text: '去松阴溪绿道散步', reasoning: '');
    expect(response.locate([user]), isNull);
    expect(response.locate([user, reply]), same(reply));
    expect(response.locate([reply, reply]), isNull);
  });

  testWidgets(
    'a new query cancels the previous one and reconnect refreshes the live query',
    (t) async {
      final streams = <StreamController<SearchFrame>>[];
      final queries = <String>[];
      final results = SearchResults((q, _) {
        final c = StreamController<SearchFrame>();
        streams.add(c);
        queries.add(q);
        return c.stream;
      });
      addTearDown(results.dispose);
      results.configure('未提交', 1);
      results.configure('海', 1);
      await t.pump(const Duration(milliseconds: 250));
      streams.single.add(SearchBatch([hit('a')]));
      await t.pump();
      expect(results.hits.single.id, 'a');
      results.configure('风', 1);
      expect(streams.first.hasListener, isFalse);
      expect(results.hits, isEmpty);
      streams.first.add(SearchBatch([hit('stale')]));
      await t.pump(const Duration(milliseconds: 250));
      expect(results.hits, isEmpty);
      results.configure('风', null);
      expect(streams.last.hasListener, isFalse);
      results.configure('风', 2);
      await t.pump(const Duration(milliseconds: 250));
      expect(queries, ['海', '风', '风']);
      streams.last.add(const SearchEnd(available: false));
      await t.pump();
      expect(results.disabled, isTrue);
      results.configure('', 2);
      expect(results.hits, isEmpty);
      results.configure('a' * 501, 2);
      expect(results.invalid, isTrue);
      for (final s in streams) {
        unawaited(s.close());
      }
      await t.pump();
    },
  );

  testWidgets(
    'only indexing retries, pagination deduplicates and stops when a page stalls',
    (t) async {
      final pages = <List<String>>[];
      final results = SearchResults((q, seen) async* {
        pages.add(seen);
        if (pages.length == 1) {
          yield const SearchEnd(indexing: true, complete: false);
        } else {
          yield SearchBatch([hit('a'), hit('a'), hit('b')]);
          yield const SearchEnd(more: true);
        }
      });
      addTearDown(results.dispose);
      results.configure('abc', 1);
      await t.pump(const Duration(milliseconds: 250));
      expect(results.indexing, isTrue);
      await t.pump(const Duration(seconds: 2));
      expect(results.hits.map((h) => h.id), ['a', 'b']);
      results.next();
      results.next();
      await t.pump();
      expect(pages, [
        [],
        [],
        ['a', 'b'],
      ]);
      expect(results.more, isFalse);
      expect(results.hits.length, 2);
    },
  );

  testWidgets(
    'partial page errors keep the seen IDs and do not replace earlier pages',
    (t) async {
      final requests = <List<String>>[];
      final results = SearchResults((q, seen) async* {
        requests.add(seen);
        if (requests.length == 2) throw TimeoutException('slow');
        yield SearchBatch([hit(requests.length == 1 ? 'a' : 'b')]);
        yield SearchEnd(more: requests.length == 1);
      });
      addTearDown(results.dispose);
      results.configure('x', 1);
      await t.pump(const Duration(milliseconds: 250));
      results.next();
      await t.pump();
      expect(results.failed, isTrue);
      expect(results.hits.single.id, 'a');
      expect(results.more, isTrue);
      results.retry();
      await t.pump(const Duration(milliseconds: 5));
      expect(requests, [
        [],
        ['a'],
        ['a'],
      ]);
      expect(results.busy, isFalse);
      expect(results.hits.map((h) => h.id), ['a', 'b']);
      expect(results.failed, isFalse);
    },
  );

  testWidgets(
    'body hits retain query, anchor early text, do not mark latest read until returning to live',
    (t) async {
      final d = SampleDesk();
      d.history['note'] = [
        '有没有绿道？',
        '路过松阴溪以后，沿绿道骑到古市。',
        for (var i = 0; i < 100; i++) '后续消息 $i',
      ];
      await show(t, d);
      await type(t, '松阴溪');
      expect(find.byType(SearchRow), findsOneWidget);
      expect(find.text('助手回复 · 随笔'), findsOneWidget);
      expect(find.byType(Chat), findsNothing);
      await t.tap(find.byType(SearchRow));
      await t.pumpAndSettle();
      expect(find.byType(HitContext), findsOneWidget);
      expect(find.byType(HitBar), findsOneWidget);
      expect(find.text('后续消息 99'), findsNothing);
      expect(d.state('note').unread, isTrue);
      await t.tap(find.byType(HitBar));
      await t.pumpAndSettle();
      expect(find.byType(SelectableText), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('回到最新消息'));
      await t.pumpAndSettle();
      expect(find.byType(HitContext), findsNothing);
      expect(find.byType(HitBar), findsNothing);
      expect(d.state('note').unread, isFalse);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(SearchRow), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '松阴溪',
      );
      await t.tap(find.byTooltip('清空搜索'));
      await t.pumpAndSettle();
      expect(find.byType(SearchRow), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('搜索'), findsOneWidget);
    },
  );

  testWidgets(
    'workspace filter searches messages without changing compose or inbox scope',
    (t) async {
      final d = SampleDesk()..newProject = '1';
      d.history['garden'] = ['介绍松阴溪'];
      await show(t, d);
      await type(t, '松阴溪');
      expect(find.byType(SearchRow), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('workspace-filter')));
      await t.pumpAndSettle();
      await t.tap(find.text('随笔').last);
      await t.pumpAndSettle();
      expect(find.byType(SearchRow), findsOneWidget);
      expect(d.newProject, '1');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(find.text('全部工作区'), findsOneWidget);
    },
  );

  testWidgets('workspace and agent lookup remain available separately', (
    t,
  ) async {
    await show(t, SampleDesk());
    await type(t, 'Antigravity');
    await t.tap(find.text('会话'));
    await t.pumpAndSettle();
    expect(find.text('周末的松阳骑行路线'), findsWidgets);
    expect(find.byType(SearchRow), findsNothing);
    await t.tap(find.text('全文'));
    await t.pumpAndSettle();
    expect(find.text('搜会话'), findsOneWidget);
  });

  testWidgets(
    'filtered and background rows count as seen, off-page hits still open in split view',
    (t) async {
      final d = _Sparse();
      d.splitPreferred = true;
      await show(t, d, size: const Size(920, 820));
      await type(t, '松阴溪');
      expect(find.byType(SearchRow), findsOneWidget);
      expect(d.calls, 2);
      await t.tap(find.byType(SearchRow));
      await t.pumpAndSettle();
      expect(find.byType(Chat), findsOneWidget);
      expect(find.byType(SearchRow), findsOneWidget);
      expect(find.text('未加载的旧会话'), findsWidgets);
    },
  );
}

class _Sparse extends SampleDesk {
  int calls = 0;
  @override
  Stream<SearchFrame> search(String query, List<String> seen) async* {
    calls++;
    if (seen.isEmpty) {
      yield SearchBatch([hit('fedsa-internal')]);
      yield const SearchEnd(more: true);
    } else {
      expect(seen, ['fedsa-internal']);
      yield SearchBatch([
        SessionHit.parse({
          'sessionId': 'off-page',
          'title': '未加载的旧会话',
          'field': 'response',
          'snippet': '松阴溪绿道',
        }, query),
      ]);
      yield const SearchEnd();
    }
  }
}

class _MissingIndex extends SampleDesk {
  int attempts = 0;
  @override
  Stream<SearchFrame> search(String query, List<String> seen) async* {
    if (++attempts == 1) return;
    yield const SearchEnd(available: false);
  }
}
