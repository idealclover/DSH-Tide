import 'package:dsh_tide/about.dart';
import 'package:dsh_tide/adaptive.dart';
import 'package:dsh_tide/entrance.dart';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/home.dart';
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/connect.dart';

void main() {
  // The same title may also be shown as the current recommendation.
  Finder sessionTitle(String title) =>
      find.descendant(of: find.byType(SliverList), matching: find.text(title));

  Future<SampleDesk> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    final d = SampleDesk();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TideApp(
        start: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(
              ctx,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Home(desk: d),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return d;
  }

  testWidgets('unread → open → mark unread → filter', (tester) async {
    final d = await open(tester);
    expect(find.text('未读 2'), findsOneWidget);
    await tester.tap(find.text('未读 2'));
    await tester.pumpAndSettle();
    await tester.tap(sessionTitle('周末的松阳骑行路线'));
    await tester.pumpAndSettle();
    expect(d.state('note').unread, isFalse);
    await tester.tap(find.byTooltip('会话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标为未读并返回'));
    await tester.pumpAndSettle();
    expect(d.state('note').unread, isTrue);
    expect(sessionTitle('周末的松阳骑行路线'), findsOneWidget);
  });
  testWidgets('task opens original chat and answers once', (tester) async {
    final d = await open(tester);
    await tester.tap(find.text('相册首页用哪种布局？'));
    await tester.pumpAndSettle();
    expect(find.byType(Answers), findsOneWidget);
    expect(find.text('按时间排列'), findsOneWidget);
    expect(d.requests, hasLength(1));
    final custom = find.byType(TextField).last;
    await tester.enterText(custom, '保留我自填的文字');
    await tester.pumpAndSettle();
    await tester.tap(find.text('按时间排列'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自己填写'));
    await tester.pumpAndSettle();
    expect(find.text('保留我自填的文字'), findsOneWidget);
    await tester.tap(find.text('按地点分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交回答'));
    await tester.pumpAndSettle();
    expect(d.requests, isEmpty);
    expect(d.lines('garden')[2], '按地点分组');
    expect(find.text('按地点分组'), findsOneWidget);
  });
  testWidgets(
    'pending title above body, closed sheet stays closed on sync, same tap reopens in split',
    (tester) async {
      final d = await open(tester, size: const Size(820, 720));
      final header = find.byKey(const ValueKey('request-title'));
      final body = find.byKey(const ValueKey('request-body'));
      final title = tester.widget<Text>(header);
      expect(title.data, contains('给博客加一个相册页'));
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(
        tester.getTopLeft(header).dy,
        lessThan(tester.getTopLeft(body).dy),
      );
      expect(
        tester.getTopLeft(header).dy,
        closeTo(tester.getTopLeft(find.text('待回复')).dy, 1),
      );
      await tester.tap(find.text('待回复'));
      await tester.pumpAndSettle();
      expect(find.byType(Answers), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      d.emit();
      await tester.pumpAndSettle();
      expect(find.byType(Answers), findsNothing);
      final card = find.byKey(const ValueKey('chat-request'));
      expect(
        tester.getTopLeft(card).dx - tester.getTopLeft(find.byType(Chat)).dx,
        closeTo(12, 1),
      );
      expect(
        tester.getBottomLeft(card).dy,
        lessThan(tester.getTopLeft(find.byType(TextField)).dy - 8),
      );
      final left = find.byKey(const ValueKey('list-pane'));
      await tester.tap(find.descendant(of: left, matching: find.text('待回复')));
      await tester.pumpAndSettle();
      expect(find.byType(Answers), findsOneWidget);
      expect(d.requests, hasLength(1));
    },
  );

  testWidgets('withdrawn request does not open another question instead', (
    tester,
  ) async {
    final d = await open(tester);
    await tester.tap(find.text('相册首页用哪种布局？'));
    d.requests.clear();
    d.emit();
    await tester.pumpAndSettle();
    expect(find.byType(Chat), findsOneWidget);
    expect(find.byType(Answers), findsNothing);
    expect(find.byKey(const ValueKey('chat-request')), findsNothing);
  });

  testWidgets(
    'the full inbox targets the selected question without a second tap',
    (tester) async {
      final d = await open(tester);
      for (final label in ['要加一段说明吗？', '需要显示拍摄日期吗？']) {
        final q = r.UserQuestionRequest(
          eventId: label,
          sessionId: 'garden',
          questions: [
            r.UserQuestion(
              id: 'detail',
              question: label,
              options: const [r.QuestionOption('是', null)],
            ),
          ],
        );
        d.requests.add(Task('garden', label, request: q));
      }
      d.emit();
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部 3 项请求'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('需要显示拍摄日期吗？'));
      await tester.pumpAndSettle();
      expect(find.byType(Answers), findsOneWidget);
      expect(
        tester.widget<Answers>(find.byType(Answers)).req.eventId,
        '需要显示拍摄日期吗？',
      );
      expect(d.requests, hasLength(3));
    },
  );

  testWidgets('reduced motion can resize and collapse the composer', (
    tester,
  ) async {
    final d = SampleDesk();
    await tester.pumpWidget(
      TideApp(
        start: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: Home(desk: d),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '一行\n二行\n三行');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.drag(
      find.byKey(const ValueKey('session-scroll')),
      const Offset(0, -350),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(d.drafts[''], '一行\n二行\n三行');
  });

  testWidgets('long press separates the workspace, owner and current agent', (
    tester,
  ) async {
    final d = await open(tester, size: const Size(320, 680), scale: 1.3);
    Future<void> check(
      String id,
      String workspace,
      String owner,
      String executor,
    ) async {
      final item = find.byKey(ValueKey(id));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.longPress(item);
      await tester.pumpAndSettle();
      final facts = find.byKey(const ValueKey('session-facts'));
      Finder cell(String label) =>
          find.descendant(of: facts, matching: find.text(label));
      expect(cell(workspace), findsOneWidget);
      final folder = find.descendant(
        of: find.byKey(const ValueKey('fact-工作区')),
        matching: find.byType(Icon),
      );
      final badge = find.descendant(
        of: find.byKey(const ValueKey('fact-会话归属')),
        matching: find.byType(Image),
      );
      expect(
        tester.getCenter(folder).dx,
        closeTo(tester.getCenter(badge).dx, .5),
      );
      expect(
        tester.getSize(folder).width / tester.getSize(badge).width,
        inInclusiveRange(.5, .65),
      );
      final start = tester.getTopLeft(cell(workspace)).dx;
      for (final (name, value) in [
        ('工作区', workspace),
        ('会话归属', owner),
        ('执行助手', executor),
      ]) {
        final text = find.descendant(
          of: find.byKey(ValueKey('fact-$name')),
          matching: find.text(value),
        );
        expect(text, findsOneWidget);
        expect(tester.getTopLeft(text).dx, closeTo(start, .5));
        expect(
          tester.getCenter(cell(name)).dy,
          closeTo(tester.getCenter(text).dy, 1),
        );
        expect(
          tester.getTopRight(cell(name)).dx,
          lessThan(tester.getTopLeft(text).dx),
        );
      }
      expect(
        tester.getCenter(cell('会话归属')).dy,
        greaterThan(tester.getCenter(cell('工作区')).dy),
      );
      expect(
        tester.getCenter(cell('执行助手')).dy,
        greaterThan(tester.getCenter(cell('会话归属')).dy),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await check('garden', 'Garden', 'DeepSeek Harness', 'Codex');
    await check('ios', 'Garden', 'DeepSeek Harness', 'DeepSeek Harness');
    d.topics.insert(0, Topic('codex:local', '本地记录', 'GitHub', DateTime.now()));
    d.emit();
    await tester.pumpAndSettle();
    await check('codex:local', 'GitHub', 'Codex（独立会话）', 'Codex');
  });

  testWidgets('workspace + agent selection → send', (tester) async {
    final d = await open(tester);
    expect(find.byType(FloatingActionButton), findsNothing);
    await tester.tap(find.text('选择工作区'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Garden').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('沿用电脑').last);
    await tester.pumpAndSettle();
    final cliChoice = find.widgetWithText(ChoiceChip, 'Antigravity CLI');
    await tester.ensureVisible(cliChoice);
    await tester.pumpAndSettle();
    await tester.tap(cliChoice);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('default-antigravity')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '继续校对');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(d.topics.first.agent, 'antigravity');
    expect(d.topics.first.folder, 'Garden');
    expect(find.text('继续校对'), findsWidgets);
    expect(d.drafts, isEmpty);
  });
  testWidgets('composer selects a Together model before creating the chat', (
    tester,
  ) async {
    final d = await open(tester);
    final count = d.topics.length;
    await tester.enterText(find.byType(TextField), '继续做相册');
    await tester.tap(find.byKey(const ValueKey('选择模型')));
    await tester.pumpAndSettle();
    final codexChoice = find.widgetWithText(ChoiceChip, 'Codex');
    await tester.ensureVisible(codexChoice);
    await tester.pumpAndSettle();
    await tester.tap(codexChoice);
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPT-5.4 mini'));
    await tester.pumpAndSettle();
    expect(d.topics, hasLength(count));
    expect(d.newAgent, 'codex');
    expect(d.newModel?.name, 'GPT-5.4 mini');
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(find.text('选择工作区并发送'), findsOneWidget);
    expect(d.topics, hasLength(count));
    await tester.tap(find.byKey(const ValueKey(('workspace', '1'))));
    await tester.pumpAndSettle();
    expect(d.topics, hasLength(count + 1));
    expect(d.topics.first.folder, 'Garden');
    expect(d.topics.first.agent, 'codex');
    expect(d.sessionModels[d.topics.first.id]?.name, 'GPT-5.4 mini');
    expect(find.textContaining('这是 Codex · GPT-5.4 mini'), findsOneWidget);
  });
  testWidgets(
    'changing Agent clears incompatible model without losing the draft on a narrow device',
    (tester) async {
      final d = await open(tester, size: const Size(320, 640), scale: 1.35);
      await tester.enterText(find.byType(TextField), '保留草稿');
      await tester.tap(find.byKey(const ValueKey('选择模型')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DeepSeek V4 Pro'));
      await tester.pumpAndSettle();
      expect(d.newModel?.name, 'DeepSeek V4 Pro');
      await tester.tap(find.byKey(const ValueKey('选择模型')));
      await tester.pumpAndSettle();
      final cliChoice = find.widgetWithText(ChoiceChip, 'Antigravity CLI');
      await tester.ensureVisible(cliChoice);
      await tester.pumpAndSettle();
      await tester.tap(cliChoice);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('default-antigravity')));
      await tester.pumpAndSettle();
      expect(d.newModel, isNull);
      expect(d.newAgent, 'antigravity');
      expect(d.drafts[''], '保留草稿');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('inherited model never forces the computer to use DSH', (
    tester,
  ) async {
    final d = await open(tester);
    await tester.tap(find.byKey(const ValueKey('选择模型')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('沿用电脑').last);
    await tester.pumpAndSettle();
    expect(d.newModel, isNull);
    expect(d.newAgent, isNull);
  });
  testWidgets('foldable has no composer when computer access is required', (
    tester,
  ) async {
    final d = await open(tester, size: const Size(780, 760));
    d.needsAccess = true;
    d.topics = [];
    d.requests = [];
    d.emit();
    await tester.pumpAndSettle();
    expect(find.text('等待电脑授权'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('重新检查'), findsOneWidget);
  });
  testWidgets('compact + large text, search, offline draft stays', (
    tester,
  ) async {
    final d = await open(tester, size: const Size(320, 640), scale: 1.35);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '骑行');
    await tester.pumpAndSettle();
    await tester.tap(sessionTitle('周末的松阳骑行路线'));
    await tester.pumpAndSettle();
    expect(find.byType(Chat), findsOneWidget);
    await tester.enterText(find.byType(TextField), '未完成的草稿');
    d.online = false;
    d.emit();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(d.drafts['note'], '未完成的草稿');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(sessionTitle('周末的松阳骑行路线'));
    await tester.pumpAndSettle();
    expect(find.text('未完成的草稿'), findsOneWidget);
  });
  testWidgets('workspace narrows suggestions and new sessions but preserves pending questions', (
    tester,
  ) async {
    final d = await open(tester);
    await tester.tap(find.text('全部工作区'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('随笔').last);
    await tester.pumpAndSettle();
    expect(find.text('相册首页用哪种布局？'), findsOneWidget);
    expect(sessionTitle('周末的松阳骑行路线'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('随笔'), findsWidgets);
    await tester.enterText(find.byType(TextField), '游记');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(d.topics.first.folder, '随笔');
  });
  testWidgets('compact chat with keyboard, large text and a pending question', (
    tester,
  ) async {
    await open(tester, size: const Size(320, 640), scale: 1.35);
    await tester.tap(find.text('给博客加一个相册页'));
    await tester.pumpAndSettle();
    expect(find.byType(Answers), findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.enterText(find.byType(TextField), '第一行\n第二行\n第三行');
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.byTooltip('发送')).dy,
      lessThanOrEqualTo(340),
    );
  });
  testWidgets(
    'one glyph, fixed order, horizontal filtering and independent workspace action',
    (tester) async {
      final d = await open(tester);
      expect(sessionTitle('周末的松阳骑行路线'), findsOneWidget);
      expect(find.text('核对夜间模式的正文颜色'), findsNothing);
      expect(d.tasks.single.kind, '待回复');
      expect(find.text('会话来源'), findsNothing);
      final deep = find.byKey(const ValueKey('filter-dsh'));
      final codex = find.byKey(const ValueKey('filter-codex'));
      final cli = find.byKey(const ValueKey('filter-antigravity'));
      expect(tester.getCenter(deep).dx, lessThan(tester.getCenter(codex).dx));
      expect(tester.getCenter(codex).dx, lessThan(tester.getCenter(cli).dx));
      expect(
        tester.getTopRight(find.byKey(const ValueKey('workspace-filter'))).dx,
        greaterThan(368),
      );
      await tester.drag(
        find.byKey(const ValueKey('engine-rail')),
        const Offset(-228, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(cli);
      await tester.pumpAndSettle();
      expect(sessionTitle('周末的松阳骑行路线'), findsOneWidget);
      expect(find.text('给博客加一个相册页'), findsNothing);
      expect(d.newAgent, isNull);
      await tester.tap(find.text('潮信'));
      await tester.pumpAndSettle();
      expect(find.text('会话来源'), findsNothing);
      expect(find.text('阅读进度已与电脑同步'), findsNothing);
      await tester.tap(find.text('合并重复会话'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sessionTitle('周末的松阳骑行路线'), findsNWidgets(2));
      await tester.tap(sessionTitle('周末的松阳骑行路线').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('独立会话'), findsOneWidget);
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      expect(find.text('切换 Agent'), findsNothing);
    },
  );
  testWidgets(
    'tools collapse to one line, drill down to friendly command result',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('给博客加一个相册页'));
      await tester.pumpAndSettle();
      expect(find.text('执行过程 · 3 次工具调用'), findsOneWidget);
      expect(find.text('flutter test'), findsNothing);
      final label = find.text('执行过程 · 3 次工具调用');
      final before = tester.getTopLeft(label).dy;
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(find.byTooltip('会话操作'), findsOneWidget);
      expect(tester.getTopLeft(label).dy, closeTo(before, 1));
      expect(tester.getTopLeft(find.text('运行命令')).dy, greaterThan(before));
      expect(find.text('运行命令'), findsOneWidget);
      await tester.tap(find.text('执行过程 · 3 次工具调用'));
      await tester.pumpAndSettle();
      expect(find.text('运行命令'), findsNothing);
      await tester.tap(find.text('执行过程 · 3 次工具调用'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('运行命令'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运行命令'));
      await tester.pumpAndSettle();
      expect(find.text('flutter test'), findsOneWidget);
      expect(find.text('12 项测试全部通过'), findsOneWidget);
      expect(find.textContaining('{"cmd"'), findsNothing);
    },
  );
  testWidgets('AI tasks only in chat menu', (tester) async {
    await open(tester);
    await tester.tap(find.text('检查深色模式下的对比度'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('会话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看 AI 计划'));
    await tester.pumpAndSettle();
    expect(find.text('核对夜间模式的正文颜色'), findsOneWidget);
  });
  testWidgets('license page is in About, not connection settings', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('潮信'));
    await tester.pumpAndSettle();
    expect(find.text('开源许可'), findsNothing);
    await tester.tap(find.text('关于潮信'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('开源许可'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('paste errors stay inline and can be corrected', (tester) async {
    await tester.pumpWidget(const TideApp(start: Scaffold(body: PasteLink())));
    await tester.enterText(find.byType(TextField), 'not-a-pairing-code');
    await tester.tap(find.text('核对服务器'));
    await tester.pumpAndSettle();
    expect(find.textContaining('配对二维码或链接'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://localhost/pair#');
    await tester.pump();
    expect(find.textContaining('配对二维码或链接'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
  });
  testWidgets('password tab, reveal and return controls', (tester) async {
    final fields = List.generate(3, (_) => TextEditingController());
    bool back = false;
    await tester.pumpWidget(
      TideApp(
        start: Scaffold(
          body: SingleChildScrollView(
            child: AccountForm(
              server: fields[0],
              email: fields[1],
              password: fields[2],
              submit: (_) {},
              back: () => back = true,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('密码登录'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(3));
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isFalse,
    );
    await tester.tap(find.byTooltip('返回'));
    expect(back, isTrue);
    await tester.pumpWidget(const SizedBox());
    for (final ctl in fields) {
      ctl.dispose();
    }
  });
  testWidgets('all ten provider marks have visible artwork in their center', (
    tester,
  ) async {
    for (final key in agents.keys) {
      final bytes = await rootBundle.load(
        'assets/agents/${key == "claude" ? "claude-color" : key}.png',
      );
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        final frame = await codec.getNextFrame();
        final pixels = await frame.image.toByteData();
        final size = frame.image.width;
        var ink = 0;
        for (int y = size ~/ 4; y < 3 * size ~/ 4; y++) {
          for (int x = size ~/ 4; x < 3 * size ~/ 4; x++) {
            final i = (y * size + x) * 4;
            if (pixels!.getUint8(i + 3) > 150 &&
                (pixels.getUint8(i) < 190 || pixels.getUint8(i + 1) < 190)) {
              ink++;
            }
          }
        }
        expect(ink, greaterThan(40), reason: key);
        frame.image.dispose();
        codec.dispose();
      });
    }
  });
  testWidgets('the selected request in the same session is the one answered', (
    tester,
  ) async {
    final d = await open(tester);
    const question = r.UserQuestionRequest(
      eventId: 'second-event',
      sessionId: 'garden',
      questions: [
        r.UserQuestion(
          id: 'privacy',
          question: '是否隐藏拍摄地点？',
          options: [r.QuestionOption('隐藏', null)],
        ),
      ],
    );
    d.requests.add(const Task('garden', '是否隐藏拍摄地点？', request: question));
    d.emit();
    await tester.pumpAndSettle();
    await tester.tap(find.text('是否隐藏拍摄地点？'));
    await tester.pumpAndSettle();
    expect(find.text('隐藏'), findsOneWidget);
    expect(find.text('按地点分组'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Answers), findsNothing);
    await tester.tap(find.textContaining('2/2'));
    await tester.pumpAndSettle();
    expect(find.text('等你处理'), findsOneWidget);
    await tester.tap(find.text('是否隐藏拍摄地点？').last);
    await tester.pumpAndSettle();
    expect(find.byType(Answers), findsOneWidget);
    await tester.tap(find.text('隐藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交回答'));
    await tester.pumpAndSettle();
    expect(d.requests.single.eventId, 'sample-q');
    expect(find.text('相册首页用哪种布局？'), findsOneWidget);
    expect(d.lines('garden').last, '已记录你的选择。');
  });
  testWidgets(
    'fold and expand with chat, full screen toggle keeps the draft in the same state',
    (tester) async {
      final d = await open(tester, size: const Size(820, 720));
      expect(find.byKey(const ValueKey('list-pane')), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(d.state('note').unread, isTrue);
      await tester.tap(sessionTitle('周末的松阳骑行路线'));
      await tester.pumpAndSettle();
      final chat = tester.state(find.byType(Chat));
      expect(find.text('给博客加一个相册页'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(Chat)).dx, greaterThan(295));
      await tester.enterText(find.byType(TextField), '保留折叠前的草稿');
      await tester.tap(find.byTooltip('切换到全屏'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('list-pane')), findsNothing);
      expect(find.text('保留折叠前的草稿'), findsOneWidget);
      await tester.tap(find.byTooltip('切换到分栏'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(360, 760);
      await tester.pumpAndSettle();
      expect(find.text('保留折叠前的草稿'), findsOneWidget);
      expect(find.byKey(const ValueKey('list-pane')), findsNothing);
      tester.view.physicalSize = const Size(790, 710);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(Chat)), same(chat));
      expect(find.byKey(const ValueKey('list-pane')), findsOneWidget);
      await tester.tap(find.text('给博客加一个相册页'));
      await tester.pumpAndSettle();
      expect(d.drafts['note'], '保留折叠前的草稿');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Chat), findsNothing);
      expect(find.text('从左侧打开会话'), findsOneWidget);
    },
  );
  test('hinge width and offset determine the columns', () {
    final hinge = ui.DisplayFeature(
      bounds: const Rect.fromLTWH(362, 0, 22, 760),
      type: ui.DisplayFeatureType.hinge,
      state: ui.DisplayFeatureState.postureFlat,
    );
    final layout = PanePlan.of(const Size(810, 760), [hinge], true);
    expect(layout.listWidth, 362);
    expect(layout.gap, 22);
    expect(layout.split, isTrue);
    expect(PanePlan.of(const Size(810, 760), [hinge], false).bounds.left, 384);
    final bend = ui.DisplayFeature(
      bounds: const Rect.fromLTWH(0, 415, 810, 0),
      type: ui.DisplayFeatureType.fold,
      state: ui.DisplayFeatureState.postureHalfOpened,
    );
    expect(PanePlan.of(const Size(810, 760), [bend], true).bounds.height, 415);
  });
  testWidgets('entrance runs once; system reduced motion skips it', (
    tester,
  ) async {
    Widget app(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const TideEntrance(child: Text('已加载')),
      ),
    );
    await tester.pumpWidget(app(false));
    expect(find.byType(AbsorbPointer), findsWidgets);
    expect(find.text('已加载'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(TideEntrance),
        matching: find.byType(AbsorbPointer),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(true));
    expect(
      find.descendant(
        of: find.byType(TideEntrance),
        matching: find.byType(AbsorbPointer),
      ),
      findsNothing,
    );
  });
  testWidgets(
    'a delayed raster cannot consume the opening, which can be skipped',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: TideEntrance(child: Text('ready'))),
      );
      final cover = find.descendant(
        of: find.byType(TideEntrance),
        matching: find.byType(AbsorbPointer),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(cover, findsOneWidget);
      await tester.tapAt(const Offset(360, 350));
      await tester.pumpAndSettle();
      expect(cover, findsNothing);
      expect(find.text('ready'), findsOneWidget);
    },
  );
  testWidgets('author, support and independent credit links, narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final links = <Uri>[];
    await tester.pumpWidget(
      TideApp(
        start: AboutTide(
          openLink: (uri) async {
            links.add(uri);
            return true;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 220));
    expect(links, isEmpty);
    expect(find.text('把正在做的事留在电脑上，'), findsOneWidget);
    expect(find.text('把需要你的一刻带在身边。'), findsOneWidget);
    for (final title in [
      '打赏',
      ...authorLinks.keys,
      ...acknowledgementLinks.keys,
    ]) {
      final target = find.text(title);
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await tester.pump();
    }
    expect(links.map((e) => e.toString()), [
      supportPage,
      ...authorLinks.values,
      ...acknowledgementLinks.values,
    ]);
    await tester.pumpWidget(const SizedBox());
  });
}
