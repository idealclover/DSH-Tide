import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/direct_recovery.dart';
import 'package:dsh_tide/network_wakeup.dart';
import 'package:flutter_test/flutter_test.dart';

class _Candidate extends Fake implements r.RemoteTunnelCarrier {
  @override
  r.PathMemory pathMemory = r.PathMemory();
  @override
  r.RemoteHostSession? get session => null;

  int attempts = 0;
  @override
  bool canTryDirect = true;
  @override
  Future<bool> tryDirect() async => ++attempts >= 4;
  @override
  void cancelDirectAttempt() {}
}

class _SlowCandidate extends _Candidate {
  final gate = Completer<bool>();
  @override
  Future<bool> tryDirect() async {
    if (++attempts == 1) return gate.future;
    if (attempts == 2) throw StateError('native unavailable');
    return true;
  }
}

void main() {
  testWidgets('changes survive suspension and lost/available coalesce', (
    t,
  ) async {
    final wakes = <bool>[];
    final listener = NetworkWakeup(({required changed}) => wakes.add(changed));
    listener.changed();
    await t.pump(const Duration(milliseconds: 220));
    listener.changed();
    await t.pump(const Duration(milliseconds: 319));
    expect(wakes, isEmpty);
    await t.pump(const Duration(milliseconds: 1));
    expect(wakes, [true]);
    listener.changed();
    listener.visibility(false);
    await t.pump(const Duration(minutes: 2));
    expect(wakes, [true]);
    listener.visibility(true);
    listener.visibility(false);
    listener.changed();
    listener.changed();
    await t.pump(const Duration(seconds: 5));
    expect(wakes, [true, true]);
    listener.visibility(true);
    listener.visibility(false);
    listener.visibility(true);
    listener.changed();
    listener.dispose();
    await t.pump(const Duration(seconds: 1));
    expect(wakes, [true, true, true, false]);
  });

  testWidgets(
    'a network change during recovery survives a failed attempt without overlapping it',
    (t) async {
      final carrier = _SlowCandidate();
      final recovery = DirectRecovery(carrier)..start();
      await t.pump(const Duration(seconds: 1));
      carrier.pathMemory = r.PathMemory(handover: true);
      recovery.wake(manual: false);
      await t.pump(const Duration(seconds: 4));
      expect(carrier.attempts, 1);
      carrier.gate.complete(false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(carrier.attempts, 2);
      await t.pump(const Duration(seconds: 3));
      expect(carrier.attempts, 3);
      await t.pump(const Duration(minutes: 10));
      expect(carrier.attempts, 3);
      recovery.stop();
    },
  );
  testWidgets(
    'foreground backoff stops on success, pause and unsupported links',
    (t) async {
      final carrier = _Candidate();
      final recovery = DirectRecovery(carrier)..start();
      await t.pump(const Duration(milliseconds: 999));
      expect(carrier.attempts, 0);
      await t.pump(const Duration(milliseconds: 1));
      expect(carrier.attempts, 1);
      await t.pump(const Duration(seconds: 2));
      expect(carrier.attempts, 1);
      await t.pump(const Duration(seconds: 1));
      expect(carrier.attempts, 2);
      await t.pump(const Duration(seconds: 6));
      expect(carrier.attempts, 2);
      recovery.stop();
      await t.pump(const Duration(minutes: 2));
      expect(carrier.attempts, 2);
      recovery.start();
      recovery.wake(manual: false);
      await t.pump(const Duration(milliseconds: 449));
      expect(carrier.attempts, 2);
      await t.pump(const Duration(milliseconds: 1));
      expect(carrier.attempts, 3);
      recovery.wake(manual: true);
      await t.pump(Duration.zero);
      expect(carrier.attempts, 4);
      await t.pump(const Duration(minutes: 12));
      expect(carrier.attempts, 4);
      carrier.canTryDirect = false;
      recovery.start();
      await t.pump(const Duration(seconds: 8));
      expect(carrier.attempts, 4);
      recovery.stop();
    },
  );
}
