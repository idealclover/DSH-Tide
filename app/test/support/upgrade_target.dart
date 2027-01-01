// A loopback-only responder for the Host's remote.transport.upgrade.v1 RPCs.
// Keep sequence framing independent from the implementation under test.
import 'dart:async';
import 'dart:typed_data';
import 'package:dsh_remote/src/transport/rtc_chunking.dart';
import 'package:dsh_remote/src/util/bytes.dart';
import 'fake_remote.dart';
import 'fake_rtc.dart';

class UpgradeTarget {
  UpgradeTarget(this.network);
  final FakeRtcNetwork network;
  String mode = 'LAN';
  String? attempt;
  final offers = <String>[];
  int aborts = 0, drains = 0, iceCount = 0, frames = 0;
  bool refuse = false;
  bool omitReceipt = false;
  bool wrongReceipt = false;
  bool closeOld = true;
  void Function(FakeHostConnection)? duringDrain;
  Future<void>? waitForActivation;
  Future<void>? waitForDrain;
  void Function(Uint8List)? _send;
  FakeHostPeer? _peer;
  final _input = RtcChunkCodec();
  final _output = RtcChunkCodec();

  /// Optional native implementation for a dedicated iOS/Android simulator.
  Future<String> Function(
    String offer,
    void Function(JsonMap) ice,
    void Function(Uint8List) receive,
  )?
  answer;
  Future<void> Function(JsonMap)? addIce;
  void Function(Uint8List)? sendNative;

  Future<Object?> handle(
    FakeHostConnection link,
    String step,
    JsonMap args,
  ) async {
    final id = args['attemptId']! as String;
    switch (step) {
      case 'offer':
        offers.add(id);
        attempt = id;
        void ice(JsonMap candidate) => link.event(
          'remote.transport.upgrade.ice',
          {'attemptId': id, 'candidate': candidate},
        );
        void receive(Uint8List frame) {
          final bytes = _input.decode(frame);
          if (bytes == null) return;
          final view = ByteData.sublistView(bytes);
          if (view.getUint32(0) != 0x44534855) {
            throw StateError('invalid DSHU header');
          }
          unawaited(
            link.receiveUpgraded(
              view.getUint64(4),
              Uint8List.sublistView(bytes, 12),
            ),
          );
        }
        final offer = args['sdp']! as String;
        if (answer != null) {
          final sdp = await answer!(offer, ice, receive);
          _send = sendNative;
          return {'attemptId': id, 'sdp': sdp};
        }
        _peer = network.answer(offer, onMessage: receive);
        _send = _peer!.send;
        // Deliberately arrive before SDP, including a stale attempt.
        link.event('remote.transport.upgrade.ice', {
          'attemptId': 'old',
          'candidate': {'candidate': 'discard'},
        });
        ice({
          'candidate':
              'candidate:2 1 udp 2122260223 192.168.1.30 40000 typ host',
          'sdpMid': '0',
        });
        return {'attemptId': id, 'sdp': 'v=0 fake-answer'};
      case 'ice':
        if (attempt == id) {
          iceCount++;
          await addIce?.call(asMap(args['candidate'])!);
        }
        return {'ok': true};
      case 'activate':
        await waitForActivation;
        return {'activated': !refuse && id == attempt, 'mode': mode};
      case 'abort':
        if (attempt == id) {
          aborts++;
          _peer?.close();
          attempt = null;
        }
        return {'ok': true};
      case 'drain':
        if (id != attempt ||
            args['previousLegEndCounter'] != link.noise.receivingCounter - 1) {
          throw StateError('drain boundary mismatch');
        }
        drains++;
        duringDrain?.call(link);
        final boundary = link.noise.sendingCounter;
        link.upgradedSend = (counter, ciphertext) {
          final bytes = Uint8List(12 + ciphertext.length)
            ..setAll(12, ciphertext);
          ByteData.sublistView(bytes)
            ..setUint32(0, 0x44534855)
            ..setUint64(4, counter);
          for (final frame in _output.encode(bytes)) {
            frames++;
            _send!(frame);
          }
        };
        if (closeOld) {
          link.rtc?.close();
          unawaited(link.dataSocket?.close());
        }
        await waitForDrain;
        if (omitReceipt) return null;
        return {
          'ok': true,
          'drained': true,
          'previousLegEndCounter': boundary + (wrongReceipt ? 1 : 0),
        };
      default:
        throw StateError('unexpected hook $step');
    }
  }
}
