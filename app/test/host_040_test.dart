import 'dart:convert';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter_test/flutter_test.dart';

typedef Args = Map<String, Object?>;

class _Direct extends r.DshHttpCarrier {
  _Direct(this.reply) : super(r.DshConnection(Uri.parse('http://127.0.0.1')));
  final r.RpcResult Function(String, Args) reply;
  final calls = <String>[];

  @override
  Future<r.RpcResult> call(
    String endpoint,
    Args args, {
    Duration? timeout,
  }) async {
    calls.add(endpoint);
    return reply(endpoint, args);
  }
}

r.DshClient _connect(_Direct carrier) {
  final client = r.DshClient.withCarrier(carrier);
  addTearDown(client.close);
  return client;
}

void main() {
  test(
    '0.4 history uses events and keeps the exact cursor on legacy fallback',
    () async {
      for (final legacy in [false, true]) {
        final host = _Direct((method, args) {
          final request = args['request'] as Map;
          expect(request['throughSeq'], 8);
          expect(request['beforeSeq'], 6);
          expect(request['maxMessages'], 2);
          if (legacy && method == 'session/events') {
            throw const r.DshHttpException(404, 'unavailable');
          }
          return const r.RpcOk({'records': [], 'hasMore': true});
        });
        await _connect(
          host,
        ).history('s', throughSeq: 8, beforeSeq: 6, maxMessages: 2);
        expect(host.calls, ['session/events', if (legacy) 'session/page']);
      }
    },
  );

  test('denied requests do not switch protocols or retry', () async {
    final host = _Direct(
      (method, args) => throw const r.DshHttpException(403, 'denied'),
    );
    final client = _connect(host);
    await expectLater(client.history('s'), throwsA(isA<r.DshHttpException>()));
    await expectLater(
      client.searchSessionsPage('term'),
      throwsA(isA<r.DshHttpException>()),
    );
    await expectLater(
      client.statFile('s', 'a'),
      throwsA(isA<r.DshHttpException>()),
    );
    expect(host.calls, [
      'session/events',
      'session/search',
      'workspaceFiles/stat',
    ]);
  });

  test(
    'direct file reads carry the verified directory and execution host through all windows',
    () async {
      var chunks = 0;
      final host = _Direct((method, args) {
        if (method == 'session/projections') {
          return const r.RpcOk({
            'values': {
              'workingDirectory': '/local',
              'workingDirectoryHost': {'id': 'build-host', 'cwd': '/project/'},
            },
          });
        }
        if (args.containsKey('path')) {
          return const r.RpcError(
            r.DshRemoteException(
              'gateway/arguments-invalid',
              'missing "location"',
            ),
          );
        }
        expect(args['workspaceFileScopeId'], 's');
        expect(args['location'], {
          'hostId': 'build-host',
          'path': '/project/test.txt',
        });
        if (method == 'workspaceFiles/stat') {
          return const r.RpcOk({
            'absolutePath': '/project/test.txt',
            'version': 'v1',
            'bytes': 2,
          });
        }
        expect(method, 'workspaceFiles/readBytes');
        expect(((args['options'] as Map)['range'] as Map)['offset'], chunks);
        return r.RpcOk({
          'version': 'v1',
          'eof': ++chunks == 2,
          'data': base64Encode([chunks]),
        });
      });
      final client = _connect(host);
      expect(await client.readFileBytes('s', 'test.txt'), [1, 2]);
      expect(
        host.calls.where((method) => method == 'session/projections'),
        hasLength(1),
      );
      await client.statFile('s', '/project/test.txt');
      expect(
        host.calls.where((method) => method == 'workspaceFiles/stat'),
        hasLength(3),
      );
    },
  );

  test('a missing remote host id must never turn into a local read', () async {
    final host = _Direct((method, args) {
      if (method == 'session/projections') {
        return const r.RpcOk({
          'values': {
            'workingDirectoryHost': {'cwd': '/other'},
          },
        });
      }
      return const r.RpcError(
        r.DshRemoteException('gateway/arguments-invalid', 'missing "location"'),
      );
    });
    await expectLater(
      _connect(host).statFile('s', '/other/file'),
      throwsA(isA<r.DshProtocolException>()),
    );
    expect(host.calls, ['workspaceFiles/stat', 'session/projections']);
  });
}
