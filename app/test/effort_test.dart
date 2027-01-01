import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/alerts.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/home.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier;

class NativeEffort extends FixtureCarrier {
  String? level;
  String? saved;
  bool reject = false;
  @override
  Future<r.RpcResult> call(
    String endpoint,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    const base = {'provider': 'deepseek', 'model': 'flash'};
    args[endpoint] = params;
    if (endpoint == 'tideMobile/models' &&
        (params['request'] as Map)['engine'] == 'dsh') {
      return r.RpcOk({
        'efforts': [saved],
      });
    }
    if (endpoint == 'models/catalog') {
      return const r.RpcOk({
        'default': {...base, 'reasoningEffort': 'high'},
        'groups': [
          {
            'id': 'deepseek',
            'name': 'DeepSeek',
            'models': [
              {
                'id': 'flash',
                'name': 'Flash',
                'reasoning': {
                  'defaultEffort': 'high',
                  'efforts': [
                    {'id': 'off', 'name': 'Off'},
                    {'id': 'high', 'name': 'High'},
                    {'id': 'max', 'name': 'Max'},
                  ],
                },
              },
            ],
          },
        ],
      });
    }
    if (endpoint == 'session/selectModel') {
      if (!reject) level = (params['request'] as Map)['reasoningEffort'];
      return r.RpcOk({
        'selected': {...base, 'reasoningEffort': level},
      });
    }
    if (endpoint == 'session/projections') {
      return r.RpcOk({
        'values': {
          'modelSelection': {
            'next': {...base, 'reasoningEffort': level},
          },
        },
      });
    }
    return super.call(endpoint, params, timeout: timeout);
  }
}

