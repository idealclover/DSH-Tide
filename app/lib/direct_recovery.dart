import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart' as r;

/// A fresh probe is cheap compared with disconnecting an authenticated host.
/// Only one foreground session owns a timer. Backgrounding does not close a
/// healthy path or interrupt a drain already acknowledged by the host.
class DirectRecovery {
  DirectRecovery(this.carrier, {this.changed});
  final void Function()? changed;
  bool get trying => _trying;
  final r.RemoteTunnelCarrier carrier;
  static const _backoff = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 7),
    Duration(seconds: 15),
    Duration(seconds: 45),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  Timer? _timer;
  int _generation = 0;
  int _stage = 0;
  bool _trying = false;
  final _attemptAge = Stopwatch();
  Duration? _wakeAfterAttempt;

  void stop() {
    _generation++;
    _stage = 0;
    _timer?.cancel();
    _timer = null;
    _trying = false;
    _wakeAfterAttempt = null;
    carrier.cancelDirectAttempt();
  }

  /// A new session can be on a different gateway, even for the same host.
  void start() {
    stop();
    _schedule(_backoff.first);
  }

  void wake({required bool manual}) {
    final delay = manual ? Duration.zero : const Duration(milliseconds: 450);
    if (_trying) {
      // A change of network during ICE must not get lost behind a backoff.
      if (_wakeAfterAttempt == null || manual) _wakeAfterAttempt = delay;
      if (manual && _attemptAge.elapsed >= const Duration(seconds: 2)) {
        carrier.cancelDirectAttempt();
      }
      return;
    }
    _timer?.cancel();
    _stage = 0;
    _schedule(delay, resumed: !manual);
  }

  void _schedule(Duration delay, {bool resumed = false}) {
    if (!carrier.canTryDirect) return;
    final generation = _generation;
    final memory = carrier.pathMemory;
    final wait = delay == Duration.zero
        ? delay
        : memory.automaticDelay(delay, resumed: resumed);
    _timer = Timer(wait, () async {
      if (generation != _generation ||
          !carrier.canTryDirect ||
          !identical(carrier.pathMemory, memory)) {
        return;
      }
      final session = carrier.session;
      memory.beginning(resumed: resumed);
      _trying = true;
      _attemptAge
        ..reset()
        ..start();
      changed?.call();
      try {
        if (await carrier.tryDirect()) return;
      } catch (_) {
        // Native or diagnostics errors must not stop future attempts.
      } finally {
        if (generation == _generation) {
          _attemptAge.stop();
          _trying = false;
          changed?.call();
        }
      }
      if (generation != _generation) return;
      // A queued wake belongs to the current network, even if the failed
      // attempt started on the previous one. Never carry over its misses.
      final wake = _wakeAfterAttempt;
      if (wake != null) {
        _wakeAfterAttempt = null;
        _stage = 0;
        _schedule(wake, resumed: wake != Duration.zero);
        return;
      }
      if (!identical(carrier.pathMemory, memory) ||
          !identical(session, carrier.session)) {
        return;
      }
      if (carrier.canTryDirect && session != null && !session.isClosed) {
        memory.missed();
      }
      if (_stage < _backoff.length - 1) _stage++;
      _schedule(_backoff[_stage]);
    });
  }
}
