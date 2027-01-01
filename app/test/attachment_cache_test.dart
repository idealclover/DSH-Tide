import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/attachment_cache.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/together.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier;

class _Host extends FixtureCarrier {
  int metadata = 0, reads = 0;
  bool denied = false;
  String version = 'rev-1', content = 'one';
  Completer<void>? pause;
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    final bytes = utf8.encode(content);
    if (endpoint == 'workspaceFiles/stat') {
      metadata++;
      if (denied) {
        return const r.RpcError(
          r.DshRemoteException('workspace-file/not-allowed', 'private'),
        );
      }
      return r.RpcOk({
        'absolutePath': '/demo/file.txt',
        'version': version,
        'bytes': bytes.length,
      });
    }
    reads++;
    await pause?.future;
    final data = base64Encode(bytes);
    return r.RpcOk(switch (endpoint) {
      'workspaceFiles/readBytes' => {
        'data': data,
        'bytes': bytes.length,
        'version': version,
        'eof': true,
      },
      'tideMobile/attachment' => {
        'data': data,
        'offset': 0,
        'total': bytes.length,
        'eof': true,
      },
      'session/attachment' => {
        'data': data,
        'attachment': {
          'attachmentId': 'image',
          'mediaType': 'image/png',
          'bytes': bytes.length,
        },
      },
      _ => throw StateError('Unexpected $endpoint'),
    });
  }
}

void main() {
  late Directory root;
  late _Host host;
  late r.DshClient client;
  late AttachmentCache cache;
  final report = SessionFile.workspace('file.txt');
  final upload = SessionFile.uploaded(
    1,
    0,
    const r.FileAttachment(attachmentId: 'abc', name: 'file.txt', bytes: 3),
  );
  final image = SessionFile.picture(
    const r.ImageAttachment(
      attachmentId: 'image',
      mediaType: 'image/png',
      bytes: 3,
    ),
  );
  Future<AttachmentCopy> open(
    SessionFile source, {
    String? scope = 'account-a',
    String session = 'chat',
    RestoreDownload? restore,
  }) => cache.open(
    FileTransfer(client, session, source),
    scope: scope,
    progress: (_, _) {},
    restore: restore,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tide-cache-');
    cache = AttachmentCache(root);
    host = _Host();
    client = await r.DshClient.connectCarrier(host);
  });
  tearDown(() async {
    await client.close();
    await root.delete(recursive: true);
  });
  test(
    'message files and pictures survive a restart without another body request',
    () async {
      for (final source in [upload, image]) {
        final before = host.reads;
        final first = await open(source);
        await first.release();
        cache = AttachmentCache(root);
        await cache.trim(startup: true);
        final next = await open(source);
        expect(next.file.path, first.file.path);
        expect(await next.file.readAsString(), 'one');
        expect(host.reads, before + 1);
        await next.release();
      }
      expect(host.metadata, 0);
    },
  );
  test(
    'a workspace hit checks only the version; same-size replacement, denied access and missing version',
    () async {
      final first = await open(report);
      await first.release();
      await (await open(report)).release();
      expect(host.metadata, 2);
      expect(host.reads, 1);
      host
        ..content = 'two'
        ..version = 'rev-2';
      final next = await open(report);
      expect(next.key, isNot(first.key));
      expect(await next.file.readAsString(), 'two');
      await next.release();
      host.denied = true;
      await expectLater(open(report), throwsA(isA<r.DshRemoteException>()));
      expect(host.reads, 2);
      host
        ..denied = false
        ..version = '';
      for (var i = 0; i < 2; i++) {
        final temp = await open(report);
        expect(temp.key, isNull);
        await temp.release();
        expect(await temp.file.exists(), false);
      }
      expect(host.reads, 4);
    },
  );
  test(
    'scope, session, source type, message slot and attachment identity isolate identical names',
    () async {
      final data = [
        await open(upload),
        await open(upload, scope: 'account-b'),
        await open(upload, session: 'other'),
        await open(report),
        await open(SessionFile.uploaded(1, 1, upload.upload!.ref)),
        await open(
          SessionFile.uploaded(
            1,
            0,
            const r.FileAttachment(attachmentId: 'different', name: 'file.txt'),
          ),
        ),
      ];
      expect(data.map((e) => e.key).toSet(), hasLength(data.length));
      expect(host.reads, data.length);
      for (final copy in data) {
        await copy.release();
      }
      final unknown = await open(upload, scope: null);
      expect(unknown.key, isNull);
      await unknown.release();
    },
  );
  test(
    'concurrent readers share one completed transfer; cleanup protects active readers and drafts',
    () async {
      final pending = host.pause = Completer<void>();
      final a = open(upload), b = open(upload);
      pending.complete();
      final left = await a, right = await b;
      expect(host.reads, 1);
      expect(left.file.path, right.file.path);
      await left.release();
      final draft = await root.createTemp('draft-');
      await cache.trim(clear: true);
      expect(await right.file.exists(), true);
      await right.release();
      await cache.trim(limit: 0);
      expect(await right.file.exists(), false);
      expect(await draft.exists(), true);
    },
  );
  test(
    'reuse verified public download on eviction, reject incomplete restores and replace damaged cache',
    () async {
      final first = await open(upload);
      await first.release();
      await cache.trim(clear: true);
      final fromDisk = await open(
        upload,
        restore: (key, dest) async {
          expect(key, first.key);
          await dest.writeAsString('one');
          return true;
        },
      );
      expect(host.reads, 1);
      await fromDisk.release();
      await fromDisk.file.writeAsString('x');
      final renewed = await open(
        upload,
        restore: (key, dest) async {
          await dest.writeAsString('x');
          return true;
        },
      );
      expect(await renewed.file.readAsString(), 'one');
      expect(host.reads, 2);
      await renewed.release();
      final marker = File('${renewed.file.path}.tide');
      await marker.setLastModified(
        DateTime.now().subtract(const Duration(days: 8)),
      );
      await (await open(upload)).release();
      expect(host.reads, 3);
    },
  );
  test(
    'cancellation and changed file versions leave no reusable partials or poisoned locks',
    () async {
      final job = FileTransfer(client, 's', report);
      await expectLater(
        cache.open(
          job,
          scope: 'a',
          progress: (count, size) {
            if (count > 0) job.canceled = true;
          },
        ),
        throwsA(isA<Issue>()),
      );
      expect(root.listSync(), isEmpty);
      await expectLater(
        cache.open(
          FileTransfer(client, 's', report),
          scope: 'a',
          onDownload: () {
            host.version = 'changed';
          },
          progress: (_, _) {},
        ),
        throwsA(isA<r.DshRemoteException>()),
      );
      expect(root.listSync(), isEmpty);
      host.version = 'rev-1';
      final finalCopy = await open(report, session: 's', scope: 'a');
      expect(await finalCopy.file.readAsString(), 'one');
      await finalCopy.release();
    },
  );
}
