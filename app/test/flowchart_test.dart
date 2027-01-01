import 'dart:io';
import 'dart:convert';
import 'package:dsh_tide/file_view.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/flowchart.dart';
import 'package:dsh_tide/flowchart_view.dart';
import 'package:dsh_tide/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_flowchart/mermaid_flowchart.dart';

const routing = '''flowchart TD
    A[打开潮信或切换网络] --> B{现有连接健康吗}
    B -->|是| C[继续使用现有连接]
    B -->|否| D{当前网络的连接表现}
    D -->|近期直连成功| E[优先快速直连]
    D -->|仅支持中继| F[立即使用 Relay]
    D -->|未知或表现不佳| G[尽快恢复可用连接]
    E -->|成功| H[LAN / P2P]
    E -->|失败| F
    G --> F
    F --> I{允许尝试直连吗}
    I -->|允许| J[前台异步探测]
    I -->|不允许| K[稳定使用 Relay]
    J -->|成功| H
    J -->|连续失败| K
    K -->|网络环境改变| A''';

String fenced(String source, {String language = 'mermaid'}) =>
    '```$language\n$source\n```';

Finder get graphs => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is FlowchartPainter,
);

FlowchartPainter painter(WidgetTester t) =>
    t.widget<CustomPaint>(graphs.first).painter! as FlowchartPainter;

