import 'dart:async';

/// flutter_webrtc normally trickles ICE over an event channel. After a
/// suspend/resume, the peer can already have gathered local candidates before
/// Dart receives the callbacks. Recover from THIS peer's local description
/// only. No addresses survive the attempt or appear in logs.
class LocalIce {
  LocalIce(this.publish, this.description);
  final void Function(Map<String, Object?>) publish;
  final Future<String?> Function() description;
  final _seen = <(int, String)>{};
  Timer? _retry;
  bool _closed = false, _host = false;

  void candidate(Map<String, Object?> value) {
    final text = value['candidate'];
    final index = value['sdpMLineIndex'];
    if (_closed ||
        text is! String ||
        !text.startsWith('candidate:') ||
        _seen.length >= 64 ||
        !_seen.add((index is int ? index : 0, text.trim()))) {
      return;
    }
    if (text.contains(' typ host')) {
      _host = true;
      _retry?.cancel();
    }
    publish(value);
  }

  void afterOffer() {
    if (_closed || _host || _retry != null) return;
    _retry = Timer(
      const Duration(milliseconds: 350),
      () => _recover(again: true),
    );
  }

  Future<void> _recover({required bool again}) async {
    if (_closed || _host) return;
    try {
      final sdp = await description().timeout(
        const Duration(milliseconds: 500),
      );
      if (_closed || sdp == null || _host) return;
      int index = -1;
      String? mid;
      bool data = false;
      for (final row in sdp.split('\n')) {
        final line = row.trimRight();
        if (line.startsWith('m=')) {
          index++;
          mid = null;
          data = line.startsWith('m=application ');
        } else if (data && line.startsWith('a=mid:')) {
          mid = line.substring(6);
        }
      }
      // WebRTC can place a=mid after the candidate lines. The Tide offer
      // contains one data-only media section; never copy audio/video SDP.
      if (!data || index != 0) return;
      for (final row in sdp.split('\n')) {
        final line = row.trimRight();
        if (!line.startsWith('a=candidate:') || line.contains(' typ relay')) {
          continue;
        }
        candidate({
          'candidate': line.substring(2),
          'sdpMid': mid ?? '0',
          'sdpMLineIndex': 0,
        });
      }
    } catch (_) {
      // A closed or not-yet-populated native peer can still get normal ICE.
    } finally {
      if (again && !_closed && !_host) {
        _retry = Timer(
          const Duration(milliseconds: 850),
          () => _recover(again: false),
        );
      }
    }
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _seen.clear();
  }
}
