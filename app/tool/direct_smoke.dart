// Run only on a dedicated simulator. Loopback REST, control, relay and
// ephemeral credentials; real flutter_webrtc peers on the same device.
import 'dart:async';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/webrtc_peer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../test/support/fake_remote.dart';
import '../test/support/fake_rtc.dart';
import '../test/support/upgrade_target.dart';

void check(bool ok, String detail) {
  if (!ok) throw StateError(detail);
}

Future<String> probe() async {
  final server = await FakeRemoteServer.start();
  server
    ..webrtc = true
    ..relayAttach = true
    ..controlResume = true;
  final host = await FakeRemoteHost.start(server);
  final target = UpgradeTarget(FakeRtcNetwork());
  host.capabilities = [...host.capabilities, 'remote.transport.upgrade.v1'];
  host.upgrade = target.handle;
  int attempts = 0;
  final account = r.RemoteAccount(
    secrets: r.MemorySecretStore(),
    serverUrl: server.url,
    peerConnector: (servers, handlers) async {
      check(servers.isEmpty, 'only localhost');
      if (++attempts == 1) throw StateError('initial path unavailable');
      return flutterPeerConnector(servers, handlers);
    },
  );
  final receiver = await createPeerConnection({
    'iceServers': [],
    'sdpSemantics': 'unified-plan',
  });
  RTCDataChannel? channel;
  Desk? desk;
  try {
    target.answer = (offer, ice, receive) async {
      receiver.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          ice((candidate.toMap() as Map).cast<String, Object?>());
        }
      };
      receiver.onDataChannel = (data) {
        channel = data;
        data.onMessage = (m) {
          if (m.isBinary) receive(m.binary);
        };
      };
      await receiver.setRemoteDescription(
        RTCSessionDescription(offer, 'offer'),
      );
      final answer = await receiver.createAnswer();
      await receiver.setLocalDescription(answer);
      return answer.sdp!;
    };
    target.addIce = (c) => receiver.addCandidate(
      RTCIceCandidate(
        c['candidate'] as String?,
        c['sdpMid'] as String?,
        (c['sdpMLineIndex'] as num?)?.toInt(),
      ),
    );
    Future<void> writes = Future.value();
    target.sendNative = (Uint8List data) {
      writes = writes.then(
        (_) => channel!.send(RTCDataChannelMessage.fromBinary(data)),
      );
    };
    var count = 0;
    host.handlers['session/prompt'] = (a) {
      count++;
      return {
        'ok': true,
        'value': {'body': a['body']},
      };
    };
    host.handlers['tideMobile/page'] = (_) => {
      'ok': true,
      'value': {
        'next': null,
        'unreadCount': 0,
        'engines': ['dsh'],
        'providers': [],
        'items': [],
      },
    };
    await account.loginWithPassword(
      FakeRemoteServer.account,
      FakeRemoteServer.password,
    );
    final hostInfo = (await account.listHosts()).single;
    final client = await account.connectHost(
      hostInfo,
      confirmNewHost: (_) async => true,
      healthInterval: const Duration(seconds: 12),
      healthTimeout: const Duration(seconds: 4),
    );
    final connected = Stopwatch()..start();
    final carrier = client.carrier as r.RemoteTunnelCarrier;
    final live = carrier.session;
    final gen = client.mux.generation;
    desk = Desk('本机回环', client: client)..start();
    check(carrier.state?.transport == 'relay', 'expected relay');
    final ready = carrier.states
        .firstWhere((s) => s.transport == 'lan' || s.transport == 'p2p')
        .timeout(const Duration(seconds: 21));
    desk.setForeground(false);
    desk.setForeground(true);
    await desk.resume();
    final state = await ready;
    check(
      identical(live, carrier.session) && identical(gen, client.mux.generation),
      'session changed',
    );
    check(
      host.handshakes.length == 1 && target.drains == 1,
      'not an in-band change',
    );
    final body = '沪宁潮汐' * 16384;
    final reply = await client.rpc.call('session/prompt', {'body': body});
    await writes;
    check(
      (reply as Map)['body'] == body && count == 1 && target.frames > 20,
      'payload mismatch',
    );
    // Cross both renewal windows, including the 25 + 30 s late-ack case.
    // The mock server acknowledges leases. Check the actual requests too:
    // a stable connection alone would miss a stale relay lease.
    for (final seconds in [26, 51, 56, 65]) {
      final remaining = Duration(seconds: seconds) - connected.elapsed;
      if (!remaining.isNegative) await Future<void>.delayed(remaining);
      final page = await client.rpc.call('tideMobile/page', {});
      check(page is Map && page['items'] is List, 'read failed');
      check(
        identical(live, carrier.session) &&
            identical(gen, client.mux.generation),
        'unexpected reconnect',
      );
      check(
        host.handshakes.length == 1 && count == 1,
        'duplicate handshake or prompt',
      );
      check(server.relayAttachments.isEmpty, 'old relay is still attached');
      check(
        server.leaseRequests.isEmpty,
        'unexpected relay renewal after upgrade',
      );
      debugPrint('TIDE_NATIVE_RECOVERY ${seconds}s read OK · same session');
    }
    check(server.protocolErrors.isEmpty, 'Control error');
    return 'PASS • Relay → ${state.transport} • 65s • 1 session • 192 KiB';
  } finally {
    desk?.dispose();
    await account.close();
    await receiver.close();
    await receiver.dispose();
    await host.close();
    await server.close();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String status;
  try {
    status = await probe().timeout(const Duration(seconds: 110));
  } catch (e) {
    status = 'FAIL • ${e.runtimeType}';
  }
  debugPrint('TIDE_NATIVE_RECOVERY $status');
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(status))),
    ),
  );
}
