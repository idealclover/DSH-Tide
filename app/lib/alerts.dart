import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/services.dart';

import 'host_preferences.dart';

enum AlertKind {
  reply('有新回复'),
  failure('本轮未能完成'),
  question('有问题等你回复'),
  approval('有操作等你批准');

  const AlertKind(this.label);
  final String label;
}

typedef TideAlert = ({String id, String? request, AlertKind kind});

// Mnemon creates a fresh UUID for each maintenance task. These IDs are
// available even when sessionStatus arrives before creation or archiving.
final _mnemonTask = RegExp(
  r'^mnemon-(?:review(?:-owner)?|task|run)-v1-'
  r'[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

bool isBackgroundSession(String id) =>
    id.startsWith('fedsa-') ||
    (id.startsWith('mnemon-') && _mnemonTask.hasMatch(id));

/// Keep notification IDs opaque outside Dart. A tap only resolves against
/// sessions on this account and computer, never against arbitrary intent data.
class TideAlerts {
  TideAlerts(this.store, this.key);
  final r.SecretStore store;
  final String key;
  static const channel = MethodChannel('cn.idealclover.tide/notifications');
  static TideAlerts? _attached;

  static Future<TideAlerts> connect(HostPreferences preferences) async {
    final key = 'tide.alerts.${preferences.scope}';
    return TideAlerts(preferences.store, key)
      .._seed = await preferences.store.read(key);
  }

  String? _seed, _pending;
  bool _closed = false, _baseline = false;
  bool foreground = true;
  bool get enabled => _seed != null;
  String? visible;
  void Function(TideAlert alert)? show;
  void Function(String id)? dismiss;
  void Function()? tapped;
  bool Function(String id)? hidden;
  final _turns = <String, int>{};
  final _seen = <(String, String)>{};
  // Keep source events separate from the single notification shown per chat.
  final _requests = <String, List<TideAlert>>{};
  final _replies = <String, TideAlert>{};
  final _shown = <String, (TideAlert, int)>{};
  final _native = <String>{};
  final _batch = <String>{};
  Timer? _timer;
  bool get pending => _pending != null;

  String _tag(String id) =>
      sha256.convert(utf8.encode('$_seed/$id')).toString();

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> attach() async {
    _attached = this;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'tap') await _take();
    });
    await _take();
    await checkPermission();
  }

  Future<void> checkPermission() async {
    if (enabled && await _call<bool>('allowed') == false && !_closed) {
      try {
        await enable(false);
      } catch (_) {
        _seed = null;
      }
    }
  }

  Future<void> _take() async {
    final tag = await _call<String>('take');
    if (enabled && !_closed && tag != null && tag.length == 64) {
      _pending = tag;
      tapped?.call();
    }
  }

  ({String id, String? request})? resolve(
    Iterable<String> ids,
    Map<String, String> requests,
  ) {
    if (!enabled || _pending == null) return null;
    for (final id in {...requests.keys, ...ids}) {
      if (_tag(id) == _pending) {
        _pending = null;
        if (!allows(id)) return null;
        return (id: id, request: _priority(id)?.request ?? requests[id]);
      }
    }
    return null;
  }

  Future<bool> enable(bool value) async {
    if (_closed) return false;
    if (value) {
      if (await _call<bool>('request') != true || _closed) return false;
      if (enabled) return true;
      final random = Random.secure();
      final seed = base64Url.encode(
        List.generate(24, (_) => random.nextInt(256)),
      );
      await store.write(key, seed);
      _seed = seed;
    } else {
      _seed = null;
      _pending = null;
      await clearDelivered();
      await store.delete(key);
    }
    return true;
  }

  bool allows(String id) =>
      id.isNotEmpty && !isBackgroundSession(id) && hidden?.call(id) != true;

  bool _eligible(String id) =>
      _baseline &&
      enabled &&
      !_closed &&
      !(foreground && visible == id) &&
      allows(id);

  // Session metadata and read statuses arrive on independent streams. Revoke
  // both queued and visible alerts, retaining deduplication across unarchive.
  void pruneHidden() {
    for (final id in {..._requests.keys, ..._replies.keys, ..._shown.keys}) {
      if (!allows(id)) {
        _requests.remove(id);
        _replies.remove(id);
        _cancel(id);
      }
    }
  }

  TideAlert? _priority(String id) {
    final active = _requests[id];
    return active?.where((a) => a.kind == AlertKind.approval).firstOrNull ??
        active?.firstOrNull ??
        _replies[id];
  }

  String title(TideAlert alert) {
    final n = _requests[alert.id]?.length ?? 0;
    return n > 1 ? '$n 项待处理' : alert.kind.label;
  }

  void read(String id, int completed, int read, {bool failed = false}) {
    if (isBackgroundSession(id)) return;
    final previous = _turns[id] ?? 0;
    _turns[id] = max(completed, previous);
    if (completed <= read) {
      if (read >= previous && _replies.remove(id) != null) _reconcile(id);
    } else if (completed > previous && _eligible(id)) {
      _replies[id] = (
        id: id,
        request: null,
        kind: failed ? AlertKind.failure : AlertKind.reply,
      );
      _reconcile(id, fresh: true);
    }
  }

  void baselineReady() => _baseline = true;
  void requests(Iterable<TideAlert> active) {
    final next = <String, List<TideAlert>>{};
    final fresh = <String>{};
    for (final alert in active) {
      if (isBackgroundSession(alert.id)) continue;
      final added = _seen.add((alert.id, alert.request!));
      final notify = added && _eligible(alert.id);
      if (notify) fresh.add(alert.id);
      // Do not revive a baseline or suppressed request on a later reply.
      if (notify || (_requests[alert.id]?.contains(alert) ?? false)) {
        (next[alert.id] ??= []).add(alert);
      }
    }
    final changed = {..._requests.keys, ...next.keys};
    _requests
      ..clear()
      ..addAll(next);
    for (final id in changed) {
      if (fresh.contains(id) || _batch.contains(id) || _shown.containsKey(id)) {
        _reconcile(id, fresh: fresh.contains(id));
      }
    }
    while (_seen.length > 1024) {
      _seen.remove(_seen.first);
    }
  }

  void _reconcile(String id, {bool fresh = false}) {
    final target = _priority(id);
    if (target == null) {
      _cancel(id);
      return;
    }
    if (_shown[id] == (target, _requests[id]?.length ?? 0) &&
        !(fresh && target.request == null)) {
      return;
    }
    _batch.add(id);
    _timer ??= Timer(const Duration(milliseconds: 300), _flush);
  }

  void _flush() {
    _timer = null;
    if (!enabled || _closed) return;
    final ids = _batch.toList();
    _batch.clear();
    for (final id in ids) {
      final alert = _priority(id);
      if (alert == null || !_eligible(id)) {
        _cancel(id);
        continue;
      }
      _shown[id] = (alert, _requests[id]?.length ?? 0);
      if (foreground && show != null) {
        if (_native.remove(id)) unawaited(_call<void>('cancel', _tag(id)));
        show!(alert);
      } else {
        final update = !_native.add(id);
        unawaited(
          _call<void>('show', {
            'tag': _tag(id),
            'title': title(alert),
            if (update) 'silent': true,
          }),
        );
      }
    }
  }

  void _cancel(String id) {
    _batch.remove(id);
    if (_shown.remove(id) != null) dismiss?.call(id);
    if (_native.remove(id) && enabled) {
      unawaited(_call<void>('cancel', _tag(id)));
    }
  }

  Future<void> clearDelivered() async {
    _timer?.cancel();
    _timer = null;
    for (final id in _shown.keys) {
      dismiss?.call(id);
    }
    _batch.clear();
    _shown.clear();
    _replies.clear();
    _requests.clear();
    _native.clear();
    await _call<void>('clear');
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    if (_attached == this) {
      _attached = null;
      channel.setMethodCallHandler(null);
    }
    hidden = null;
    tapped = null;
    show = null;
    dismiss = null;
  }
}
