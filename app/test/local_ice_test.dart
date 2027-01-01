import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_tide/local_ice.dart';

const host = 'candidate:20 1 udp 20 192.168.0.2 4000 typ host';
const description =
    'v=0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=$host\r\na=mid:0\r\na=candidate:2 1 udp 3 203.0.113.6 4010 typ relay\r\n';

void main() {
  testWidgets(
    'a missing native callback is recovered from a local data SDP once',
    (t) async {
      final sent = <Map<String, Object?>>[];
      var reads = 0;
      final ice = LocalIce(
        sent.add,
        () async => ++reads == 1 ? null : description,
      )..afterOffer();
      await t.pump(const Duration(milliseconds: 350));
      expect(sent, isEmpty);
      await t.pump(const Duration(milliseconds: 850));
      expect(sent.single, {
        'candidate': host,
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      });
      ice.candidate({'candidate': host, 'sdpMid': '0', 'sdpMLineIndex': 0});
      expect(sent, hasLength(1));
      ice.close();
    },
  );
  testWidgets('never reread SDP when the normal native event arrives', (
    t,
  ) async {
    var reads = 0;
    final sent = <Map<String, Object?>>[];
    final ice = LocalIce(sent.add, () async {
      reads++;
      return description;
    })..afterOffer();
    ice.candidate({'candidate': host, 'sdpMLineIndex': 0});
    await t.pump(const Duration(seconds: 4));
    expect(reads, 0);
    expect(sent, hasLength(1));
    ice.close();
  });
  testWidgets(
    'abandoned data channel cannot leak a delayed callback to another peer',
    (t) async {
      final wait = Completer<String?>();
      final sent = <Map<String, Object?>>[];
      final ice = LocalIce(sent.add, () => wait.future)..afterOffer();
      await t.pump(const Duration(milliseconds: 350));
      ice.close();
      wait.complete(description);
      await t.pump(const Duration(seconds: 2));
      expect(sent, isEmpty);
    },
  );
}
