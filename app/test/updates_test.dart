import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/style.dart';
import 'package:dsh_tide/update_view.dart';
import 'package:dsh_tide/updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final apk = List<int>.filled(1000000, 41);
final digest = sha256.convert(apk).toString();
Map<String, dynamic> release({int code = 2018}) => {
  'schema': 1,
  'applicationId': 'cn.idealclover.kite',
  'abi': 'arm64-v8a',
  'version': '0.10.0',
  'versionCode': code,
  'size': apk.length,
  'sha256': digest,
  'url': '$updateRoot/tide-$code-${digest.substring(0, 12)}.apk',
  'notes': ['在「关于潮信」检查更新。', '阅读历史消息时，新的回复会在底部提示。'],
};
List<int> doc(Map<String, dynamic> data) =>
    utf8.encode(jsonEncode({'release': data, 'signature': 'fixture'}));
Future<AndroidRelease> offer() =>
    AndroidRelease.parse(doc(release()), (e) async => true);

class TestPlatform extends UpdatePlatform {
  int skip = 0, checks = 0, installs = 0;
  String status = 'permission';
  bool enabled = true, permitted = false;
  @override
  Future<bool> verify(Map<String, String> envelope) async =>
      envelope['signature'] == 'fixture';
  @override
  Future<void> save({bool? automatic, int? last, int? skip}) async {
    if (skip != null) this.skip = skip;
    if (last != null) checks++;
    if (automatic != null) enabled = automatic;
  }

  @override
  Future<String> install(AndroidRelease release) async {
    installs++;
    return status;
  }

  @override
  Future<bool> settings() async => permitted;
}

class PanelService extends TideUpdater {
  PanelService(TestPlatform bridge)
    : super(
        platform: bridge,
        read: (url, _, _) => Stream.value(doc(release())),
      );
  bool removed = false;
  @override
  Future<bool> cached(InstalledBuild build, AndroidRelease release) async =>
      false;
  @override
  Future<void> download(
    InstalledBuild build,
    AndroidRelease release,
    DownloadControl control,
    void Function(int) progress,
  ) async {
    progress(350000);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    control.check();
  }

  @override
  Future<void> discard(InstalledBuild build, AndroidRelease release) async {
    removed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'untrusted documents, alternate origins, wrong package, invalid digest, version and oversized input are refused',
    () async {
      await expectLater(
        AndroidRelease.parse(doc(release()), (_) async => false),
        throwsA(isA<UpdateProblem>()),
      );
      for (final invalid in [
        {'url': 'http://other.example/demo.apk'},
        {'versionCode': 0},
        {'sha256': 'bad'},
        {'applicationId': 'com.other'},
        {'size': 999999999},
        {'abi': 'x86_64'},
        {
          'notes': ['two\nlines'],
        },
        {'version': '0.1.0\nwrong'},
        {'schema': 2},
      ]) {
        await expectLater(
          AndroidRelease.parse(
            doc({...release(), ...invalid}),
            (_) async => true,
          ),
          throwsA(isA<UpdateProblem>()),
        );
      }
      await expectLater(
        AndroidRelease.parse(List.filled(16385, 0), (_) async => true),
        throwsA(isA<UpdateProblem>()),
      );
    },
  );
  test(
    'manual ignores skipped/cooldown; daily automatic check is quiet, only newer build is eligible',
    () async {
      final time = DateTime.utc(2026, 10, 1);
      final platform = TestPlatform();
      var count = 0;
      final updater = TideUpdater(
        platform: platform,
        now: () => time,
        read: (url, _, _) {
          expect(url.toString(), '$updateRoot/android.json');
          count++;
          return Stream.value(doc(release()));
        },
      );
      final dir = Directory('unused');
      expect(
        await updater.automatic(
          InstalledBuild(2017, '0.9.1', dir, automatic: false),
        ),
        isNull,
      );
      expect(
        await updater.automatic(
          InstalledBuild(
            2017,
            '0.9.1',
            dir,
            checked: time.millisecondsSinceEpoch - 86000000,
          ),
        ),
        isNull,
      );
      expect(count, 0);
      final skip = InstalledBuild(2017, '0.9.1', dir, skipped: 2018);
      expect(await updater.automatic(skip), isNull);
      expect((await updater.check(skip))!.code, 2018);
      expect(await updater.check(InstalledBuild(2018, '0.10.0', dir)), isNull);
      expect(await updater.check(InstalledBuild(2020, '0.11.0', dir)), isNull);
      expect(platform.installs, 0);
      expect(count, 4);
    },
  );
  test(
    'write to a temporary file only and atomically finish after both size and digest match',
    () async {
      final tmp = await Directory.systemTemp.createTemp('tide-update-check');
      addTearDown(() => tmp.delete(recursive: true));
      final device = InstalledBuild(2017, '0.9.1', tmp);
      final item = await offer();
      for (final bad in [
        apk.sublist(3),
        List<int>.filled(apk.length, 42),
        [...apk, 1],
      ]) {
        final updater = TideUpdater(read: (_, _, _) => Stream.value(bad));
        await expectLater(
          updater.download(device, item, DownloadControl(), (_) {}),
          throwsA(isA<UpdateProblem>()),
        );
        expect(tmp.listSync(), isEmpty);
      }
      final updater = TideUpdater(
        read: (_, _, _) =>
            Stream.fromIterable([apk.sublist(0, 128), apk.sublist(128)]),
      );
      final control = DownloadControl();
      await expectLater(
        updater.download(device, item, control, (_) => control.cancel()),
        throwsA(isA<UpdateProblem>()),
      );
      expect(tmp.listSync(), isEmpty);
      await updater.download(device, item, DownloadControl(), (_) {});
      expect(await updater.cached(device, item), true);
      await updater.clean(InstalledBuild(2018, '0.10.0', tmp));
      expect(tmp.listSync(), isEmpty);
    },
  );

