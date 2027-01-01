import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dsh_tide/attachment_cache.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_tide/desk.dart';
import 'support/fake_remote.dart';

void main() {
  test(
    'loopback REST → Noise relay → DSH watch, reads and Together prompt',
    () async {
      final server = await FakeRemoteServer.start();
      final host = await FakeRemoteHost.start(server);
      host.capabilities = [...host.capabilities, 'workspace.upload.v1'];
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
      final computer = (await account.listHosts()).single;
      var trusted = false;
      final client = await account.connectHost(
        computer,
        confirmNewHost: (h) async => trusted = h.fingerprint != null,
      );
      expect(trusted, isTrue);
      final readReady = Completer<void>();
      FakeHostStream? reads;
      Map<String, Object?> ok(Object? value) => {'ok': true, 'value': value};
      var harness = 'dsh';
      String? activeModel;
      Map<String, Object?>? message;
      host.handlers['tideMobile/page'] = (_) => ok({
        'next': null,
        'unreadCount': 1,
        'engines': ['dsh'],
        'providers': ['codex'],
        'items': [
          {
            'sessionId': 's',
            'engine': 'dsh',
            'projections': {
              'values': {'title': '潮信测试', 'todos': []},
            },
          },
        ],
      });
      host.handlers['tideMobile/models'] = (args) {
        expect(args['request'], {'engine': 'codex', 'refresh': false});
        return ok({
          'available': true,
          'models': [
            {'id': 'tide-test', 'name': 'Tide Test'},
          ],
        });
      };
      host.handlers['session/projections'] = (_) => ok({
        'values': {
          'federatedHarness': {
            'selected': {'harness': harness, 'model': activeModel},
            'providers': [
              {'id': 'codex'},
            ],
          },
        },
      });
      host.handlers['commands/execute'] = (args) {
        expect(args['line'], '/harness codex tide-test');
        activeModel = 'tide-test';
        harness = 'codex';
        return ok({
          'result': {'kind': 'success'},
        });
      };
      host.handlers['session/prompt'] = (args) {
        message = (args['request'] as Map).cast<String, Object?>();
        return ok({'accepted': true});
      };
      Map<String, Object> state(int n) => {
        'sessionId': 's',
        'readTurn': n,
        'completedTurn': 3,
        'manualUnread': false,
        'failed': false,
      };
      host.handlers['sessionStatus/mark'] = (args) {
        reads!.push({
          'type': 'changed',
          'state': state((args['action'] as Map)['throughTurn']),
        });
        return ok(null);
      };
      host.onOpen = (stream) {
        switch (stream.endpoint) {
          case 'sessionStatus/follow':
            reads = stream;
            stream.push({
              'type': 'baseline',
              'items': [state(2)],
            });
          case 'session/follow':
            stream.push(followSnapshot('s'));
          case 'workspace/follow':
            stream.push({
              'type': 'baseline',
              'value': {'items': []},
            });
        }
      };
      final d = Desk(computer.name, client: client);
      addTearDown(() async {
        await client.close();
        d.dispose();
      });
      final changed = Completer<void>();
      d.addListener(() {
        if (d.canRead &&
            d.state('s').unread &&
            d.enabled.contains('codex') &&
            d.topics.isNotEmpty &&
            !readReady.isCompleted) {
          readReady.complete();
        }
        if (readReady.isCompleted &&
            !d.state('s').unread &&
            !changed.isCompleted) {
          changed.complete();
        }
      });
      d.start();
      await readReady.future.timeout(const Duration(seconds: 8));
      expect(d.topics.single.title, '潮信测试');
      expect(d.connection, 'Relay 中继');
      expect(host.calls.where((e) => e.$1 == 'session/list'), isEmpty);
      final snapshot = await client
          .watch('s')
          .firstWhere((e) => e is r.SessionSnapshotEvent)
          .timeout(const Duration(seconds: 4));
      expect((snapshot as r.SessionSnapshotEvent).sessionId, 's');
      await d.mark('s', 'read', through: 3);
      await changed.future.timeout(const Duration(seconds: 3));
      final model = (await d.models('codex')).single;
      expect(model.name, 'Tide Test');
      await d.configureNew('s', 'codex', model);
      expect(d.availableAgents, ['dsh', 'codex']);
      d.drafts['s'] = '保留草稿';
      // Desktop picks an explicit model while the phone still shows default.
      await expectLater(
        d.send('s', '保留草稿', 'codex', existing: true),
        throwsA(isA<Issue>()),
      );
      expect(message, isNull);
      expect(d.drafts['s'], '保留草稿');
      await d.send('s', '你好', 'codex', model: model, existing: true);
      expect(harness, 'codex');
      expect(message!['sessionId'], 's');
      expect(message!['content'], [
        {'type': 'text', 'text': '你好'},
      ]);
      final root = await Directory.systemTemp.createTemp('tide-relay-');
      addTearDown(() => root.delete(recursive: true));
      // A file larger than one inline RPC travels one negotiated chunk at
      // a time, with a quoted workspace path returned in the final prompt.
      final large = List<int>.generate(1700000, (i) => i % 251);
      final largeFile = await File(
        '${root.path}/sample.bin',
      ).writeAsBytes(large);
      var accepted = 0, parts = 0;
      host.workspaceUpload = (method, params) async {
        final token = params['uploadId'];
        if (method == 'workspace.upload.open') {
          expect(params['totalBytes'], large.length);
          return {'uploadId': token, 'chunkBytes': 65536};
        }
        if (method == 'workspace.upload.chunk') {
          expect(params['offset'], accepted);
          final part = base64Decode(params['data'] as String);
          final end = accepted + part.length;
          expect(part, large.sublist(accepted, end));
          parts++;
          accepted = end;
          return {'uploadId': token, 'receivedBytes': end};
        }
        expect(method, 'workspace.upload.commit');
        return {
          'name': 'sample.bin',
          'path': './sample.bin',
          'bytes': accepted,
        };
      };
      d.attach('s', [await DraftFile.inspect(largeFile, 'sample.bin')]);
      await d.send('s', '整理文件', 'codex', model: model, existing: true);
      expect(parts, 26);
      expect(accepted, large.length);
      final content = splitUploads(
        (message!['content'] as List).single['text'] as String,
      );
      expect(content.text, '整理文件');
      expect(content.files.single.path, './sample.bin');
      final data = utf8.encode('这里是上传内容');
      final photo = await File('assets/author.png').readAsBytes();
      final doc = await File('${root.path}/test.md').writeAsBytes(data);
      final image = await File('${root.path}/test.png').writeAsBytes(photo);
      host.handlers['fileUploads/upload'] = (args) {
        final req = args['request'] as Map;
        expect(req['name'], '测试.md');
        expect(base64Decode(req['data']), data);
        return ok({
          'receiptId': 'file123',
          'file': {
            'name': '测试.md',
            'bytes': data.length,
            'attachmentId': 'file',
          },
        });
      };
      d.attach('s', [
        await DraftFile.inspect(image, '图.png'),
        await DraftFile.inspect(doc, '测试.md'),
      ]);
      await d.send('s', '', 'codex', model: model, existing: true);
      final sent = message!['content'] as List;
      expect(sent.length, 2);
      expect(sent[0]['type'], 'image');
      expect(base64Decode(sent[0]['data']), photo);
      expect(sent[1], {'type': 'file', 'receiptId': 'file123'});
      expect(d.filesFor('s'), isEmpty);
      host.handlers['tideMobile/attachment'] = (args) {
        final query = args['request'] as Map;
        expect(query['seq'], 12);
        expect(query['sessionId'], 's');
        expect(query['index'], 0);
        return ok({
          'offset': 0,
          'total': data.length,
          'data': base64Encode(data),
          'eof': true,
        });
      };
      host.handlers['session/attachment'] = (args) {
        return ok({
          'attachment': {
            'attachmentId': 'pic',
            'mediaType': 'image/png',
            'bytes': photo.length,
          },
          'data': base64Encode(photo),
        });
      };
      host.handlers['workspaceFiles/stat'] = (args) => ok({
        'absolutePath': '/report/a.md',
        'version': 'v1',
        'bytes': data.length,
      });
      host.handlers['workspaceFiles/readBytes'] = (args) => ok({
        'data': base64Encode(data),
        'eof': true,
        'bytes': data.length,
        'version': 'v1',
      });
      for (final file in [
        SessionFile.workspace('report/a.md'),
        SessionFile.uploaded(
          12,
          0,
          r.FileAttachment(
            attachmentId: 'file',
            name: '测试.md',
            bytes: data.length,
          ),
        ),
        SessionFile.picture(
          r.ImageAttachment(
            attachmentId: 'pic',
            name: '图.png',
            mediaType: 'image/png',
            bytes: photo.length,
          ),
        ),
      ]) {
        final endpoint = file.picture
            ? 'session/attachment'
            : file.upload != null
            ? 'tideMobile/attachment'
            : 'workspaceFiles/readBytes';
        int transfers() => host.calls.where((x) => x.$1 == endpoint).length;
        final beforeReads = transfers();
        for (var i = 0; i < 2; i++) {
          final saved = await AttachmentCache(root).open(
            FileTransfer(client, 's', file),
            scope: 'loopback',
            progress: (_, _) {},
          );
          expect(await saved.file.readAsBytes(), file.picture ? photo : data);
          await saved.release();
        }
        expect(transfers(), beforeReads + 1);
      }
      // A half-open tunnel still appears online to the mux. Simulate a
      // suspended phone, then leave one actual foreground probe unanswered.
      final prompts = host.calls.where((x) => x.$1 == 'session/prompt').length;
      final probes = host.rpcMethods
          .where((m) => m == 'harness.transport.describe')
          .length;
      final before = client.mux.generation;
      final resumed = Completer<void>();
      d.drafts['s'] = '请保留这条消息';
      d.attach('s', [await DraftFile.inspect(doc, '测试.md')]);
      d.addListener(() {
        if (!resumed.isCompleted &&
            d.online &&
            d.canRead &&
            d.connectionEpoch > 0) {
          resumed.complete();
        }
      });
      host.stallDescribe = true;
      final retry = d.resume();
      await d.resume().timeout(const Duration(seconds: 4));
      host.stallDescribe = false;
      await retry;
      expect(
        host.rpcMethods.where((m) => m == 'harness.transport.describe').length,
        greaterThan(probes),
      );
      await resumed.future.timeout(const Duration(seconds: 12));
      expect(client.mux.generation, isNot(same(before)));
      expect(d.drafts['s'], '请保留这条消息');
      expect(d.filesFor('s').single.name, '测试.md');
      expect(
        host.calls.where((x) => x.$1 == 'session/prompt'),
        hasLength(prompts),
      );
    },
  );
}
