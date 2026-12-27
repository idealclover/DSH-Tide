import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/next_step.dart';
import 'package:dsh_tide/favorites.dart';
import 'package:dsh_tide/tools_view.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<SampleDesk> home(WidgetTester tester, {bool narrow = false}) async {
    tester.view.physicalSize = narrow
        ? const Size(320, 650)
        : const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = SampleDesk();
    await tester.pumpWidget(TideApp(start: Home(desk: d)));
    await tester.pumpAndSettle();
    return d;
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  final picker = find.byKey(const ValueKey('选择模型'));

  test('favorites are a read-only snapshot, scoped by agent and provider', () {
    const p = LaunchModel('dsh', 'shared', 'Base', provider: 'one');
    const b = LaunchModel('dsh', 'shared', 'Base', provider: 'two');
    const c = LaunchModel('codex', 'shared', 'Base');
    final upstream = [p, c, b, p];
    final f = ModelFavorites(upstream);
    upstream.clear();
    expect(f.visible(['dsh', 'codex']), [p, c, b]);
    expect(f.visible(['dsh']), [p, b]);
    expect(() => f.visible(['codex']).clear(), throwsUnsupportedError);
    expect(f.visible([]), isEmpty);
  });

  testWidgets('adjacent selectors and a single-line model default on a phone', (
    tester,
  ) async {
    await home(tester);
    final folder = find.byKey(const ValueKey('选择新会话工作区'));
    expect(
      tester.getTopLeft(folder).dx - tester.getTopRight(picker).dx,
      inInclusiveRange(8, 16),
    );
    await tap(tester, picker);
    expect(tester.widget<Text>(find.text('默认模型')).maxLines, 1);
    expect(find.textContaining('的默认模型'), findsNothing);
    expect(find.byTooltip('收藏 DeepSeek V4 Flash'), findsNothing);
  });

  test(
    'local suggestions use pins, activity and drafts, exclude pending and current',
    () {
      final d = SampleDesk();
      final steps = nextSteps(d, d.topics);
      expect(steps.first.topic.id, 'week');
      expect(steps.any((s) => s.topic.id == 'garden'), isFalse);
      d.drafts['sound'] = '...';
      expect(nextSteps(d, d.topics).first.topic.id, 'sound');
      expect(nextSteps(d, d.topics, current: 'sound').first.topic.id, 'week');
      d.pinned.clear();
      d.drafts.clear();
      d.feed.records.clear();
      d.visited('align');
      expect(nextSteps(d, d.topics).first.topic.id, 'align');
      expect(nextSteps(d, []), isEmpty);
    },
  );
  testWidgets('a frequent pairing only prefills the composer and never sends', (
    tester,
  ) async {
    final d = await home(tester);
    final option = find.text('在 Garden 用 Codex 新建会话');
    for (var i = 0; i < 5 && option.evaluate().isEmpty; i++) {
      await tap(tester, find.byTooltip('换一条建议'));
    }
    expect(option, findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('next-action')));
    expect(d.newAgent, 'codex');
    expect(d.newProject, '1');
    expect(d.topics, hasLength(10));
    expect(find.byType(Chat), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
      true,
    );
    await tester.enterText(find.byType(TextField), '写到一半');
    await tester.pumpAndSettle();
    expect(option, findsNothing);
    expect(d.drafts[''], '写到一半');
  });

  testWidgets(
    'pin suggestion resumes the intended conversation and can be replaced',
    (tester) async {
      final d = await home(tester);
      expect(find.text('接下来'), findsOneWidget);
      final action = find.byKey(const ValueKey('next-action'));
      expect(
        tester.getCenter(action).dy,
        greaterThan(tester.getCenter(find.text('相册首页用哪种布局？')).dy),
      );
      expect(
        tester.getCenter(action).dy,
        lessThan(tester.getCenter(find.text('最近')).dy),
      );
      final title = find.byKey(const ValueKey('next-title'));
      final text = tester.widget<Text>(title);
      expect(text.data, '整理这周的开源项目动态');
      expect(text.maxLines, 1);
      expect(text.softWrap, false);
      expect(text.overflow, TextOverflow.ellipsis);
      await tap(tester, find.byTooltip('换一条建议'));
      expect(tester.widget<Text>(title).data, isNot(text.data));
      expect(d.topics, hasLength(10));
      await tap(tester, action);
      expect(find.byType(Chat), findsOneWidget);
      expect(tester.widget<Chat>(find.byType(Chat)).initial, isNot('garden'));
    },
  );
  testWidgets('inbox tabs suggest only sessions in the active scope', (
    tester,
  ) async {
    final d = await home(tester);
    final title = find.byKey(const ValueKey('next-title'));
    await tap(tester, find.text('未读 2'));
    final unread = tester.widget<Text>(title).data;
    expect(
      d.topics.where((t) => d.state(t.id).unread).map((t) => t.title),
      contains(unread),
    );
    await tap(tester, find.text('进行中'));
    expect(tester.widget<Text>(title).data, '检查深色模式下的对比度');
    await tap(tester, find.text('全部工作区'));
    await tap(tester, find.text('随笔').last);
    expect(title, findsNothing);
    expect(find.text('相册首页用哪种布局？'), findsOneWidget);
  });
  testWidgets('a long agent label never hides the new session workspace', (
    tester,
  ) async {
    final d = await home(tester, narrow: true);
    d.newAgent = 'antigravity';
    d.newProject = '1';
    d.emit();
    await tester.pumpAndSettle();
    final folder = find.byKey(const ValueKey('选择新会话工作区'));
    final name = find.descendant(of: folder, matching: find.text('Garden'));
    expect(name, findsOneWidget);
    expect(tester.getSize(name).width, greaterThan(42));
  });

  testWidgets('swipe up fills the list, tab stays visible and draft returns', (
    tester,
  ) async {
    final d = await home(tester);
    await tester.enterText(find.byType(TextField), '还没发');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('session-scroll'));
    await tester.drag(list, const Offset(0, -380));
    await tester.pumpAndSettle();
    expect(find.text('接下来').hitTestable(), findsNothing);
    expect(find.text('最近').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.text('最近')).dy, lessThan(48));
    expect(picker, findsNothing);
    expect(d.drafts[''], '还没发');
    await tester.tap(find.text('最近'));
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(find.text('还没发'), findsOneWidget);
  });
  testWidgets(
    'one picker filters unavailable agents, supports favorites and re-checks models',
    (tester) async {
      final d = await home(tester);
      d.enabled
        ..clear()
        ..add('codex');
      d.emit();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filter-antigravity')), findsNothing);
      expect(find.byKey(const ValueKey('filter-claude')), findsNothing);
      expect(find.byKey(const ValueKey('选择 Agent')), findsNothing);
      await tap(tester, picker);
      expect(find.widgetWithText(ChoiceChip, 'Antigravity CLI'), findsNothing);
      expect(find.byTooltip('收藏 DeepSeek V4 Flash'), findsNothing);
      expect(find.byIcon(Icons.star_border_rounded), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, '收藏'));
      expect(find.text('Gemini 3 Pro'), findsNothing);
      expect(find.text('DeepSeek V4 Flash'), findsNothing);
      await tap(tester, find.text('GPT-5.4'));
      expect(d.newAgent, 'codex');
      expect(d.newModel?.id, 'gpt-5.4');
      expect(d.topics, hasLength(10));
      expect(d.favorites.single.id, 'gpt-5.4');
    },
  );
  testWidgets('a retired favorite is checked against the live catalog', (
    tester,
  ) async {
    final d = SampleDesk(
      initialFavorites: const [LaunchModel('codex', 'retired', '旧模型')],
    );
    await tester.pumpWidget(TideApp(start: Home(desk: d)));
    await tester.pumpAndSettle();
    await tap(tester, picker);
    await tap(tester, find.widgetWithText(ChoiceChip, '收藏'));
    await tap(tester, find.text('旧模型'));
    expect(find.textContaining('收藏的模型已变化'), findsOneWidget);
    expect(d.newModel, isNull);
  });
  testWidgets(
    'existing session switches model and agent, preserving both drafts and the home selection',
    (tester) async {
      final d = await home(tester, narrow: true);
      await tester.enterText(find.byType(TextField), '首页草稿');
      await tap(tester, find.text('给博客加一个相册页'));
      await tap(tester, find.byTooltip('会话操作'));
      expect(find.text('切换 Agent'), findsNothing);
      expect(find.byIcon(Icons.mark_chat_unread_outlined), findsOneWidget);
      await tap(tester, find.text('置顶会话'));
      expect(d.pinned.contains('garden'), true);
      await tester.enterText(find.byType(TextField), '会话草稿');
      await tap(tester, picker);
      await tap(tester, find.text('GPT-5.4 mini'));
      expect(d.sessionModels['garden']?.id, 'gpt-5.4-mini');
      expect(d.drafts['garden'], '会话草稿');
      expect(d.newModel, isNull);
      await tap(tester, picker);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Antigravity CLI'));
      expect(d.selected['garden'], 'codex');
      await tap(tester, find.text('Gemini 3 Flash'));
      expect(d.selected['garden'], 'antigravity');
      expect(d.drafts[''], '首页草稿');
      await tap(tester, find.byTooltip('发送'));
      expect(
        d.history['garden']!.last,
        contains('Antigravity CLI · Gemini 3 Flash'),
      );
      expect(d.newAgent, isNull);
      expect(d.drafts[''], '首页草稿');
    },
  );
  testWidgets('tool summary is quiet even when individual steps fail', (
    tester,
  ) async {
    final calls = [
      for (final status in [
        r.ToolStatus.failed,
        r.ToolStatus.cancelled,
        r.ToolStatus.denied,
      ])
        r.ToolChatItem(
          callId: status.name,
          name: 'read_file',
          arguments: '{}',
          status: status,
        ),
    ];
    await tester.pumpWidget(
      TideApp(start: Scaffold(body: WorkSummary(WorkBlock(calls)))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('未完成'), findsNothing);
    await tap(tester, find.text('执行过程 · 3 次工具调用'));
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('已取消'), findsOneWidget);
    expect(find.text('已拒绝'), findsOneWidget);
  });
}
