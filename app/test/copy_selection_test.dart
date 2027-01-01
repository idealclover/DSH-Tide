import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/foundation.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/demo.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/message_links.dart';
import 'package:dsh_tide/file_view.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/reading_selection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier, record;
import 'support/fake_remote.dart' show followSnapshot, logRecord;

void main() {
  const phones = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });
  String? clipboard;
  const urlChannel = MethodChannel('plugins.flutter.io/url_launcher');
  final launches = <MethodCall>[];
  void browser(WidgetTester t, {bool success = true, bool fail = false}) {
    launches.clear();
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(urlChannel, (call) async {
      launches.add(call);
      if (fail) throw PlatformException(code: 'NO_BROWSER');
      return success;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(urlChannel, null));
  }

  void intercept(WidgetTester t) {
    clipboard = null;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  Widget answer(
    String data, {
    bool streaming = false,
    void Function(String?)? open,
  }) => MessageLine(
    sender: 'codex',
    open: (file, {save = false}) => open?.call(file.path),
    line: r.AssistantChatItem(
      id: 'reply',
      seq: 1,
      text: data,
      reasoning: '',
      streaming: streaming,
      isFinalAnswer: !streaming,
    ),
  );

  Future<void> mount(WidgetTester t, Widget body) async {
    intercept(t);
    await t.pumpWidget(TideApp(start: Scaffold(body: body)));
    await t.pumpAndSettle();
  }

  Future<String?> copy(WidgetTester t, {bool all = false}) async {
    final state = t
        .state<SelectionAreaState>(find.byType(SelectionArea).first)
        .selectableRegion;
    if (all) state.selectAll();
    await t.pump();
    state.contextMenuButtonItems
        .firstWhere((item) => item.type == ContextMenuButtonType.copy)
        .onPressed!();
    await t.pump();
    return clipboard;
  }

  Offset point(WidgetTester t, String text, int index) {
    final finder = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == text,
    );
    final box = t.renderObject<RenderParagraph>(finder.first);
    final pos = box
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + 1),
        )
        .first
        .toRect();
    return box.localToGlobal(Offset(pos.left + .1, pos.center.dy));
  }

  for (final backwards in [false, true]) {
    testWidgets(
      'drag only the requested fragments over three paragraphs, reverse=$backwards',
      (t) async {
        await mount(
          t,
          answer('prefix start\n\n**middle** text\n\nfinish suffix'),
        );
        final a = point(t, 'prefix start', 7);
        final b = point(t, 'finish suffix', 6);
        final start = backwards ? b : a;
        final end = backwards ? a : b;
        final drag = await t.startGesture(start, kind: PointerDeviceKind.mouse);
        for (var i = 1; i <= 12; i++) {
          await drag.moveTo(Offset.lerp(start, end, i / 12)!);
          await t.pump(const Duration(milliseconds: 16));
        }
        await drag.up();
        await t.pump();
        expect(await copy(t), 'start\n\nmiddle text\n\nfinish');
      },
    );
  }

  for (final backwards in [false, true]) {
    testWidgets(
      'touch long-press extends across paragraphs using the toolbar, reverse=$backwards',
      (t) async {
        await mount(t, answer('start\n\n**middle**\n\nfinish'));
        final start = point(t, 'start', 2);
        final end = point(t, 'finish', 3);
        final drag = await t.startGesture(backwards ? end : start);
        await t.pump(const Duration(milliseconds: 650));
        await drag.moveTo(point(t, 'middle', 3));
        await t.pump();
        await drag.moveTo(backwards ? start : end);
        await t.pump();
        await drag.up();
        await t.pumpAndSettle();
        await t.tap(find.text('复制').last);
        await t.pumpAndSettle();
        expect(clipboard, 'start\n\nmiddle\n\nfinish');
      },
      variant: phones,
    );
  }

  testWidgets(
    'select all stays within a reply; whole reply button keeps original source',
    (t) async {
      const content = '## 方案\n\n第一段 **重点**。\n\n最后一段。';
      await mount(t, Column(children: [answer(content), answer('相邻消息')]));
      expect(await copy(t, all: true), '方案\n\n第一段 重点。\n\n最后一段。');
      await t.tap(find.byTooltip('复制回复').first);
      await t.pump();
      expect(clipboard, content);
    },
  );

  testWidgets(
    'markdown table cells, list markers and code indentation survive copy',
    (t) async {
      const data =
          '- 苹果\n- 梨\n\n1. 北京\n2. 上海\n\n| 区域 | 温度 |\n| --- | --- |\n| 南 | 25 |\n\n```dart\nvoid f() {\n  print(42);\n}\n```';
      await mount(t, answer(data));
      final result = await copy(t, all: true);
      expect(result, contains('• 苹果\n• 梨'));
      expect(result, contains('1. 北京\n2. 上海'));
      expect(result, contains('区域\t温度\n南\t25'));
      expect(result, contains('void f() {\n  print(42);\n}'));
    },
  );

  testWidgets(
    'documents copy all paragraphs and code without blank lines at edges',
    (t) async {
      await mount(
        t,
        const SingleChildScrollView(
          padding: EdgeInsets.all(18),
          child: ReadingSelection(
            child: MarkdownBody(data: '第一段\n\n第二段\n\n```\nx\n  y\n```'),
          ),
        ),
      );
      expect(await copy(t, all: true), '第一段\n\n第二段\n\nx\n  y');
    },
  );
  testWidgets('streaming text is selectable before the final answer', (
    t,
  ) async {
    await mount(t, answer('正在输出\n\n下一步', streaming: true));
    expect(await copy(t, all: true), '正在输出\n\n下一步');
  });

  for (final reverse in [true, false]) {
    testWidgets(
      'hold at the edge to extend beyond a screen, reverse=$reverse',
      (t) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 540);
        addTearDown(t.view.reset);
        final content = List.generate(45, (i) => 'word$i').join('\n\n');
        await mount(
          t,
          ListView(
            reverse: reverse,
            controller: controller,
            children: [answer(content)],
          ),
        );
        final pos = point(t, reverse ? 'word38' : 'word5', 2);
        final drag = await t.startGesture(pos);
        await t.pump(const Duration(milliseconds: 650));
        await drag.moveTo(Offset(pos.dx, reverse ? 6 : 534));
        await t.pump();
        for (var i = 0; i < 26; i++) {
          await t.pump(const Duration(milliseconds: 33));
        }
        await drag.up();
        await t.pump(const Duration(milliseconds: 300));
        final stopped = controller.offset;
        expect(stopped, greaterThan(100));
        await t.pump(const Duration(milliseconds: 300));
        expect(controller.offset, stopped);
        final text = await copy(t);
        expect(
          text,
          contains(reverse ? 'word28\n\nword29' : 'word16\n\nword17'),
        );
        await t.pumpWidget(const SizedBox());
      },
      variant: phones,
    );
  }

  for (final jump in [false, true]) {
    testWidgets(
      'new messages preserve an active selection until copy or jump, jump=$jump',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 820);
        addTearDown(t.view.reset);
        final d = SampleDesk();
        final history = d.history['ios'] = [
          '开头',
          'intro\n\nfirst\n\nsecond\n\nthird',
        ];
        await mount(t, Chat(desk: d, initial: 'ios'));
        final drag = await t.startGesture(point(t, 'first', 2));
        await t.pump(const Duration(milliseconds: 650));
        await drag.moveTo(point(t, 'third', 2));
        await drag.up();
        await t.pumpAndSettle();
        history.addAll(['新的问题', '新的回答']);
        d.emit();
        await t.pumpAndSettle();
        expect(find.text('复制'), findsOneWidget);
        expect(find.byKey(const ValueKey('new-below')), findsOneWidget);
        expect(find.text('新的问题'), findsNothing);
        await t.tap(find.text(jump ? '有新消息' : '复制').last);
        await t.pumpAndSettle();
        expect(clipboard, jump ? isNull : 'first\n\nsecond\n\nthird');
        if (!jump && defaultTargetPlatform == TargetPlatform.iOS) {
          // The iOS copy action hides the menu but leaves the handles up.
          expect(find.text('新的问题'), findsNothing);
          await t.tapAt(point(t, 'intro', 2));
          await t.pumpAndSettle();
        }
        expect(find.text('新的问题'), findsOneWidget);
        expect(find.byKey(const ValueKey('new-below')), findsNothing);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        d.dispose();
      },
      variant: phones,
    );
  }
  testWidgets('an unseen turn stays unread until selection is dismissed', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 820);
    addTearDown(t.view.reset);
    final carrier = FixtureCarrier();
    final client = await r.DshClient.connectCarrier(carrier);
    final d = Desk('test', client: client)..start();
    await t.pump(const Duration(milliseconds: 60));
    void status(int completed) => carrier.link.push('sessionStatus/follow', {
      'type': 'changed',
      'state': record(completed, 3),
    });
    void push(Object value) => carrier.link.push('session/follow', value);
    void answerEvent(int seq, int turn, String text) => push(
      logRecord(seq, 'assistant/message', {
        'turn': turn,
        'step': 1,
        'message': {
          'role': 'assistant',
          'id': 'msg-$seq',
          'content': [
            {'type': 'text', 'text': text},
          ],
        },
      }),
    );
    status(3);
    await t.pump();
    intercept(t);
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: d, initial: 'a'),
      ),
    );
    await t.pump();
    push(followSnapshot('a', cursor: 10));
    answerEvent(11, 3, 'first\n\nsecond');
    push(
      logRecord(12, 'turn/end', {
        'turn': 3,
        'reason': {'kind': 'completed'},
      }),
    );
    await t.pump();
    await t.pumpAndSettle();
    final drag = await t.startGesture(point(t, 'first', 2));
    await t.pump(const Duration(milliseconds: 650));
    await drag.moveTo(point(t, 'second', 2));
    await drag.up();
    await t.pumpAndSettle();
    push(logRecord(13, 'turn/start', {'turn': 4}));
    answerEvent(14, 4, 'third');
    push(
      logRecord(15, 'turn/end', {
        'turn': 4,
        'reason': {'kind': 'completed'},
      }),
    );
    status(4);
    await t.pump();
    await t.pumpAndSettle();
    expect(d.state('a').unread, isTrue);
    expect(carrier.args['sessionStatus/mark'], isNull);
    expect(find.text('third'), findsNothing);
    await t.tap(find.text('复制').last);
    await t.pumpAndSettle();
    expect(clipboard, 'first\n\nsecond');
    expect(find.text('third'), findsOneWidget);
    expect(carrier.args['sessionStatus/mark'], {
      'sessionId': 'a',
      'action': {'type': 'acknowledge', 'throughTurn': 4},
    });
    await t.pumpWidget(const SizedBox());
    d.dispose();
    await client.close();
    await t.pump(const Duration(seconds: 1));
  });

  test(
    'web links use the parsed host, including IPv6, never an arbitrary scheme',
    () {
      for (final address in [
        'http://localhost:3000/app',
        'https://Dev.LocalHost.:8443/',
        'http://127.0.0.2:8000/',
        'http://0.0.0.0:8000/',
        'http://127.1:5001',
        'http://2130706433',
        'http://0x7f000001',
        'http://0177.0.0.1',
        'http://0',
        'http://[::1]:3080/',
        'http://[::]:8080',
        'http://[::ffff:127.0.0.1]/',
        'https://%6cocalhost/',
        'http://[0:0:0:0:0:0:0:1]/',
      ]) {
        final uri = webAddress(address);
        expect(uri, isNotNull, reason: address);
        expect(computerOnlyHost(uri!.host), isTrue, reason: address);
      }
      for (final address in [
        'https://localhost.example.com/a',
        'http://internal.local/path',
        'http://router.lan:8080',
        'http://192.168.0.1',
        'http://10.0.0.90:9000/',
        'http://172.17.1.2:3000',
        'https://example.com/?redirect=http://localhost:3000',
        'https://[2001:db8::1]/',
        'http://127.0.0.1.example.com',
      ]) {
        final uri = webAddress(address);
        expect(uri, isNotNull, reason: address);
        expect(computerOnlyHost(uri!.host), isFalse, reason: address);
      }
      for (final invalid in [
        'file:///home/a.html',
        './assets/test.html',
        'intent://app/#Intent;end',
        'javascript:alert(1)',
        'data:text/html,test',
        'https:example.com',
        'http:///',
        'http://u:s@example.com/',
        'https://example.com:65536/',
        'http://bad name/a',
        r'https://foo\bar',
        'http://example.com/\nfoo',
      ]) {
        expect(webAddress(invalid), isNull, reason: invalid);
      }
      expect(
        webAddress('//example.org/document')?.toString(),
        'https://example.org/document',
      );
      expect(
        webAddress('www.example.org')?.toString(),
        'https://www.example.org',
      );
    },
  );

  testWidgets(
    'Markdown preview opens external pages and asks for local links',
    (t) async {
      browser(t);
      intercept(t);
      final root = Directory.systemTemp.createTempSync('tide-markdown-links');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(paths, (call) async => root.path);
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final file = SessionFile.example(
        '说明.md',
        utf8.encode(
          '[主页](https://example.org/) 和 [本机](http://127.0.0.1:9000/)',
        ),
      );
      await t.pumpWidget(
        TideApp(
          start: FileViewer(client: null, sessionId: 'a', file: file),
        ),
      );
      for (
        int i = 0;
        i < 70 && find.byType(MarkdownBody).evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(launches, isEmpty);
      await t.tapAt(point(t, '主页 和 本机', 1));
      await t.pumpAndSettle();
      expect(launches.single.arguments['url'], 'https://example.org/');
      await t.tapAt(point(t, '主页 和 本机', 6));
      await t.pumpAndSettle();
      expect(find.text('电脑本机地址'), findsOneWidget);
      expect(clipboard, isNull);
      expect(launches, hasLength(1));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('Chinese prose, parentheses and explicit labels stay separate', (
    t,
  ) async {
    browser(t);
    const text = '看：https://example.org/a_(b)，再看 www.example.com。';
    await mount(t, answer(text));
    await t.tapAt(point(t, text, 4));
    await t.pumpAndSettle();
    expect(launches.first.arguments['url'], 'https://example.org/a_(b)');
    await t.tapAt(point(t, text, text.length - 4));
    await t.pumpAndSettle();
    expect(launches.last.arguments['url'], 'https://www.example.com');
    expect(await copy(t, all: true), text);
    await mount(
      t,
      answer('[https://example.org](https://other.example.org/page)'),
    );
    await t.tapAt(point(t, 'https://example.org', 2));
    await t.pumpAndSettle();
    expect(launches.last.arguments['url'], 'https://other.example.org/page');
    expect(clipboard, isNull);
  });

  testWidgets(
    'unsupported schemes cannot launch an app or change the clipboard',
    (t) async {
      browser(t);
      await mount(t, answer('[脚本](javascript:void%280%29)'));
      await t.tapAt(point(t, '脚本', 1));
      await t.pumpAndSettle();
      expect(launches, isEmpty);
      expect(clipboard, isNull);
      expect(find.text('无法直接打开'), findsOneWidget);
    },
  );

  testWidgets('raw IPv6 loopback and linked LAN URLs route separately', (
    t,
  ) async {
    browser(t);
    const address = 'http://[::1]:5173/';
    await mount(
      t,
      answer('本机：$address。\n\n[局域网](http://192.168.1.1:8080/view#section)'),
    );
    await t.tapAt(point(t, '本机：$address。', 7));
    await t.pumpAndSettle();
    expect(find.text('电脑本机地址'), findsOneWidget);
    expect(launches, isEmpty);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    await t.tapAt(point(t, '局域网', 1));
    await t.pumpAndSettle();
    expect(
      launches.single.arguments['url'],
      'http://192.168.1.1:8080/view#section',
    );
    expect(clipboard, isNull);
  });

  testWidgets(
    'external links open only on tap and keep parameters without copying',
    (t) async {
      browser(t);
      const url = 'https://example.com/show?x=one%20two&y=3#part';
      await mount(t, answer('查看 [网页]($url)'));
      expect(launches, isEmpty);
      await t.tapAt(point(t, '查看 网页', 4));
      await t.pumpAndSettle();
      expect(clipboard, isNull);
      final call = launches.single;
      expect(call.method, 'launch');
      expect(call.arguments['url'], url);
      expect(call.arguments['useWebView'], false);
      expect(call.arguments['useSafariVC'], false);
      expect(find.text('复制链接'), findsNothing);
    },
    variant: phones,
  );

  testWidgets('computer links only write to clipboard after confirmation', (
    t,
  ) async {
    browser(t);
    const url = 'http://localhost:3080/tools?token=private#part';
    await mount(t, answer('[本地页面]($url)'));
    await t.tapAt(point(t, '本地页面', 1));
    await t.pumpAndSettle();
    expect(launches, isEmpty);
    expect(clipboard, isNull);
    expect(find.text('电脑本机地址'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(clipboard, isNull);
    await t.tapAt(point(t, '本地页面', 1));
    await t.pumpAndSettle();
    await t.tap(find.text('复制链接'));
    await t.pumpAndSettle();
    expect(clipboard, url);
    expect(launches, isEmpty);
  }, variant: phones);

  for (final fail in [false, true]) {
    testWidgets(
      'external browser failure allows explicit copy, exception=$fail',
      (t) async {
        browser(t, success: false, fail: fail);
        const url = 'https://example.com/a';
        await mount(t, answer('[打开]($url)'));
        await t.tapAt(point(t, '打开', 1));
        await t.pumpAndSettle();
        expect(launches, hasLength(1));
        expect(clipboard, isNull);
        expect(find.text('未能打开链接'), findsOneWidget);
        await t.tap(find.text('复制链接'));
        await t.pumpAndSettle();
        expect(clipboard, url);
      },
    );
  }

  testWidgets('long press selects the label without opening or copying', (
    t,
  ) async {
    browser(t);
    await mount(t, answer('read [guide](https://example.com) now'));
    await t.longPressAt(point(t, 'read guide now', 7));
    await t.pumpAndSettle();
    expect(launches, isEmpty);
    expect(clipboard, isNull);
    expect(await copy(t, all: true), 'read guide now');
    expect(launches, isEmpty);
  }, variant: phones);

  testWidgets(
    'a typed plain URL stays selectable, Chinese punctuation stays out of the destination',
    (t) async {
      browser(t);
      const raw = '见：https://example.com/docs，后面是说明。';
      await mount(
        t,
        MessageLine(
          sender: 'dsh',
          open: (_, {save = false}) {},
          line: r.UserChatItem(
            seq: 1,
            time: DateTime(2026),
            text: raw,
            images: const [],
            files: const [],
          ),
        ),
      );
      await t.tapAt(point(t, raw, 5));
      await t.pumpAndSettle();
      expect(launches.single.arguments['url'], 'https://example.com/docs');
      expect(clipboard, isNull);
      expect(await copy(t, all: true), raw);
    },
  );

  testWidgets(
    'bare localhost in a reply is actionable; inline code stays literal',
    (t) async {
      browser(t);
      await mount(
        t,
        answer('见：http://localhost:3000。\n\n`https://example.com`'),
      );
      await t.tapAt(point(t, 'https://example.com', 2));
      await t.pumpAndSettle();
      expect(launches, isEmpty);
      await t.tapAt(point(t, '见：http://localhost:3000。', 6));
      await t.pumpAndSettle();
      expect(find.text('电脑本机地址'), findsOneWidget);
      expect(clipboard, isNull);
    },
  );
  testWidgets(
    'tap work links, select visible link text, skip attachment controls',
    (t) async {
      final opened = <String?>[];
      await mount(
        t,
        answer(
          '查看 [文件](./readme.md)\n\n![图](./photo.jpg)\n\n末尾',
          open: opened.add,
        ),
      );
      await t.tapAt(point(t, '查看 文件', 4));
      await t.pump();
      expect(opened, ['readme.md']);
      await t.tap(find.byTooltip('下载 photo.jpg'));
      await t.pump();
      expect(opened.last, 'photo.jpg');
      expect(await copy(t, all: true), '查看 文件\n\n末尾');
    },
  );
}
