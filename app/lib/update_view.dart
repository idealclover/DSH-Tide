import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'device.dart';
import 'download_progress.dart';
import 'files.dart' show readableBytes;
import 'style.dart';
import 'updates.dart';

/// Runs only while a signed, direct-distribution Android build is at rest
/// on the connected home page. The app never wakes the OS for an update.
class HomeUpdateCheck with WidgetsBindingObserver {
  HomeUpdateCheck(this.context, this.idle, this.service);
  final BuildContext context;
  final bool Function() idle;
  final TideUpdater service;
  Timer? _timer;
  bool _disposed = false;
  bool get _safe =>
      !_disposed &&
      context.mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.of(context)?.isCurrent == true &&
      idle();
  void start() {
    WidgetsBinding.instance.addObserver(this);
    schedule();
  }

  void schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 6), _check);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      schedule();
    } else {
      _timer?.cancel();
    }
  }

  Future<void> _check() async {
    if (!_safe) return;
    try {
      final info = await service.platform.info();
      if (info == null || !_safe) return;
      await service.clean(info);
      if (!_safe) return;
      final release = await service.automatic(info);
      if (release == null || !_safe) return;
      final current = await service.platform.info();
      if (current == null ||
          !current.automatic ||
          release.code <= current.skipped ||
          !_safe) {
        return;
      }
      if (context.mounted) {
        await sheet<void>(
          context,
          UpdatePanel(service, current, offer: release),
        );
      }
    } catch (_) {
      /* Manual check surfaces actionable errors. */
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}

class CheckUpdateButton extends StatefulWidget {
  const CheckUpdateButton(this.service, {super.key});
  final TideUpdater service;
  @override
  State<CheckUpdateButton> createState() => _CheckUpdateButtonState();
}

class _CheckUpdateButtonState extends State<CheckUpdateButton> {
  InstalledBuild? buildInfo;
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final info = await widget.service.platform.info();
      if (mounted) setState(() => buildInfo = info);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final info = buildInfo;
    if (info == null) return const SizedBox.shrink();
    return TextButton(
      onPressed: () async {
        await sheet<void>(context, UpdatePanel(widget.service, info));
        if (mounted) await _read();
      },
      child: const Text('检查更新'),
    );
  }
}

enum _Step {
  checking,
  latest,
  available,
  fetching,
  verifying,
  permission,
  ready,
  opened,
  error,
  unsupported,
}

class UpdatePanel extends StatefulWidget {
  const UpdatePanel(this.service, this.installed, {super.key, this.offer});
  final TideUpdater service;
  final InstalledBuild installed;
  final AndroidRelease? offer;
  @override
  State<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<UpdatePanel> {
  TideUpdater get updater => widget.service;
  InstalledBuild get buildInfo => widget.installed;
  late bool automatic = buildInfo.automatic;
  AndroidRelease? release;
  _Step phase = _Step.checking;
  String? error;
  int bytes = 0;
  bool busy = false;
  DownloadControl? control;
  bool get manual => widget.offer == null;
  bool get visible =>
      mounted &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    unawaited(check());
  }

  @override
  void dispose() {
    control?.cancel();
    super.dispose();
  }

  void transition(_Step step, [String? message]) {
    if (!mounted) return;
    setState(() {
      phase = step;
      error = message;
    });
  }

  Future<void> check() async {
    if (busy) return;
    busy = true;
    transition(_Step.checking);
    try {
      final found = widget.offer ?? await updater.check(buildInfo);
      if (!mounted) return;
      release = found;
      if (found == null) {
        transition(_Step.latest);
      } else {
        transition(
          await updater.cached(buildInfo, found)
              ? _Step.ready
              : _Step.available,
        );
      }
    } catch (e) {
      transition(
        _Step.error,
        e is UpdateProblem ? e.message : '暂时无法检查更新，请检查网络后重试。',
      );
    } finally {
      busy = false;
    }
  }

  Future<void> download() async {
    final item = release;
    if (item == null || busy) return;
    busy = true;
    bytes = 0;
    final handle = control = DownloadControl();
    transition(_Step.fetching);
    try {
      int shown = 0;
      final lastUpdate = Stopwatch()..start();
      await updater.download(buildInfo, item, handle, (count) {
        if (!mounted || handle.cancelled) return;
        if (shown == 0 ||
            count == item.size ||
            count - shown >= 128 * 1024 ||
            lastUpdate.elapsedMilliseconds >= 150) {
          shown = count;
          lastUpdate.reset();
          setState(() {
            bytes = count;
          });
        }
      });
      if (!mounted || handle.cancelled) return;
      await installVerified(item);
    } catch (e) {
      if (handle.cancelled) {
        transition(_Step.available);
      } else {
        transition(
          _Step.error,
          e is UpdateProblem
              ? e.message
              : e is FileSystemException
              ? '无法保存安装包，请检查可用空间。'
              : '下载中断了，请检查网络后重试。',
        );
      }
    } finally {
      control = null;
      busy = false;
    }
  }

