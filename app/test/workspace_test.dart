import 'dart:io';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/alerts.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/host_preferences.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/outgoing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier;

const _one = r.Workspace(
  workspaceId: 'one',
  title: '项目',
  path: '/code/one',
  sessionIds: [],
);
const _two = r.Workspace(
  workspaceId: 'two',
  title: '资料',
  path: '/code/two',
  sessionIds: [],
);

class _Carrier extends FixtureCarrier {
  bool failPrompt = false, deleted = false;
  final creates = <Object?>[];
  int sends = 0;
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    if (endpoint == 'session/create') {
      creates.add(params['request']);
      if (deleted) {
        return const r.RpcError(
          r.DshRemoteException('workspace/not-found', 'deleted'),
        );
      }
    }
    if (endpoint == 'session/prompt') {
      sends++;
      if (failPrompt) throw const r.DshTransportException('unconfirmed');
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  HostPreferences preferences(
    r.SecretStore store, {
    String account = 'one',
    String origin = 'https://example.org',
    String computer = 'mac',
    String name = '电脑',
  }) => HostPreferences(
    store,
    r.RemoteUser(
      account: account,
      deviceId: 'mobile',
      provider: 'github',
      serverUrl: Uri.parse(origin),
    ),
    r.RemoteHost(
      id: computer,
      name: name,
      platform: 'darwin',
      online: true,
      trust: r.RemoteHostTrust.pinned,
    ),
  );

  test(
    'same host and account restore an ID across renames, never across accounts, servers or hosts',
    () async {
      final store = r.MemorySecretStore();
      final original = preferences(store);
      await original.saveWorkspace('two');
      final restored = preferences(store, name: '改名后');
      expect(await restored.readWorkspace(), 'two');
      final d = Desk('test', lastWorkspace: await restored.readWorkspace());
      addTearDown(d.dispose);
      expect(d.newProject, isNull);
      d.spaces = [_one, _two];
      expect(d.newProject, 'two');
      expect(await preferences(store, computer: 'pc').readWorkspace(), isNull);
      expect(await preferences(store, account: 'two').readWorkspace(), isNull);
      expect(
        await preferences(store, origin: 'https://other.org').readWorkspace(),
        isNull,
      );
      final alerts = await TideAlerts.connect(restored);
      expect(alerts.enabled, false);
      alerts.dispose();
    },
  );

  test(
    'a sole valid workspace is preselected unless a saved one was removed',
    () {
      const invalid = r.Workspace(
        workspaceId: ' ',
        title: '无效',
        path: '',
        sessionIds: [],
      );
      final first = Desk('test')..spaces = [invalid, _one];
      final previous = Desk('test', lastWorkspace: 'two')..spaces = [_one];
      addTearDown(first.dispose);
      addTearDown(previous.dispose);
      expect(first.newProject, 'one');
      expect(first.spaces, [_one]);
      expect(previous.newProject, isNull);
      expect(previous.projectMissing, true);
      first.spaces = [_one, _two];
      expect(first.newProject, 'one');
      first.spaces = [_two];
      expect(first.newProject, isNull);
      expect(first.projectMissing, true);
    },
  );

  test(
    'validate workspace before RPC and remember only the first accepted prompt, including a retry',
    () async {
      final transport = _Carrier();
      final client = await r.DshClient.connectCarrier(transport);
      final saved = <String>[];
      final d = Desk(
        'test',
        client: client,
        saveWorkspace: (id) async => saved.add(id),
      );
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      await expectLater(d.create('one'), throwsA(isA<Issue>()));
      d.spaces = [_one, _two];
      for (final invalid in ['', ' ', 'missing']) {
        await expectLater(d.create(invalid), throwsA(isA<Issue>()));
      }
      expect(transport.creates, isEmpty);
      final id = await d.create('two');
      expect(transport.creates.single, {'workspaceId': 'two'});
      expect(saved, isEmpty);
      transport.failPrompt = true;
      await expectLater(
        d.send(id, '消息', null),
        throwsA(isA<r.DshTransportException>()),
      );
      expect(saved, isEmpty);
      transport.failPrompt = false;
      await d.send(id, '消息', null, existing: true);
      await d.send(id, '继续', null, existing: true);
      expect(saved, ['two']);
      expect(transport.sends, 3);
    },
  );

  test(
    'a failed preference write cannot make an accepted prompt look unsent',
    () async {
      final transport = _Carrier();
      final client = await r.DshClient.connectCarrier(transport);
      final d = Desk(
        'test',
        client: client,
        saveWorkspace: (_) async => throw StateError('storage'),
      )..spaces = [_one];
      addTearDown(() async {
        d.dispose();
        await client.close();
      });
      final id = await d.create('one');
      await d.send(id, '一次', null);
      expect(transport.sends, 1);
      expect(d.receipts(id), hasLength(1));
    },
  );

  final folder = find.byKey(const ValueKey('选择新会话工作区'));
  final filter = find.byKey(const ValueKey('workspace-filter'));
  final send = find.byTooltip('发送');
  Finder row(String id) => find.byKey(ValueKey(('workspace', id)));

  Future<void> mount(WidgetTester t, Desk d, {double width = 390}) async {
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(TideApp(start: Home(desk: d)));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.pump();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets(
    'the filter never clears or redirects text or file drafts; composer edits only the destination',
    (t) async {
      final d = SampleDesk();
      await mount(t, d);
      await tap(t, filter);
      await tap(t, row('1'));
      expect(d.newProject, '1');
      await tap(t, filter);
      await tap(t, find.text('全部工作区').last);
      expect(d.newProject, '1');
      await tap(t, folder);
      expect(find.text('电脑默认目录'), findsNothing);
      await tap(t, row('2'));
      expect(
        find.descendant(of: filter, matching: find.text('全部工作区')),
        findsOneWidget,
      );
      await t.enterText(find.byType(TextField), '暂存');
      await tap(t, filter);
      await tap(t, row('1'));
      expect(d.newProject, '2');
      expect(d.drafts[''], '暂存');
      await t.enterText(find.byType(TextField), '');
      final file = DraftFile(File('not-used'), '资料.docx', 23, null);
      d.attach('', [file]);
      await t.pumpAndSettle();
      await tap(t, filter);
      await tap(t, row('1'));
      expect(d.newProject, '2');
      expect(d.filesFor(''), [file]);
      d.unattach('', file);
      await t.enterText(find.byType(TextField), '发到随笔');
      await tap(t, send);
      expect(d.topics.first.folder, '随笔');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        find.descendant(of: filter, matching: find.text('Garden')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'canceling a first send preserves the draft; picking a row submits exactly once',
    (t) async {
      final d = SampleDesk();
      final count = d.topics.length;
      await mount(t, d, width: 320);
      expect(find.bySemanticsLabel('选择新会话工作区'), findsOneWidget);
      await t.enterText(find.byType(TextField), '第一条');
      await t.pump();
      final button = t.getCenter(send);
      await t.tapAt(button);
      await t.tapAt(button);
      await t.pumpAndSettle();
      expect(find.text('选择工作区并发送'), findsOneWidget);
      expect(d.topics, hasLength(count));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(d.drafts[''], '第一条');
      expect(d.newProject, isNull);
      await tap(t, send);
      final target = t.getCenter(row('1'));
      await t.tapAt(target);
      await t.tapAt(target);
      await t.pumpAndSettle();
      expect(find.byType(Chat), findsOneWidget);
      expect(d.topics, hasLength(count + 1));
      expect(d.lines(d.topics.first.id).where((s) => s == '第一条'), hasLength(1));
      expect(d.drafts, isEmpty);
    },
  );

  testWidgets(
    'a deletion cannot retarget a draft and an open picker tracks the desktop',
    (t) async {
      final d = SampleDesk()..newProject = '1';
      final count = d.topics.length;
      await mount(t, d);
      await t.enterText(find.byType(TextField), '选完再发');
      d.spaces = [d.spaces.last];
      d.emit();
      await t.pumpAndSettle();
      expect(find.text('重新选择'), findsOneWidget);
      await tap(t, send);
      expect(find.textContaining('原工作区已不可用'), findsOneWidget);
      expect(row('1'), findsNothing);
      expect(row('2'), findsOneWidget);
      d.spaces = [];
      d.emit();
      await t.pumpAndSettle();
      expect(row('2'), findsNothing);
      expect(find.textContaining('添加工作区'), findsOneWidget);
      expect(d.drafts[''], '选完再发');
      expect(d.topics, hasLength(count));
      d.spaces = [_one];
      d.emit();
      await t.pumpAndSettle();
      await tap(t, row('one'));
      expect(d.topics.first.folder, '项目');
      expect(d.topics, hasLength(count + 1));
    },
  );

  testWidgets(
    'a live workspace change before first send requires a deliberate new destination',
    (t) async {
      final transport = _Carrier();
      final client = await r.DshClient.connectCarrier(transport);
      final store = r.MemorySecretStore();
      final profile = preferences(store);
      final d = Desk(
        'test',
        client: client,
        saveWorkspace: profile.saveWorkspace,
      )..start();
      await t.pump(const Duration(milliseconds: 50));
      await mount(t, d);
      expect(d.newProject, 'work');
      await t.enterText(find.byType(TextField), '发往新项目');
      transport.link.push('workspace/follow', {
        'type': 'upsert',
        'workspace': {
          'workspaceId': 'two',
          'title': '项目二',
          'path': '/code/two',
          'sessionIds': [],
        },
      });
      transport.link.push('workspace/follow', {
        'type': 'remove',
        'workspaceId': 'work',
      });
      await t.pumpAndSettle();
      expect(d.newProject, isNull);
      await tap(t, send);
      expect(transport.creates, isEmpty);
      expect(await profile.readWorkspace(), isNull);
      await t.tap(row('two'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 480));
      expect(transport.creates, [
        {'workspaceId': 'two'},
      ]);
      expect(transport.sends, 1);
      expect((transport.args['session/prompt']!['request'] as Map)['content'], [
        {'type': 'text', 'text': '发往新项目'},
      ]);
      expect(await profile.readWorkspace(), 'two');
      expect(find.byType(Chat), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      d.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'real client handles workspace removal between baseline and creation without losing the draft',
    (t) async {
      final transport = _Carrier()..deleted = true;
      final client = await r.DshClient.connectCarrier(transport);
      final d = Desk('test', client: client)..start();
      await t.pump(const Duration(milliseconds: 50));
      await mount(t, d);
      expect(d.newProject, 'work');
      await t.enterText(find.byType(TextField), '保留');
      await tap(t, send);
      expect(transport.creates.single, {'workspaceId': 'work'});
      expect(transport.sends, 0);
      expect(d.drafts[''], '保留');
      expect(d.projectMissing, true);
      expect(find.textContaining('工作区已不可用'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      d.dispose();
      await client.close();
      await t.pump(const Duration(seconds: 1));
    },
  );
}