  Future<(TestPlatform, PanelService)> panel(WidgetTester t) async {
    final platform = TestPlatform();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final service = PanelService(platform);
    t.view.physicalSize = const Size(320, 690);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      TideApp(
        start: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => sheet<void>(
                ctx,
                UpdatePanel(
                  service,
                  InstalledBuild(2017, '0.9.1', Directory('none')),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
    return (platform, service);
  }

  testWidgets('skip one build or disable checks without starting an install', (
    t,
  ) async {
    final (system, _) = await panel(t);
    await t.tap(find.text('自动检查更新'));
    await t.pumpAndSettle();
    expect(system.enabled, false);
    await t.tap(find.text('跳过此版'));
    await t.pumpAndSettle();
    expect(system.skip, 2018);
    expect(system.installs, 0);
  });
  testWidgets(
    'permission is requested only on explicit tap; returning after denial is recoverable',
    (t) async {
      final (system, _) = await panel(t);
      expect(system.installs, 0);
      await t.tap(find.text('下载并安装'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(system.installs, 1);
      await t.tap(find.text('前往系统设置'));
      await t.pumpAndSettle();
      expect(find.textContaining('尚未允许'), findsOneWidget);
      expect(system.installs, 1);
      system.permitted = true;
      system.status = 'opened';
      await t.tap(find.text('前往系统设置'));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.text('继续安装'), findsOneWidget);
      expect(system.installs, 2);
    },
  );
  testWidgets('canceling a download never opens an installer', (t) async {
    final (system, _) = await panel(t);
    await t.tap(find.text('下载并安装'));
    await t.pump();
    await t.tap(find.text('取消下载'));
    await t.pump(const Duration(milliseconds: 700));
    await t.pumpAndSettle();
    expect(system.installs, 0);
    expect(find.text('下载并安装'), findsOneWidget);
  });
  testWidgets('invalid cached installer is discarded and may be redownloaded', (
    t,
  ) async {
    final (system, service) = await panel(t);
    system.status = 'invalid';
    await t.tap(find.text('下载并安装'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(service.removed, true);
    expect(find.text('重试'), findsOneWidget);
  });
  testWidgets(
    'background completion waits until the user chooses to continue',
    (t) async {
      final (system, _) = await panel(t);
      await t.tap(find.text('下载并安装'));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump(const Duration(seconds: 1));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(system.installs, 0);
      expect(find.text('继续安装'), findsOneWidget);
    },
  );
}
