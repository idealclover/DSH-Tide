import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/desk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'direct_recovery_test.dart' show Lab, until;

void main() {
  test(
    'network changes cannot skip or repeat the pending host trust prompt',
    () async {
      final lab = Lab();
      final gate = Completer<bool>();
      var confirmations = 0;
      final started = lab.start(
        direct: true,
        confirm: (_) {
          confirmations++;
          return gate.future;
        },
      );
      await until(() => confirmations == 1);
      lab.account.networkChanged();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(confirmations, 1);
      expect(lab.host.handshakes, isEmpty);
      gate.complete(false);
      await expectLater(
        started,
        throwsA(
          isA<r.RemoteConnectException>().having(
            (e) => e.code,
            'code',
            'HOST_NOT_TRUSTED',
          ),
        ),
      );
      expect(lab.host.handshakes, isEmpty);
    },
  );

  for (final stallReady in [false, true]) {
    test(
      'handover cancels stalled ${stallReady ? "ready" : "capability discovery"}',
      () async {
        final lab = await Lab().start(direct: true);
        final d = Desk('lab', client: lab.client, account: lab.account)
          ..start();
        addTearDown(d.dispose);
        lab.host.holdNextReady = stallReady;
        lab.host.stallDescribe = !stallReady;
        lab.client.mux.reconnect();
        await until(
          () =>
              !d.online &&
              lab.host.handshakes.length == 2 &&
              (stallReady
                  ? !lab.host.holdNextReady
                  : lab.host.rpcMethods
                            .where((m) => m == 'harness.transport.describe')
                            .length >=
                        2),
          7000,
        );
        lab.host.stallDescribe = false;
        await d.resume(networkChanged: true);
        await until(() => d.connectionEpoch > 0, 3500);
        expect(lab.host.handshakes, hasLength(3));
        expect(lab.carrier.state?.transport, 'lan');
        expect(d.online, true);
        expect(await lab.send('ok'), containsPair('body', 'ok'));
      },
    );
  }

  test(
    'upgradable relay never negotiates a socket-bound relay lease',
    () async {
      final lab = await Lab().start();
      final live = lab.carrier.session;
      final link = lab.server.links[live!.rpc.channel.info.connectionId]!;
      expect(lab.carrier.state?.transport, 'relay');
      expect(lab.server.relayAttachments, hasLength(2));
      expect(link.relayRecoveryTickets, isEmpty);
      expect(link.recoveryTickets, isNotEmpty);
      expect(await lab.carrier.tryDirect(), true);
      await until(() => lab.server.relayAttachments.isEmpty);
      expect(lab.carrier.session, same(live));
      expect(lab.server.leaseRequests, isEmpty);
      expect(lab.host.handshakes, hasLength(1));
      expect(
        await lab.send('after switch'),
        containsPair('body', 'after switch'),
      );
    },
  );

  test(
    'direct, TURN and relay-only devices retain their original recovery lanes',
    () async {
      for (final lab in [
        await Lab().start(direct: true),
        await Lab().start(turn: true),
        await Lab().start(native: false),
      ]) {
        final link = lab
            .server
            .links[lab.carrier.session!.rpc.channel.info.connectionId]!;
        await until(() => lab.server.leaseRequests.isNotEmpty);
        final initial = lab.carrier.state!.transport == 'relay'
            ? link.relayRecoveryTickets
            : link.recoveryTickets;
        expect(
          lab.server.leaseRequests.first['ticket'] == initial[link.client],
          true,
        );
        expect(link.leases.containsKey(link.client), true);
      }
    },
  );

  test(
    'a new network clears old cooldown without tearing down a healthy link',
    () async {
      final lab = await Lab().start();
      final first = lab.client.mux.generation;
      lab.client.mux.reconnect();
      await until(
        () =>
            lab.client.mux.generation != null &&
            lab.client.mux.generation != first,
        8000,
      );
      expect(lab.carrier.state?.transport, 'relay');
      final relay = lab.client.mux.generation;
      lab.account.networkChanged();
      expect(lab.client.mux.generation, same(relay));
      lab.client.mux.reconnect();
      await until(
        () =>
            lab.client.mux.generation != null &&
            lab.client.mux.generation != relay,
        8000,
      );
      expect(lab.carrier.state?.transport, 'lan');
      expect(lab.target.offers, isEmpty);
      final d = Desk('local', client: lab.client, account: lab.account)
        ..start();
      addTearDown(d.dispose);
      final lan = lab.carrier.session;
      await d.resume(networkChanged: true);
      expect(lab.carrier.session, same(lan));
      lab.host.closeRtc();
      await until(() => d.connectionEpoch > 0, 8000);
      // Failure of the previous generation cannot reapply its old cooldown.
      expect(lab.carrier.state?.transport, 'lan');
      expect(lab.target.offers, isEmpty);
    },
  );

  for (final manual in [false, true]) {
    test(
      'retire a stalled native handshake on ${manual ? "manual retry" : "network change"} and reject late completion',
      () async {
        final lab = await Lab().start(direct: true);
        final d = Desk('test', client: lab.client, account: lab.account)
          ..start();
        addTearDown(d.dispose);
        final start = lab.network.clients.length;
        final gate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        lab.network.offerGate = gate.future;
        lab.client.mux.reconnect();
        await until(
          () => !d.online && lab.network.clients.length == start + 1,
          8000,
        );
        final old = lab.network.clients.last;
        await d.resume();
        await d.resume(force: true);
        expect(old.closed, false);
        expect(lab.network.clients, hasLength(start + 1));
        if (manual) {
          await Future<void>.delayed(const Duration(milliseconds: 2100));
        }
        lab.network.offerGate = null;
        final pending = expectLater(
          lab.send('never send'),
          throwsA(isA<r.DshTransportException>()),
        );
        await d.resume(force: manual, networkChanged: !manual);
        await pending;
        await until(() => d.online && d.connectionEpoch == 1, 3000);
        final live = lab.carrier.session;
        expect(old.closed, true);
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(lab.carrier.session, same(live));
        expect(lab.carrier.state?.transport, 'lan');
        expect(lab.delivered, 0);
        expect(lab.host.handshakes, hasLength(2));
        expect(await lab.send('once'), containsPair('body', 'once'));
        expect(lab.delivered, 1);
      },
    );
  }

  test(
    'a handover gives a silent path two short checks, then reopens it',
    () async {
      final lab = await Lab().start(direct: true);
      final d = Desk('test', client: lab.client, account: lab.account)..start();
      addTearDown(d.dispose);
      await until(() => !d.loading);
      int probes() => lab.host.rpcMethods
          .where((m) => m == 'harness.transport.describe')
          .length;
      final baseline = probes();
      lab.host.stallDescribe = true;
      final result = d.resume(networkChanged: true);
      await until(() => probes() >= baseline + 2, 1800);
      lab.host.stallDescribe = false;
      await result.timeout(const Duration(seconds: 2));
      await until(() => d.connectionEpoch > 0, 8000);
      expect(lab.carrier.state?.transport, 'lan');
      expect(lab.host.handshakes, hasLength(2));
    },
  );
}
