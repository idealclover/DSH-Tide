import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/session_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_remote.dart';

void main() {
  test(
    'Remote relay accepts a streamed page, opaque IDs, continuation and cancellation',
    () async {
      final server = await FakeRemoteServer.start();
      final host = await FakeRemoteHost.start(
        server,
        harnessVersion: '0.4.0-rc.1',
      );
      final account = r.RemoteAccount(
        secrets: r.MemorySecretStore(),
        serverUrl: server.url,
      );
      addTearDown(() async {
        await account.close();
        await host.close();
        await server.close();
        expect(server.protocolErrors, isEmpty);
      });
      await account.loginWithPassword(
        FakeRemoteServer.account,
        FakeRemoteServer.password,
      );
      final c = await account.connectHost(
        (await account.listHosts()).single,
        confirmNewHost: (_) async => true,
      );
      expect(c.supportsEndpoint('session/searchStream'), isTrue);
      final opened = Completer<FakeHostStream>();
      final calls = <Object?>[];
      host.onOpen = (s) {
        if (s.endpoint != 'session/searchStream') return;
        calls.add(s.args['request']);
        if (calls.length == 2) {
          opened.complete(s);
          return;
        }
        s.push({
          'type': 'matches',
          'items': [
            {
              'sessionId': 'off-page',
              'title': '散步路线',
              'field': 'response',
              'snippet': '🐬 松阴溪绿道',
              'highlights': [
                {'start': 3, 'end': 6},
              ],
            },
          ],
        });
        s.push({
          'type': 'done',
          'available': true,
          'hasMore': true,
          'complete': false,
          'progress': {'state': 'indexing'},
        });
        s.complete();
      };
      final frames = await searchSessions(c, '松阴溪', []).toList();
      final result = (frames.first as SearchBatch).hits.single;
      expect(result.title, '散步路线');
      expect(result.highlights, [(start: 3, end: 6)]);
      expect((frames.last as SearchEnd).indexing, isTrue);
      final sub = searchSessions(c, '松阴溪', [
        result.id,
      ]).listen((_) => fail('cancelled'));
      final outstanding = await opened.future.timeout(
        const Duration(seconds: 4),
      );
      await sub.cancel();
      for (var i = 0; i < 50 && !outstanding.closed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(outstanding.closed, isTrue);
      expect(calls, [
        {'query': '松阴溪', 'archived': 'exclude'},
        {
          'query': '松阴溪',
          'archived': 'exclude',
          'continuation': true,
          'seen': ['off-page'],
        },
      ]);
      expect(
        host.unaryRequests.where((m) => m['endpoint'] == 'session/list'),
        isEmpty,
      );
      await c.close();
    },
  );
}