  Future<void> continueInstall() async {
    if (busy || release == null) return;
    busy = true;
    try {
      if (phase == _Step.permission) {
        transition(_Step.permission);
        final allowed = await updater.platform.settings();
        if (!mounted) return;
        if (!allowed) {
          transition(_Step.permission, '尚未允许安装，安装包已保留。');
          return;
        }
        // Android can deliver the settings result before our window regains focus.
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      await installVerified(release!);
    } catch (_) {
      transition(_Step.unsupported, '无法打开系统安装器。你也可以用浏览器下载。');
    } finally {
      busy = false;
    }
  }

  Future<void> installVerified(AndroidRelease item) async {
    if (!visible) {
      transition(_Step.ready);
      return;
    }
    transition(_Step.verifying);
    final result = await updater.platform.install(item);
    if (!mounted) return;
    if (result.startsWith('invalid:')) {
      await updater.discard(buildInfo, item);
      transition(_Step.error, switch (result.substring(8)) {
        'missing' => '安装包已被清理，请重新下载。',
        'archive' => '系统无法读取安装包，请重新下载。',
        'signer' => '签名与当前应用不一致，已停止安装。',
        'version' || 'target' || 'package' => '安装包与当前版本不匹配，已停止安装。',
        _ => '安装包校验未通过，已移除。请重新下载。',
      });
      return;
    }
    switch (result) {
      case 'permission':
        transition(_Step.permission);
      case 'opened':
        transition(_Step.opened);
      case 'ready':
        transition(_Step.ready);
      case 'invalid':
        await updater.discard(buildInfo, item);
        transition(_Step.error, '安装包校验未通过，已移除。请重新下载。');
      default:
        transition(_Step.unsupported, '无法启动系统安装器，可改用浏览器下载。');
    }
  }

  Future<void> skip() async {
    if (busy || release == null) return;
    try {
      await updater.platform.save(skip: release!.code);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) context.tell('未能记住选择，请重试。');
    }
  }

  Future<void> toggle(bool value) async {
    try {
      await updater.platform.save(automatic: value);
      if (mounted) setState(() => automatic = value);
    } catch (_) {
      if (mounted) context.tell('未能保存设置。');
    }
  }

  Future<void> browser() async {
    try {
      if (await openExternal(release!.uri)) return;
    } catch (_) {}
    if (mounted) context.tell('无法打开浏览器，请稍后重试。');
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final item = release;
    final size = item == null ? '' : readableBytes(item.size);
    final fetching = phase == _Step.fetching;
    final checking = phase == _Step.checking || phase == _Step.verifying;
    final title = switch (phase) {
      _Step.checking => '正在检查更新',
      _Step.latest => '已是最新版本',
      _Step.fetching => '正在下载',
      _Step.verifying => '正在校验安装包',
      _Step.permission => '允许安装更新',
      _Step.ready || _Step.opened => '安装包已就绪',
      _Step.unsupported => '暂时无法安装',
      _Step.error => item == null ? '未能检查更新' : '未能完成下载',
      _Step.available => '发现新版本',
    };
    final (label, action) = switch (phase) {
      _Step.available => ('下载并安装', download),
      _Step.error => ('重试', item == null ? check : download),
      _Step.permission => ('前往系统设置', continueInstall),
      _Step.ready || _Step.opened => ('继续安装', continueInstall),
      _Step.unsupported => ('用浏览器下载', browser),
      _ => ('', null),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (checking)
              const TideActivity(markSize: 48)
            else
              const TideMark(size: 48),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(title, style: ctx.t.titleLarge),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item == null
                        ? '潮信 ${buildInfo.version}'
                        : 'v${item.version} · $size',
                    style: ctx.t.bodyMedium!.copyWith(
                      color: ctx.c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '关闭',
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(CupertinoIcons.xmark, size: 18),
            ),
          ],
        ),
        if (item != null && phase == _Step.available) ...[
          const SizedBox(height: 16),
          for (final note in item.notes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 5, right: 13, top: 8),
                    child: Icon(Icons.circle, size: 6, color: ctx.c.primary),
                  ),
                  Expanded(
                    child: Text(
                      note,
                      style: ctx.t.bodyLarge!.copyWith(height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (fetching && item != null) ...[
          const SizedBox(height: 12),
          DownloadProgress(received: bytes, total: item.size, compact: true),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => control?.cancel(),
            child: const Text('取消下载'),
          ),
        ],
        if (error != null ||
            phase == _Step.permission ||
            phase == _Step.opened) ...[
          const SizedBox(height: 16),
          Text(
            error ??
                (phase == _Step.permission
                    ? '请在系统设置中允许潮信安装应用。返回后，仍需你在系统安装页确认。'
                    : '如果刚才取消了安装，可以继续，无需重新下载。'),
            style: ctx.t.bodyMedium!.copyWith(
              height: 1.55,
              color: error == null ? ctx.c.onSurfaceVariant : ctx.c.error,
            ),
          ),
        ],
        if (action != null) ...[
          const SizedBox(height: 22),
          FilledButton(onPressed: action, child: Text(label)),
        ],
        if (item != null && phase == _Step.available)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('稍后再说'),
              ),
              TextButton(onPressed: skip, child: const Text('跳过此版')),
            ],
          ),
        if (manual && !fetching && phase != _Step.verifying) ...[
          const SizedBox(height: 12),
          const Divider(),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('自动检查更新'),
            subtitle: Text('每天最多一次，仅在空闲首页提醒。', style: ctx.t.bodySmall),
            value: automatic,
            onChanged: toggle,
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }
}