void main() {
  test(
    'native model and effort must be advertised, confirmed, and rechecked before send',
    () async {
      final carrier = NativeEffort();
      final client = await r.DshClient.connectCarrier(carrier);
      final desk = Desk('sample', client: client);
      addTearDown(() async {
        desk.dispose();
        await client.close();
      });
      final flash = (await desk.models('dsh')).single;
      expect(flash.efforts.keys, ['off', 'high', 'max']);
      expect(flash.defaultEffort, 'high');
      expect(desk.nativeDefault!.effort, 'high');
      await expectLater(
        desk.configureNew('a', 'dsh', flash.withEffort('xhigh')),
        throwsA(isA<Issue>()),
      );
      expect(carrier.args.containsKey('session/selectModel'), false);
      await desk.configureNew('a', 'dsh', flash.withEffort('max'));
      expect(carrier.args['session/selectModel']!['request'], {
        'sessionId': 'a',
        'provider': 'deepseek',
        'model': 'flash',
        'reasoningEffort': 'max',
      });
      expect(desk.sessionModels['a']!.effortLabel, '最高');
      final before = desk.sessionModels['a'];
      carrier.level = 'off';
      await expectLater(
        desk.send('a', 'draft', 'dsh', model: before, existing: true),
        throwsA(isA<Issue>()),
      );
      expect(carrier.args.containsKey('session/prompt'), false);
      expect(desk.sessionModels['a']!.effort, 'off');
      carrier.reject = true;
      await expectLater(
        desk.configureSession('a', 'dsh', flash.withEffort('high')),
        throwsA(isA<Issue>()),
      );
      carrier.reject = false;
      await desk.configureSession(
        'a',
        'dsh',
        flash.withEffort(null, reset: true),
      );
      expect(
        (carrier.args['session/selectModel']!['request'] as Map).containsKey(
          'reasoningEffort',
        ),
        false,
      );
    },
  );
  test(
    'DSH uses provider-scoped saved levels, then defaults, without changing a confirmed session',
    () async {
      final carrier = NativeEffort()..saved = 'off';
      final client = await r.DshClient.connectCarrier(carrier);
      final desk = Desk('test', client: client)..togetherReady = true;
      addTearDown(() async {
        desk.dispose();
        await client.close();
      });
      final row = (await desk.models('dsh')).single;
      expect(row.rememberedEffort, 'off');
      expect(row.preferredEffort(null), 'off');
      expect(row.preferredEffort(row.withEffort('max')), 'max');
      expect(row.preferredEffort(row.withEffort(null, reset: true)), isNull);
      expect((carrier.args['tideMobile/models']!['request'] as Map)['native'], [
        {'id': 'flash', 'provider': 'deepseek'},
      ]);
      carrier.saved = 'retired';
      final fresh = (await desk.models('dsh')).single;
      expect(fresh.rememberedEffort, isNull);
      expect(fresh.preferredEffort(null), 'high');
      expect(carrier.args.containsKey('session/selectModel'), false);
    },
  );

  test(
    'Together effort changes use one command and a verified receipt, reset leaves the model in place',
    () async {
      final lines = <String>[];
      String? level;
      bool ignore = false;
      final together = Together((name, args) async {
        if (name == 'commands/execute') {
          final line = args['line'] as String;
          lines.add(line);
          if (!ignore) {
            level = line.endsWith('@native') ? null : line.split(' ').last;
          }
          return {
            'result': {'kind': 'success'},
          };
        }
        return {
          'values': {
            'federatedHarness': {
              'selected': {
                'harness': 'codex',
                'model': 'main',
                'effort': level,
              },
              'providers': [
                {'id': 'codex'},
              ],
            },
          },
        };
      });
      for (final invalid in ['', '@native', 'high plan', 'x\ny']) {
        await expectLater(
          together.select('x', 'codex', model: 'main', effort: invalid),
          throwsA(isA<Issue>()),
        );
      }
      expect(lines, isEmpty);
      expect(
        (await together.select(
          'x',
          'codex',
          model: 'main',
          effort: 'xhigh',
        )).effort,
        'xhigh',
      );
      await together.select('x', 'codex', model: 'main', effort: 'xhigh');
      expect(lines, ['/harness codex main xhigh']);
      await together.select('x', 'codex', model: 'main', resetEffort: true);
      expect(lines.last, '/harness codex main @native');
      ignore = true;
      await expectLater(
        together.select('x', 'codex', model: 'main', effort: 'low'),
        throwsA(isA<Issue>()),
      );
    },
  );
  test('the external catalog only offers levels returned for each model', () {
    final rows = LaunchModel.external('antigravity', {
      'available': true,
      'models': [
        {
          'id': 'a',
          'reasoningEfforts': [
            {'id': 'low'},
            {'id': 'high'},
            {'id': 'bad option'},
            {'id': '@native'},
          ],
          'defaultReasoningEffort': 'bogus',
        },
        {'id': 'b'},
      ],
    });
    expect(rows.first.efforts.keys, ['low', 'high']);
    expect(rows.first.defaultEffort, isNull);
    expect(rows.last.efforts, isEmpty);
    expect(rows.first.withEffort('high').key, rows.first.key);
  });
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.pump();
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<SampleDesk> open(
    WidgetTester t, {
    bool existing = false,
    TideAlerts? hub,
  }) async {
    final d = SampleDesk(alerts: hub);
    t.view.physicalSize = const Size(320, 680);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      TideApp(
        start: existing ? Chat(desk: d, initial: 'garden') : Home(desk: d),
      ),
    );
    await t.pumpAndSettle();
    return d;
  }

  final selector = find.byKey(const ValueKey('选择模型'));
  testWidgets(
    'existing conversation edits effort without creating a handoff or losing a draft',
    (t) async {
      final d = await open(t, existing: true);
      await t.enterText(find.byType(TextField), '保留这条');
      await tap(t, selector);
      await tap(t, find.text('思考强度').first);
      expect(find.text('极高'), findsOneWidget);
      await tap(t, find.text('极高'));
      expect(d.sessionModels['garden']?.effort, 'xhigh');
      expect(d.changes['garden'], isNull);
      expect(d.drafts['garden'], '保留这条');
      expect(t.widget<Text>(find.text('GPT-5.4')).maxLines, 1);
      await tap(t, selector);
      await tap(t, find.text('思考 · 极高'));
      await tap(t, find.widgetWithText(ChoiceChip, '默认'));
      expect(d.sessionModels['garden']!.effort, isNull);
      expect(d.newModel, isNull);
    },
  );
  testWidgets(
    'new chat can select model with effort, fixed models have no control',
    (t) async {
      final d = await open(t);
      await tap(t, selector);
      await tap(t, find.text('思考强度').first);
      await tap(t, find.widgetWithText(ChoiceChip, 'Claude Code'));
      expect(find.text('思考强度'), findsNothing);
      expect(find.text('最高'), findsNothing);
      await tap(t, find.widgetWithText(ChoiceChip, 'DeepSeek Harness'));
      await tap(t, find.text('思考强度').first);
      await tap(t, find.text('最高'));
      expect(d.newModel!.effort, 'max');
      expect(d.newModel!.engine, 'dsh');
      await t.enterText(find.byType(TextField), '验证');
      await tap(t, find.byTooltip('发送'));
      await tap(t, find.byKey(const ValueKey(('workspace', '1'))));
      final chat = t.widget<Chat>(find.byType(Chat));
      expect(d.sessionModels[chat.initial]!.effort, 'max');
    },
  );
  testWidgets(
    'settings align single-line labels without shrinking the notification help target',
    (t) async {
      final hub = TideAlerts(r.MemorySecretStore(), 'qa');
      final desk = await open(t, hub: hub);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await tap(t, find.text('潮信'));
      final help = find.byKey(const ValueKey('alert-help'));
      final labels = [
        '消息通知',
        '合并重复会话',
        '关于潮信',
      ].map((s) => find.text(s)).toList();
      for (final scale in [1.0, 1.8]) {
        t.view.physicalSize = const Size(390, 844);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        await t.pumpAndSettle();
        final boxes = labels.map(t.getRect).toList();
        expect(boxes.map((r) => r.left).toSet(), hasLength(1));
        final y = boxes.map((r) => r.center.dy).toList();
        expect(y[1] - y[0], closeTo(y[2] - y[1], .01));
        expect(t.getSize(help).shortestSide, greaterThanOrEqualTo(48));
        await tap(t, help);
        final note = find.textContaining('系统挂起潮信');
        expect(t.getRect(note).left, boxes.first.left);
        await tap(t, help);
        expect(labels.map(t.getRect), boxes);
      }
      await t.pumpWidget(const SizedBox());
      desk.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
  testWidgets(
    'notification help never toggles permission; errors remain visible when collapsed',
    (t) async {
      final hub = TideAlerts(r.MemorySecretStore(), 'qa');
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(TideAlerts.channel, (call) async {
        calls.add(call);
        return false;
      });
      addTearDown(() {
        hub.dispose();
        messenger.setMockMethodCallHandler(TideAlerts.channel, null);
      });
      await open(t, hub: hub);
      await tap(t, find.text('潮信'));
      final help = find.byKey(const ValueKey('alert-help'));
      final explanation = find.textContaining('系统挂起潮信');
      expect(explanation, findsNothing);
      await tap(t, help);
      expect(explanation, findsOneWidget);
      await tap(t, help);
      expect(explanation, findsNothing);
      expect(calls, isEmpty);
      await tap(t, find.byKey(const ValueKey('alert-switch')));
      expect(calls.single.method, 'request');
      expect(find.textContaining('请在系统设置中'), findsOneWidget);
    },
  );
}
