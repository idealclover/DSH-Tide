import 'dart:async';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/desk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_remote.dart';
import 'support/fake_rtc.dart';
import 'support/upgrade_target.dart';

Future<void> until(bool Function() check, [int ms = 4000]) async {
  final elapsed = Stopwatch()..start();
  while (!check()) {
    if (elapsed.elapsedMilliseconds > ms) {
      throw TimeoutException('did not observe requested state');
    }
    await Future<void>.delayed(const Duration(milliseconds: 12));
  }
}

class Lab {
  final network = FakeRtcNetwork();
  late final target = UpgradeTarget(network);
  late final FakeRemoteServer server;
  late final FakeRemoteHost host;
  late final r.RemoteAccount account;
  late final r.DshClient client;
  late final r.RemoteTunnelCarrier carrier;
  FakeHostConnection get connection =>
      host.connections[carrier.session!.rpc.channel.info.connectionId]!;
  int delivered = 0;
  Future<Lab> start({
    bool supported = true,
    bool native = true,
    bool direct = false,
    bool turn = false,
    bool attach = true,
    bool permitted = true,
    r.HostTrustPrompt? confirm,
  }) async {
    server = await FakeRemoteServer.start();
    server
      ..webrtc = permitted
      ..relayAttach = attach
      ..controlResume = attach;
    if (turn) {
      server.iceServers = [
        {
          'urls': ['turn:turn.example.org'],
          'username': 'local',
          'credential': 'fixture',
        },
      ];
    }
    host = await FakeRemoteHost.start(server);
    host
      ..webrtc = true
      ..rtcNetwork = network
      ..upgrade = target.handle;
    if (supported) {
      host.capabilities = [...host.capabilities, 'remote.transport.upgrade.v1'];
    }
    if (!direct) {
      network.policyOutcomes[r.RemoteIceTransportPolicy.all] =
          FakeRtcOutcome.fail;
    }
    account = r.RemoteAccount(
      secrets: r.MemorySecretStore(),
      serverUrl: server.url,
      peerConnector: native ? network.connector : null,
    );
    addTearDown(() async {
      await account.close();
      await host.close();
      await server.close();
      expect(server.protocolErrors, isEmpty);
    });
    await account.loginWithPassword(
      FakeRemoteServer.account,
      FakeRemoteServer.password,
    );
    final work = (await account.listHosts()).single;
    client = await account.connectHost(
      work,
      confirmNewHost: confirm ?? (_) async => true,
    );
    carrier = client.carrier as r.RemoteTunnelCarrier;
    host.handlers['session/prompt'] = (args) {
      delivered++;
      return {
        'ok': true,
        'value': {'accepted': true, 'body': args['body']},
      };
    };
    host.handlers['tideMobile/page'] = (args) => {
      'ok': true,
      'value': {
        'next': null,
        'unreadCount': 0,
        'engines': ['dsh'],
        'providers': [],
        'items': [],
      },
    };
    host.onOpen = (s) {
      if (s.endpoint == 'sessionStatus/follow') {
        s.push({'type': 'baseline', 'items': []});
      }
      if (s.endpoint == 'workspace/follow') {
        s.push({
          'type': 'baseline',
          'value': {'items': []},
        });
      }
    };
    network.policyOutcomes.clear();
    return this;
  }

  Future<Object?> send(String text) =>
      client.rpc.call('session/prompt', {'body': text});
}

