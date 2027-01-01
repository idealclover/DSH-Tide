import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/composer.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/file_view.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:dsh_tide/refresh.dart';
import 'package:dsh_tide/recovery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier;

class _UploadTransport extends FixtureCarrier {
  _UploadTransport(this.refuse);
  final bool refuse;
  final prompts = <List>[];
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'fileUploads/upload') {
      return const r.RpcOk({
        'receiptId': 'staged',
        'file': {'name': 'file.png'},
      });
    }
    if (endpoint == 'session/prompt') {
      prompts.add((params['request'] as Map)['content'] as List);
      if (prompts.length == 1 && prompts.last.last['type'] == 'image') {
        if (!refuse) throw const r.DshTransportException('reply lost');
        return const r.RpcError(
          r.DshRemoteException('bad-image', 'model declined', {
            'reason': 'MODEL_DOES_NOT_SUPPORT_IMAGES',
          }),
        );
      }
      return const r.RpcOk({'accepted': true});
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  test(
    'preflight includes Base64 padding and escaped text without reading files',
    () async {
      final files = List.generate(
        11,
        (i) => DraftFile(
          File('not-opened-$i'),
          '图片$i.png',
          20 * 1024 * 1024,
          'image/png',
        ),
      );
      final budget = PhotoBudget.estimate(null, '内容', files);
      expect(budget.overLimit, isTrue);
      expect(budget.bytes, greaterThan(307582308));
      final size = PhotoBudget.estimate(
        null,
        '内容',
        files.take(1).toList(),
      ).bytes;
      expect(
        PhotoBudget.estimate(
          null,
          '内容',
          files.take(1).toList(),
          limit: size,
        ).overLimit,
        isFalse,
      );
      expect(
        PhotoBudget.estimate(
          null,
          '内容',
          files.take(1).toList(),
          limit: size - 1,
        ).overLimit,
        isTrue,
      );
      final carrier = _UploadTransport(false);
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client);
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      d.attach('a', files);
      await expectLater(
        d.send('a', '内容', null, existing: true),
        throwsA(
          isA<Issue>().having((e) => e.message, 'reason', contains('图片总量')),
        ),
      );
      expect(carrier.prompts, isEmpty);
      expect(d.filesFor('a'), files);
      expect(d.drafts['a'], '内容');
    },
  );
  test(
    'explicit file mode stages the original photo instead of embedding it',
    () async {
      final carrier = _UploadTransport(true);
      final client = await r.DshClient.connectCarrier(carrier);
      final d = Desk('test', client: client);
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      final f = await DraftFile.inspect(File('assets/author.png'), 'photo.png');
      d.attach('a', [f]);
      // A staged file is already accepted by a text-only host.
      await d.send('a', '查看', null, existing: true, photosAsFiles: true);
      expect(carrier.prompts.single.last, {
        'type': 'file',
        'receiptId': 'staged',
      });
      expect(d.filesFor('a'), isEmpty);
    },
  );
  for (final refuse in [true, false]) {
    test(
      refuse
          ? 'an image is staged as a regular file only after model rejection'
          : 'a missing acknowledgement never resends and keeps the draft',
      () async {
        final t = _UploadTransport(refuse);
        final client = await r.DshClient.connectCarrier(t);
        final d = Desk('test', client: client);
        addTearDown(() async {
          d.dispose();
          await client.close();
        });
        final image = await DraftFile.inspect(
          File('assets/author.png'),
          'file.png',
        );
        d.drafts['a'] = '图片';
        d.attach('a', [image]);
        final job = d.send('a', '图片', null, existing: true);
        if (refuse) {
          await job;
          expect(t.prompts, hasLength(2));
          expect(t.prompts.last.last, {'type': 'file', 'receiptId': 'staged'});
          expect(d.filesFor('a'), isEmpty);
          expect(d.drafts.containsKey('a'), isFalse);
        } else {
          await expectLater(job, throwsA(isA<r.DshTransportException>()));
          expect(t.prompts, hasLength(1));
          expect(d.filesFor('a').single.name, image.name);
          expect(d.drafts['a'], '图片');
        }
        expect(t.prompts.first.last['type'], 'image');
        expect(d.uploads, isEmpty);
      },
    );
  }
  test(
    'recognize workspace paths but never resolve web links, URIs or path traversal on device',
    () {
      expect(workspaceLink('https://example.com/test.txt'), isNull);
      expect(workspaceLink('javascript:alert(1)'), isNull);
      expect(workspaceLink('//example.com/a'), isNull);
      expect(
        workspaceLink('/api/file?path=%2Fdocs%2Ftest.txt'),
        '/docs/test.txt',
      );
      expect(
        workspaceLink('file:///workspace/foo%20bar.txt#L11'),
        '/workspace/foo bar.txt',
      );
      expect(workspaceLink('docs/file.pdf'), 'docs/file.pdf');
      expect(splitUploads('工作区附件\n- "../private"').files, isEmpty);
      expect(splitUploads('工作区附件\n- "/host"').files, isEmpty);
      expect(splitUploads('文本 "./sample.md"').files, isEmpty);
      expect(
        splitUploads('工作区附件\n- "./file.txt"').files.single.name,
        'file.txt',
      );
      expect(safeFileName('../../abc/../file.pdf'), 'file.pdf');
      expect(safeFileName(r'C:\outside\test.pdf'), 'test.pdf');
      expect(safeFileName('...'), '附件');
      expect(safeFileName('${'好' * 180}.docx'), endsWith('.docx'));
    },
  );
  test(
    'presented files survive tool folding, before the next user question',
    () {
      final item = r.UserChatItem(
        seq: 10,
        time: DateTime.now(),
        text: 'next',
        images: [],
        files: [],
      );
      final results = withDeliveries(
        [item],
        [
          r.SessionLogEvent.fromJson({
            'seq': 5,
            'type': 'deliverables/presented',
            'data': {
              'files': [
                {'path': 'report/a.pdf', 'description': '打印本'},
                null,
                {'name': 'invalid'},
              ],
            },
          }),
          r.SessionLogEvent.fromJson({
            'seq': 12,
            'type': 'deliverables/presented',
            'data': {
              'files': [
                {'path': 'notes.md'},
              ],
            },
          }),
        ],
      );
      expect((results.first as PresentedFiles).files.single.name, 'a.pdf');
      expect(results[1], item);
      expect((results.last as PresentedFiles).files.single.name, 'notes.md');
    },
  );
  test(
    'upload download stops on wrong length and cancels the active token',
    () async {
      final file = SessionFile.uploaded(
        4,
        0,
        const r.FileAttachment(attachmentId: 'id', name: 'doc', bytes: 16),
      );
      final canceled = Completer<void>();
      final partial = <int>[];
      Future<Object?> call(String method, Map<String, Object?> args) async {
        final req = args['request'] as Map;
        if (req['cancel'] == true) {
          canceled.complete();
          return null;
        }
        return {
          'offset': req['offset'],
          'token': 'first',
          'total': 16,
          'data': 'AQI=',
          'eof': req['offset'] == 2,
        };
      }

      await expectLater(
        readUpload(
          call,
          's',
          file,
          (chunk) async => partial.addAll(chunk),
          (_, _) {},
          () => false,
        ),
        throwsA(isA<Issue>()),
      );
      await canceled.future.timeout(const Duration(seconds: 1));
      expect(partial, [1, 2, 1, 2]);
      final abort = Completer<void>();
      bool stop = false;
      Future<Object?> more(String method, Map<String, Object?> args) async {
        if ((args['request'] as Map)['cancel'] == true) {
          abort.complete();
          return null;
        }
        return {
          'offset': 0,
          'token': 'second',
          'total': 16,
          'data': 'AQI=',
          'eof': false,
        };
      }

      await expectLater(
        readUpload(
          more,
          's',
          file,
          (chunk) async {
            stop = true;
          },
          (_, _) {},
          () => stop,
        ),
        throwsA(isA<Issue>()),
      );
      await abort.future.timeout(const Duration(seconds: 1));
    },
  );
  test(
    'never publish an incomplete private download on cancellation',
    () async {
      final root = await Directory.systemTemp.createTemp('tide-io-');
      addTearDown(() => root.delete(recursive: true));
      final data = SessionFile.example('a.txt', utf8.encode('潮信'));
      final transfer = FileTransfer(null, 't', data);
      final saved = await transfer.fetch(root, (_, _) {});
      expect(await saved.readAsString(), '潮信');
      await FileTransfer.discard(saved.parent);
      transfer.canceled = true;
      await expectLater(transfer.fetch(root, (_, _) {}), throwsA(isA<Issue>()));
      expect(root.listSync(), isEmpty);
    },
  );
  for (final reduced in [true, false]) {
    testWidgets(
      'pull tide follows drag, cancels, awaits work exactly once, reduced=$reduced',
      (tester) async {
        final done = Completer<void>();
        var refreshes = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: TideRefresh(
                  onRefresh: () {
                    refreshes++;
                    return done.future;
                  },
                  child: ListView(
                    physics: const ClampingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    children: const [Text('会话')],
                  ),
                ),
              ),
            ),
          ),
        );
        final list = find.byType(ListView);
        final wave = find.byKey(const ValueKey('refresh-tide'));
        await tester.drag(list, const Offset(0, 40));
        await tester.pumpAndSettle();
        expect(refreshes, 0);
        expect(wave, findsNothing);
        final hold = await tester.startGesture(tester.getCenter(list));
        await hold.moveBy(const Offset(0, 40));
        await hold.moveBy(const Offset(0, 140));
        await tester.pump();
        expect(wave, findsOneWidget);
        await hold.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(refreshes, 1);
        expect(wave, findsOneWidget);
        done.complete();
        await tester.pumpAndSettle();
        expect(wave, findsNothing);
      },
    );
  }
  testWidgets(
    'short connection loss never duplicates errors, long loss offers one retry',
    (tester) async {
      final d = SampleDesk()
        ..problem = '无法同步工作区，请下拉刷新。'
        ..online = false
        ..setForeground(false)
        ..setForeground(true);
      await tester.pumpWidget(TideApp(start: Home(desk: d)));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('重试'), findsNothing);
      expect(find.textContaining('无法同步工作区'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('正在恢复连接'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      await tester.pump(const Duration(seconds: 9));
      expect(find.byType(ConnectionNotice), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('未读 2'), findsOneWidget);
      d.online = true;
      d.problem = null;
      d.emit();
      await tester.pumpAndSettle();
      expect(find.text('重试'), findsNothing);
      expect(find.text('连接用时较长'), findsNothing);
    },
  );
  testWidgets(
    'a retryable offline report stays quiet, but a terminal login request is actionable immediately',
    (tester) async {
      final d = SampleDesk()
        ..online = false
        ..link = const r.RemoteConnectionState(
          r.RemoteConnectionPhase.reconnecting,
          hostId: 'h',
          failure: r.RemoteFailure('HOST_OFFLINE', 'offline', retryable: true),
        );
      await tester.pumpWidget(TideApp(start: Home(desk: d)));
      expect(find.text('正在等待电脑上线'), findsNothing);
      expect(find.text('重试'), findsNothing);
      d.link = const r.RemoteConnectionState(
        r.RemoteConnectionPhase.failed,
        hostId: 'h',
        failure: r.RemoteFailure('DEVICE_REVOKED', 'revoked', retryable: false),
      );
      d.emit();
      await tester.pump();
      expect(find.text('需要重新登录 Remote'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('重连中'), findsNothing);
      expect(find.text('重试'), findsNothing);
    },
  );
  testWidgets('attachment stays beside send in new, active and queued chats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = SampleDesk();
    final input = TextEditingController(text: '第一行\n第二行');
    addTearDown(input.dispose);
    Finder button(String tooltip) => find.ancestor(
      of: find.byTooltip(tooltip),
      matching: find.byType(IconButton),
    );
    for (final mode in ['new', 'chat', 'running', 'steer', 'pending']) {
      final running = mode == 'running' || mode == 'steer';
      await tester.pumpWidget(
        TideApp(
          start: Scaffold(
            body: Composer(
              desk: d,
              controller: input,
              send: () {},
              agent: 'antigravity',
              pickModel: () {},
              create: mode == 'new',
              pickSpace: mode == 'new' ? () {} : null,
              project: 'Garden',
              running: running,
              stop: running ? () {} : null,
              steer: mode == 'steer' ? () {} : null,
              pending: mode == 'pending',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 240));
      final attach = button('添加附件');
      final send = running ? find.byTooltip('加入队列') : button('发送');
      if (running) {
        expect(
          find.descendant(of: send, matching: find.text('排队')),
          findsOneWidget,
        );
      }
      if (mode == 'steer') {
        expect(
          tester.getRect(find.byKey(const ValueKey('steer-now'))).right,
          lessThanOrEqualTo(tester.getRect(attach).left),
        );
      }
      final clipRect = tester.getRect(attach);
      final sendRect = tester.getRect(send);
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.prefixIcon,
        isNull,
      );
      expect(clipRect.center.dy, closeTo(sendRect.center.dy, .5));
      expect(sendRect.left - clipRect.right, inInclusiveRange(0, 8));
      expect(clipRect.shortestSide, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(find.byIcon(CupertinoIcons.paperclip)),
        const Size.square(18),
      );
      expect(
        tester.widget<IconButton>(attach).onPressed != null,
        mode != 'pending',
      );
      if (running) {
        expect(
          tester.getRect(button('停止本轮')).right,
          lessThanOrEqualTo(clipRect.left),
        );
      }
    }
  });

  testWidgets(
    'file-only draft has a removal action and enables send independently',
    (tester) async {
      final d = SampleDesk();
      final dummy = DraftFile(File('not-opened'), '草稿.docx', 120, null);
      d.attach('', [dummy]);
      await tester.pumpWidget(TideApp(start: Home(desk: d)));
      await tester.pumpAndSettle();
      final send = find.ancestor(
        of: find.byTooltip('发送'),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(send).onPressed, isNotNull);
      await tester.tap(find.byTooltip('移除 草稿.docx'));
      await tester.pumpAndSettle();
      expect(d.filesFor(''), isEmpty);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.tap(find.byTooltip('添加附件'));
      await tester.pumpAndSettle();
      expect(find.text('选择文件'), findsOneWidget);
      expect(find.text('从相册选择'), findsOneWidget);
      expect(find.text('拍照'), findsOneWidget);
    },
  );
  testWidgets('file card taps distinguish preview and save', (tester) async {
    final file = SessionFile.example('示例.md', Uint8List(60));
    final actions = <bool>[];
    await tester.pumpWidget(
      TideApp(
        start: Scaffold(
          body: FileCard(file, (_, {save = false}) => actions.add(save)),
        ),
      ),
    );
    await tester.tap(find.text('示例.md'));
    await tester.tap(find.byTooltip('下载 示例.md'));
    expect(actions, [false, true]);
  });
}