Future<void> reply(
  WidgetTester t,
  String markdown, {
  bool streaming = false,
}) async {
  await t.pumpWidget(
    TideApp(
      start: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: MessageLine(
            sender: 'codex',
            open: (_, {save = false}) {},
            line: r.AssistantChatItem(
              id: 'flow',
              seq: 1,
              reasoning: '',
              text: markdown,
              streaming: streaming,
              isFinalAnswer: !streaming,
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test('partial replies respect long and mixed fences', () {
    final flow = fenced('graph TD\nA-->B');
    expect(
      diagramPrefix(
        fenced(
          flow,
          language: 'markdown',
        ).replaceFirst('```markdown', '````markdown'),
      ),
      0,
    );
    expect(diagramPrefix('普通文字\n```dart\nabc\n```'), 0);
    expect(
      diagramPrefix('$flow\n\n~~~mermaid\nflowchart LR\nA--'),
      flow.length,
    );
    final second = '$flow\n\n~~~mermaid\nflowchart LR\nA-->B\n~~~';
    expect(diagramPrefix(second), second.length);
  });

  void phone(WidgetTester t, [Size size = const Size(390, 844)]) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
  }

  testWidgets(
    'the connection strategy in a DSH answer retains all labels, branches and the return edge',
    (t) async {
      phone(t);
      await reply(t, '正文开头\n\n${fenced(routing)}\n\n正文结尾');
      expect(find.text('正文开头'), findsOneWidget);
      expect(find.text('正文结尾'), findsOneWidget);
      expect(graphs, findsOneWidget);
      final diagram = painter(t);
      expect(diagram.layout.nodeRects, hasLength(11));
      expect(diagram.layout.edges, hasLength(15));
      expect(diagram.chart.nodes['B']?.shape, FlowNodeShape.rhombus);
      expect(diagram.chart.nodes['H']?.label, 'LAN / P2P');
      final last = diagram.chart.edges.last;
      expect((last.from, last.to, last.label), ('K', 'A', '网络环境改变'));
      expect(
        find.textContaining('flowchart TD', findRichText: true),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'only dedicated fences are changed, including nested and multiple diagrams',
    (t) async {
      phone(t);
      const graph = 'graph LR; S([输入]) --> T[(本地文件)]';
      final other = fenced('sequenceDiagram\nAlice->>Bob: hello');
      await reply(t, '''${fenced(graph, language: 'dart')}

$other

````markdown
${fenced(graph)}
````

> ~~~MERMAID
> $graph
> ~~~

${fenced('A[开始] --> B[结束]', language: 'flowchart LR')}''');
      expect(graphs, findsNWidgets(2));
      expect(
        find.textContaining('sequenceDiagram', findRichText: true),
        findsWidgets,
      );
      expect(find.textContaining(graph, findRichText: true), findsWidgets);
      expect(painter(t).chart.nodes['T']!.shape, FlowNodeShape.cylinder);
      expect(
        painter(t).layout.nodeRects['T']!.center.dx,
        greaterThan(painter(t).layout.nodeRects['S']!.center.dx),
      );
    },
  );

  testWidgets(
    'subgraphs, front matter, line breaks, comments, groups, reverse direction and explicit styles',
    (t) async {
      phone(t);
      await reply(
        t,
        fenced('''---
title: 交付
---
%% note
flowchart RL
  subgraph p[手机]
    A["第一行<br/>第二行"] --> B
  end
  B -.->|上传| C & D
  C ==> D
  classDef ok fill:#eefaf7,stroke:#00766e
  class C ok
  click C "https://example.invalid"'''),
      );
      final art = painter(t);
      expect(art.layout.clusters, hasLength(1));
      expect(art.chart.nodes['A']!.label, '第一行\n第二行');
      expect(art.chart.edges, hasLength(4));
      expect(
        art.chart.nodeStyle(art.chart.nodes['C']!).fill,
        const Color(0xffeefaf7),
      );
      expect(
        art.layout.nodeRects['D']!.center.dx,
        lessThan(art.layout.nodeRects['A']!.center.dx),
      );
    },
  );

  testWidgets(
    'invalid, unfinished and oversized input retain source without starting layout',
    (t) async {
      phone(t);
      for (final src in [
        'flowchart TD\nA -->',
        'graph LR\n%% 暂无节点',
        'graph LR\nA[手机] --> B[未完成',
        'flowchart TD\nA[${'长' * 550}]',
        'graph LR\n${List.generate(103, (i) => 'N$i').join(' --> ')}',
      ]) {
        await reply(t, fenced(src));
        expect(graphs, findsNothing);
        expect(find.byTooltip('查看完整源码'), findsOneWidget);
        await t.tap(find.byTooltip('查看完整源码'));
        await t.pumpAndSettle();
        expect(find.text(src), findsOneWidget);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'stream to committed markdown and copy either exact source or complete reply',
    (t) async {
      phone(t);
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'];
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const code = 'flowchart BT\nA["引号 & 中文"] --> B[结束]';
      final content = '**这是示例**\n\n${fenced(code)}';
      await reply(t, content.substring(0, content.length - 2), streaming: true);
      expect(graphs, findsNothing);
      await reply(t, content, streaming: true);
      expect(graphs, findsOneWidget);
      final layout = painter(t).layout;
      await reply(t, '$content\n\n后续正文', streaming: true);
      expect(painter(t).layout, same(layout));
      expect(find.text('后续正文'), findsOneWidget);
      await reply(t, content);
      await t.tap(find.byTooltip('复制源码'));
      await t.pump();
      expect(copied, code);
      await t.tap(find.byTooltip('复制回复'));
      await t.pump();
      expect(copied, content);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.tap(find.text('源码'));
      await t.pumpAndSettle();
      expect(find.text(code), findsOneWidget);
      await t.tap(find.text('图示'));
      await t.pumpAndSettle();
      expect(graphs, findsOneWidget);
    },
  );

  testWidgets(
    'full screen zoom, drag, source, rotate and return without losing the chat',
    (t) async {
      phone(t, const Size(320, 640));
      await reply(t, fenced(routing));
      await t.tap(find.byTooltip('全屏查看流程图'));
      await t.pumpAndSettle();
      expect(find.byType(FlowchartView), findsOneWidget);
      final view = find.byType(InteractiveViewer);
      final controller = t
          .widget<InteractiveViewer>(view)
          .transformationController!;
      double scale() => controller.value.getMaxScaleOnAxis();
      final initial = scale();
      expect(initial, greaterThanOrEqualTo(.78));
      await t.tap(find.byTooltip('放大'));
      await t.pumpAndSettle();
      expect(scale(), greaterThan(initial));
      final before = controller.value.getTranslation().y;
      await t.drag(view, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(controller.value.getTranslation().y, lessThan(before));
      final current = scale();
      await t.tap(find.text('源码'));
      await t.pumpAndSettle();
      expect(find.text(routing), findsOneWidget);
      await t.tap(find.text('图示'));
      await t.pumpAndSettle();
      expect(scale(), closeTo(current, .001));
      await t.tap(find.byTooltip('适应屏幕'));
      await t.pumpAndSettle();
      final fit = scale();
      expect(fit, lessThanOrEqualTo(initial));
      await t.tap(view);
      await t.pump(const Duration(milliseconds: 90));
      await t.tap(view);
      await t.pumpAndSettle();
      expect(scale(), greaterThan(fit));
      t.view.physicalSize = const Size(844, 390);
      await t.pumpAndSettle();
      expect(view, findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.byType(FlowchartBlock), findsOneWidget);
      expect(t.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('sample chart in the chat list opens from the drawing itself', (
    t,
  ) async {
    phone(t);
    final desk = SampleDesk();
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: desk, initial: 'cloud'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(graphs);
    await t.pumpAndSettle();
    expect(find.byType(FlowchartView), findsOneWidget);
    expect(painter(t).chart.nodes['D']!.label, '复制到 NAS');
    await t.pumpWidget(const SizedBox());
    desk.dispose();
  });

  test('standalone Mermaid files opt in to the text preview limit', () {
    for (final suffix in ['mmd', 'MERMAID']) {
      final file = SessionFile.workspace('docs/network.$suffix');
      expect(file.text && file.diagram, isTrue);
    }
    expect(SessionFile.workspace('docs/graph.js').diagram, isFalse);
  });

  for (final ext in ['md', 'mmd', 'mermaid']) {
    testWidgets('preview a local .$ext attachment and open the drawing', (
      t,
    ) async {
      phone(t);
      final root = Directory.systemTemp.createTempSync('tide-diagram-');
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        pathProvider,
        (call) async => root.path,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(pathProvider, null);
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      const raw = 'graph LR\n A[手机] --> B[电脑]';
      final data = ext == 'md' ? '附件里的图\n\n${fenced(raw)}' : raw;
      final file = SessionFile.example('示意图.$ext', utf8.encode(data));
      await t.pumpWidget(
        TideApp(
          start: FileViewer(client: null, sessionId: 'test', file: file),
        ),
      );
      for (var i = 0; i < 60 && graphs.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 6)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(graphs, findsOneWidget);
      if (ext == 'md') expect(find.text('附件里的图'), findsOneWidget);
      await t.tap(graphs);
      await t.pumpAndSettle();
      expect(find.byType(FlowchartView), findsOneWidget);
      await t.tap(find.text('源码'));
      await t.pumpAndSettle();
      expect(find.text(raw), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }

  testWidgets(
    'horizontal swipes stay inside a wide graph, vertical ones scroll the chat',
    (t) async {
      phone(t, const Size(360, 700));
      final source =
          'flowchart LR\n${List.generate(10, (i) => 'node$i').join(' --> ')}';
      await reply(t, '${fenced(source)}\n\n${'下一段\n\n' * 35}');
      final inner = find.descendant(
        of: find.byType(FlowchartBlock),
        matching: find.byType(SingleChildScrollView),
      );
      final horizontal = t.widget<SingleChildScrollView>(inner).controller!;
      final outer = t.state<ScrollableState>(find.byType(Scrollable).first);
      await t.drag(inner, const Offset(-128, 0));
      await t.pumpAndSettle();
      expect(horizontal.offset, greaterThan(60));
      expect(outer.position.pixels, 0);
      await t.drag(inner, const Offset(0, -110));
      await t.pumpAndSettle();
      expect(outer.position.pixels, greaterThan(60));
    },
  );

  testWidgets('pinch zoom and reset on touch', (t) async {
    phone(t);
    await reply(t, fenced('graph TD\n A --> B --> C'));
    await t.tap(graphs);
    await t.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    final c = t.widget<InteractiveViewer>(viewer).transformationController!;
    final fit = c.value.getMaxScaleOnAxis();
    final center = t.getCenter(viewer);
    final a = await t.startGesture(center - const Offset(38, 0), pointer: 1);
    final b = await t.startGesture(center + const Offset(38, 0), pointer: 2);
    for (var i = 0; i < 7; i++) {
      await a.moveBy(const Offset(-8, 0));
      await b.moveBy(const Offset(8, 0));
      await t.pump(const Duration(milliseconds: 20));
    }
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(c.value.getMaxScaleOnAxis(), greaterThan(fit));
    await t.tap(find.text('全图'));
    await t.pumpAndSettle();
    expect(c.value.getMaxScaleOnAxis(), closeTo(fit, .001));
  });

  testWidgets('dark mode keeps a custom light fill readable', (t) async {
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    await reply(t, fenced('graph LR\n A[示例] --> B\n style A fill:#fff'));
    final chart = painter(t).chart;
    final style = chart.nodeStyle(chart.nodes['A']!);
    expect(style.color, Colors.black);
    expect(style.fill, Colors.white);
  });

  testWidgets(
    'light and dark themes, long text, two charts and large accessibility type',
    (t) async {
      phone(t, const Size(320, 640));
      t.platformDispatcher.textScaleFactorTestValue = 1.85;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await reply(
        t,
        '${fenced('graph LR\nA[第一段] --> B[第二段]')}\n\n${fenced(routing)}',
      );
      expect(graphs, findsNWidgets(2));
      await t.tap(find.byTooltip('全屏查看流程图').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('放大'));
      await t.pumpAndSettle();
      await t.tap(find.text('全图'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