void main() {
  test(
    'response time follows the authenticated path without extra handshakes',
    () async {
      final lab = await Lab().start();
      final carrier = lab.carrier;
      expect(carrier.state?.transport, 'relay');
      expect(carrier.lastResponse, isNotNull);
      expect(await carrier.tryDirect(), isTrue);
      expect(carrier.state?.transport, 'lan');
      expect(carrier.lastResponse, isNull);
      final measured = carrier.probeUpdates.first;
      expect(await carrier.probe(), isTrue);
      await measured.timeout(const Duration(seconds: 2));
      expect(carrier.lastResponse, isNotNull);
      lab.account.networkChanged();
      expect(carrier.lastResponse, isNull);
      expect(lab.host.handshakes, hasLength(1));
    },
  );

  test(
    'foreground LAN reconnect may retry once within cooldown, never loops on flapping links',
    () async {
      final lab = await Lab().start(direct: true);
      lab.account.allowLanRetry = () => true;
      lab.host.closeRtc();
      await until(
        () =>
            lab.host.handshakes.length >= 2 &&
            lab.carrier.state?.transport == 'lan',
        8500,
      );
      expect(lab.target.offers, isEmpty);
      lab.host.closeRtc();
      await until(
        () =>
            lab.host.handshakes.length >= 3 &&
            lab.carrier.state?.transport == 'relay',
        8500,
      );
      expect(await lab.send('once'), containsPair('body', 'once'));
      expect(lab.delivered, 1);
    },
  );
  test(
    'a slow probe cannot close a session with other authenticated traffic',
    () async {
      final lab = await Lab().start();
      final link = lab.carrier.session!;
      lab.host.stallDescribe = true;
      final seen = link.rpc.events.firstWhere((e) => e.event == 'ongoing');
      final checking = lab.carrier.probe(
        timeout: const Duration(milliseconds: 330),
      );
      await Future<void>.delayed(const Duration(milliseconds: 35));
      lab.connection.event('ongoing', 'progress');
      await seen.timeout(const Duration(seconds: 2));
      // A payload arrives again during confirmation even if both probes
      // are delayed. A single unrelated packet is not an indefinite lease.
      await Future<void>.delayed(const Duration(milliseconds: 390));
      lab.connection.event('ongoing', 'another');
      expect(await checking, isTrue);
      expect(lab.carrier.session, same(link));
      lab.host.stallDescribe = false;
      expect(await lab.send('after'), containsPair('body', 'after'));
      expect(lab.host.handshakes, hasLength(1));
    },
  );
  test(
    'a candidate-less return from background retires without replacing Relay',
    () async {
      final lab = await Lab().start();
      final link = lab.carrier.session;
      lab.network
        ..outcome = FakeRtcOutcome.silent
        ..suppressLocalIce = true;
      final ok = await lab.carrier.tryDirect().timeout(
        const Duration(seconds: 6),
      );
      expect(ok, isFalse);
      expect(lab.carrier.session, same(link));
      expect(lab.network.clients.last.closed, true);
      expect(
        await lab.send('during retry'),
        containsPair('body', 'during retry'),
      );
      lab.network
        ..suppressLocalIce = false
        ..outcome = FakeRtcOutcome.open;
      expect(await lab.carrier.tryDirect(), true);
      expect(lab.carrier.session, same(link));
      expect(lab.delivered, 1);
      expect(lab.host.handshakes, hasLength(1));
    },
  );
  test(
    'background loss → relay → verified direct, no duplicate prompt, stable subscription and drafts',
    () async {
      final lab = await Lab().start(direct: true);
      final d = Desk('local', client: lab.client)..start();
      addTearDown(d.dispose);
      expect(d.connection, '局域网直连');
      d.drafts['s'] = '未发送的内容';
      d.setForeground(false);
      lab.host.closeRtc();
      await until(
        () => lab.host.handshakes.length > 1 && d.connection == 'Relay 中继',
        8000,
      );
      final link = lab.carrier.session!;
      final gen = lab.client.mux.generation;
      final epoch = d.connectionEpoch;
      expect(lab.carrier.canTryDirect, isTrue);
      expect(
        link.networkDiagnostics?.fallbackReason,
        r.RemoteNetworkFallbackReason.directRecentlyFailed,
      );
      expect(lab.target.offers, isEmpty);
      final messages = <String>[];
      final sub = link.rpc.events
          .where((e) => e.event == 'sample')
          .listen((e) => messages.add(e.data as String));
      addTearDown(sub.cancel);
      final before = Completer<void>();
      lab.host.beforeUnaryResponse = (name) async {
        if (name == 'session/prompt') await before.future;
      };
      final pending = lab.send('只发送一次');
      await until(() => lab.delivered == 1);
      lab.target
        ..mode = 'P2P'
        ..closeOld = false
        ..duringDrain = (c) => c.event('sample', 'relay');
      lab.network.stats = pairStats(
        'srflx',
        '203.0.113.5',
        'host',
        '192.168.2.12',
      );
      d.setForeground(true);
      await Future.wait([d.resume(), d.resume(), d.resume()]);
      await until(() => d.connection == 'P2P 直连');
      before.complete();
      expect(await pending, containsPair('body', '只发送一次'));
      lab.connection.event('sample', 'p2p');
      await until(() => messages.length == 2);
      expect(messages, ['relay', 'p2p']);
      expect(lab.delivered, 1);
      expect(lab.host.handshakes, hasLength(2));
      expect(lab.target.offers, hasLength(1));
      expect(lab.target.drains, 1);
      expect(lab.carrier.session, same(link));
      expect(lab.client.mux.generation, same(gen));
      expect(d.connectionEpoch, epoch);
      expect(d.drafts['s'], '未发送的内容');
      expect(link.networkDiagnostics?.transportMode, r.RemoteTransportMode.p2p);
      expect(link.networkDiagnostics?.fallbackReason, isNull);
      expect(lab.network.clients.last.remoteCandidates, hasLength(1));
      await until(() => lab.server.relayAttachments.isEmpty);
      final longText = 'tide' * 70000;
      expect(await lab.send(longText), containsPair('body', longText));
      expect(lab.target.frames, greaterThan(30));
      expect(lab.network.clients.last.sent, greaterThan(30));
    },
  );
  test(
    'in-band switch tolerates old relay node detaching before confirmation',
    () async {
      final lab = await Lab().start();
      expect(lab.carrier.state?.transport, 'relay');
      final gate = Completer<void>();
      lab.target.waitForDrain = gate.future;
      final promotion = lab.carrier.tryDirect();
      await until(() => lab.target.drains == 1);
      await until(() => lab.server.relayAttachments.isEmpty);
      expect(
        await lab.carrier.probe(timeout: const Duration(milliseconds: 20)),
        isTrue,
      );
      final message = lab.send('during drain');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lab.delivered, 0);
      expect(lab.carrier.state?.transport, 'relay');
      gate.complete();
      expect(await promotion, isTrue);
      expect(await message, containsPair('accepted', true));
      expect(lab.delivered, 1);
      expect(lab.carrier.state?.transport, 'lan');
      expect(lab.host.handshakes, hasLength(1));
    },
  );
  test(
    'control-only relay remains usable through failed ICE, refusal, unknown or relayed stats',
    () async {
      final lab = await Lab().start(attach: false);
      final initial = lab.carrier.session;
      lab.network.outcome = FakeRtcOutcome.fail;
      expect(await lab.carrier.tryDirect(), false);
      lab.network.outcome = FakeRtcOutcome.open;
      lab.target.refuse = true;
      expect(await lab.carrier.tryDirect(), false);
      lab.target.refuse = false;
      lab.network.stats = lab.network.turnStats;
      expect(await lab.carrier.tryDirect(), false);
      lab.network.stats = [];
      expect(await lab.carrier.tryDirect(), false);
      expect(lab.carrier.session, same(initial));
      expect(lab.carrier.state?.transport, 'relay');
      expect(lab.target.drains, 0);
      expect(await lab.send('healthy relay'), containsPair('accepted', true));
      lab.network.stats = pairStats('host', '10.0.0.2', 'host', '10.0.0.4');
      expect(await lab.carrier.tryDirect(), true);
      expect(await lab.send('LAN'), containsPair('body', 'LAN'));
      expect(lab.host.handshakes, hasLength(1));
    },
  );
  test(
    'TURN can recover without a fresh mux or a second Noise session',
    () async {
      final lab = await Lab().start(turn: true);
      expect(lab.carrier.state?.transport, 'turn');
      final gen = lab.client.mux.generation;
      expect(await lab.carrier.tryDirect(), true);
      expect(lab.carrier.state?.transport, 'lan');
      expect(lab.client.mux.generation, same(gen));
      expect(lab.host.handshakes, hasLength(1));
      expect(await lab.send('upgrade'), containsPair('body', 'upgrade'));
    },
  );
  test(
    'manual checks coalesce and a paused native offer cannot take over later',
    () async {
      final lab = await Lab().start();
      final d = Desk('local', client: lab.client)..start();
      addTearDown(d.dispose);
      final gate = Completer<void>();
      lab.network.creationGate = gate.future;
      final starts = lab.network.clients.length;
      await Future.wait([d.resume(force: true), d.resume(force: true)]);
      await until(() => lab.network.clients.length > starts);
      expect(lab.network.clients.length, starts + 1);
      d.setForeground(false);
      lab.network.creationGate = null;
      gate.complete();
      await until(() => lab.network.clients.last.closed);
      expect(lab.target.offers, isEmpty);
      expect(await lab.send('still here'), containsPair('body', 'still here'));
      d.setForeground(true);
      await d.resume(force: true);
      await until(() => d.connection == '局域网直连');
      expect(lab.target.drains, 1);
    },
  );
  test(
    'late activate after cancellation is scoped to the abandoned candidate',
    () async {
      final lab = await Lab().start();
      final gate = Completer<void>();
      lab.target.waitForActivation = gate.future;
      final outcome = lab.carrier.tryDirect();
      await until(
        () => lab.host.rpcMethods.contains('remote.transport.upgrade.activate'),
      );
      lab.carrier.cancelDirectAttempt();
      expect(await outcome, isFalse);
      gate.complete();
      await until(() => lab.target.aborts == 1);
      expect(lab.target.drains, 0);
      expect(await lab.send('cancelled'), containsPair('body', 'cancelled'));
      expect(await lab.carrier.tryDirect(), true);
    },
  );
  test(
    'older Host, disabled WebRTC, relay-only devices and healthy direct never probe',
    () async {
      for (final lab in [
        await Lab().start(supported: false),
        await Lab().start(permitted: false),
        await Lab().start(native: false),
        await Lab().start(direct: true),
      ]) {
        expect(lab.carrier.canTryDirect, isFalse);
        expect(await lab.carrier.tryDirect(), isFalse);
        expect(lab.target.offers, isEmpty);
      }
    },
  );
  test(
    'a newly connected relay upgrades on its own without a refresh or network event',
    () async {
      final lab = await Lab().start();
      final d = Desk('local', client: lab.client)..start();
      addTearDown(d.dispose);
      expect(d.connection, 'Relay 中继');
      await until(() => d.connection == '局域网直连', 7500);
      expect(lab.target.offers, hasLength(1));
      expect(lab.host.handshakes, hasLength(1));
      expect(lab.carrier.canTryDirect, false);
      expect(lab.network.iceServers.last, isEmpty);
    },
  );

  test(
    'a lost acknowledgement retires queued sends instead of replaying them',
    () async {
      final lab = await Lab().start();
      final gen = lab.client.mux.generation;
      lab.target.omitReceipt = true;
      final promotion = lab.carrier.tryDirect();
      await until(() => lab.target.drains == 1);
      final pending = expectLater(lab.send('do not replay'), throwsA(anything));
      expect(await promotion, isFalse);
      await pending;
      await until(
        () =>
            lab.client.mux.generation != null &&
            lab.client.mux.generation != gen,
        9000,
      );
      expect(lab.delivered, 0);
      expect(lab.host.calls.where((v) => v.$1 == 'session/prompt'), isEmpty);
      expect(await lab.send('after'), containsPair('body', 'after'));
      expect(lab.delivered, 1);
    },
  );

  test('bad drain receipt forces clean recovery without replay', () async {
    final lab = await Lab().start();
    final gen = lab.client.mux.generation;
    lab.target.wrongReceipt = true;
    expect(await lab.carrier.tryDirect(), false);
    await until(
      () =>
          lab.client.mux.generation != null && lab.client.mux.generation != gen,
      8000,
    );
    expect(lab.delivered, 0);
    expect(await lab.send('new'), containsPair('body', 'new'));
  });
  test(
    'new path rejects a stale sequence without accepting the frame',
    () async {
      final lab = await Lab().start();
      expect(await lab.carrier.tryDirect(), isTrue);
      final live = lab.carrier.session!;
      final bogus = Uint8List(35);
      ByteData.sublistView(bogus)
        ..setUint32(0, 0x44534855)
        ..setUint64(4, 0);
      lab.network.clients.last.handlers.onMessage(bogus);
      expect((await live.rpc.done).code, 'SECURE_CHANNEL_FAILED');
    },
  );
}
