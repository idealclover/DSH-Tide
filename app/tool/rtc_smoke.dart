// Launch this test entry point only in a dedicated mobile simulator.
// It never accesses DSH or external STUN/TURN servers.
import 'dart:async';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as remote;
import 'package:dsh_tide/webrtc_peer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

Future<String> probe() async {
  final received = Completer<void>();
  final ready = Completer<void>();
  final outgoing = <Map<String, Object?>>[];
  bool canSend = false, canReceive = false;
  late RTCPeerConnection receiver;
  final sender = await flutterPeerConnector(
    [],
    remote.RemotePeerHandlers(
      onIceCandidate: (ice) {
        if (!canSend) {
          outgoing.add(ice);
          return;
        }
        unawaited(
          receiver.addCandidate(
            RTCIceCandidate(
              ice['candidate'] as String?,
              ice['sdpMid'] as String?,
              ice['sdpMLineIndex'] as int?,
            ),
          ),
        );
      },
      onMessage: (bytes) {
        if (bytes.length == 3 && bytes[2] == 73 && !received.isCompleted) {
          received.complete();
        }
      },
      onClosed: (_) {},
      onOpen: () {
        if (!ready.isCompleted) ready.complete();
      },
    ),
  );
  receiver = await createPeerConnection({
    'iceServers': [],
    'sdpSemantics': 'unified-plan',
  });
  final incoming = <Map<String, Object?>>[];
  final listening = Completer<void>();
  receiver.onIceCandidate = (ice) {
    final json = (ice.toMap() as Map).cast<String, Object?>();
    if (canReceive) {
      unawaited(sender.addIceCandidate(json));
    } else {
      incoming.add(json);
    }
  };
  receiver.onDataChannel = (channel) {
    channel.onMessage = (value) {
      if (value.isBinary) {
        unawaited(channel.send(RTCDataChannelMessage.fromBinary(value.binary)));
      }
    };
    if (!listening.isCompleted) listening.complete();
  };
  try {
    final offer = await sender.createOffer('tide-local-probe');
    await receiver.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    canSend = true;
    for (final ice in outgoing) {
      await receiver.addCandidate(
        RTCIceCandidate(
          ice['candidate'] as String?,
          ice['sdpMid'] as String?,
          ice['sdpMLineIndex'] as int?,
        ),
      );
    }
    final answer = await receiver.createAnswer();
    await receiver.setLocalDescription(answer);
    await sender.setAnswer(answer.sdp!);
    canReceive = true;
    for (final ice in incoming) {
      await sender.addIceCandidate(ice);
    }
    await Future.wait([
      ready.future,
      listening.future,
    ]).timeout(const Duration(seconds: 14));
    await sender.send(Uint8List.fromList([84, 68, 73]));
    await received.future.timeout(const Duration(seconds: 5));
    final path = remote.selectedPeerPath(await sender.stats());
    if (path == null) throw StateError('missing selected path');
    return 'PASS · ${path.name} · data echoed';
  } finally {
    await sender.close();
    await receiver.close();
    await receiver.dispose();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result;
  try {
    result = await probe().timeout(const Duration(seconds: 25));
  } catch (e) {
    result = 'FAIL · ${e.runtimeType}';
  }
  debugPrint('TIDE_RTC $result');
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(result))),
    ),
  );
}
