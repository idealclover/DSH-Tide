// DSH Remote v1: negotiate a better leg on the authenticated RPC channel.
// No new Control connection, client identity, login or Noise handshake.
import 'dart:async';
import 'dart:typed_data';

import '../channel/rpc_client.dart';
import '../channel/secure_channel.dart';
import '../util/bytes.dart';
import 'peer_connection.dart';
import 'rtc_chunking.dart';
import 'transport.dart';
import 'webrtc_transport.dart';

const _prefix = 'remote.transport.upgrade';

class DirectUpgrade {
  DirectUpgrade({
    required this.rpc,
    required this.connector,
    required this.getIce,
    required this.current,
    required this.promoted,
  });

  static const capability = '$_prefix.v1';
  final RemoteRpcClient rpc;
  final RemotePeerConnector connector;
  final Future<List<RemoteIceServer>> Function() getIce;
  final bool Function() current;
  final void Function(RemoteTransportMode, Duration?, RemotePeerNetworkInfo?) promoted;
  bool _unsupported = false;
  // Fixed local status only. Never expose raw errors, SDP or addresses.
  String? phase;
  _Attempt? _attempt;
  Future<bool>? _pending;
  // A detached Control lease can recover without changing the mux state.
  // Keep the foreground retry scheduled while the old data plane is live.
  bool get supported => !_unsupported && current() && !_promoted;
  bool _promoted = false;

  void cancel() => _attempt?.cancel();

  Future<bool> tryDirect() {
    final active = _pending;
    if (active != null) return active;
    if (!supported || !rpc.channel.canUpgrade) return Future.value(false);
    final attempt = _attempt = _Attempt(this);
    return _pending = attempt.run().whenComplete(() {
      _attempt = null;
      _pending = null;
    });
  }
}

/// One offer, scoped to one connection. Only a successful drain transfers
/// ownership of the peer to SecureChannel. Late native callbacks are inert.
class _Attempt implements DirectPath {
  _Attempt(this.owner);
  final DirectUpgrade owner;
  RemoteRpcClient get rpc => owner.rpc;
  final id = uuidV7();
  final _opened = Completer<void>();
  final _stopped = Completer<void>();
  final _outgoing = RtcChunkCodec();
  final _incoming = RtcChunkCodec();
  final _local = <JsonMap>[], _remote = <JsonMap>[];
  bool _offered = false, _answered = false;
  int _sentIce = 0, _receivedIce = 0;
  RemotePeerConnection? _peer;
  TransportDataHandler? _receive;
  void Function()? _disconnected;
  Duration? _rtt;
  RemotePeerNetworkInfo? _network;
  @override
  late final RemoteTransportMode mode;
  @override
  bool get alive => !_stopped.isCompleted && _opened.isCompleted && _peer != null;
  bool get _wanted => !_stopped.isCompleted && !rpc.isClosed && owner.current();

  Future<bool> run() async {
    owner.phase = 'preparing';
    final events = rpc.events.listen(_event, onDone: cancel);
    bool moved = false;
    try {
      final ready = await Future.any([
        _negotiate(),
        _stopped.future.then((_) => false),
      ]).timeout(const Duration(seconds: 15));
      if (!ready || !_wanted || !alive) return false;
      owner.phase = 'drain';
      moved = await rpc.channel.moveToDirect(
        path: this,
        stillWanted: () => _wanted && rpc.canStartRequest,
        drain: (boundary) => rpc.call('$_prefix.drain', {
          'attemptId': id,
          'previousLegEndCounter': boundary,
        }, timeout: const Duration(seconds: 5)),
      );
      if (moved) {
        owner.phase = null;
        owner._promoted = true;
        owner.promoted(mode, _rtt, _network);
      }
      return moved;
    } on RemoteRpcException catch (e) {
      if (!e.isLocal &&
          const {
            'METHOD_NOT_FOUND',
            'METHOD_NOT_ALLOWED',
            'CAPABILITY_NOT_SUPPORTED',
            'FEATURE_NOT_SUPPORTED',
            'PERMISSION_DENIED',
          }.contains(e.code))
        owner._unsupported = true;
      return false;
    } on Object {
      // ICE/native failures before the drain do not invalidate the old leg.
      return false;
    } finally {
      unawaited(events.cancel());
      if (!moved) {
        if (!_wanted) {
          owner.phase = null;
        } else if (_answered && _sentIce == 0 && !_opened.isCompleted) {
          owner.phase = 'empty';
        }
        if (_offered && _receive == null && !rpc.isClosed) {
          rpc.call('$_prefix.abort', {'attemptId': id}, timeout: const Duration(seconds: 3)).ignore();
        }
        close();
      }
    }
  }

  void _check() {
    if (!_wanted) throw StateError('Retired direct attempt');
  }

  Future<bool> _negotiate() async {
    List<RemoteIceServer> servers;
    try {
      servers = stunOnlyIceServers(await owner.getIce().timeout(const Duration(seconds: 4)));
    } on Object {
      servers = const []; // LAN candidates can still work.
    }
    _check();
    final peer = await owner.connector(
      servers,
      RemotePeerHandlers(
        onIceCandidate: _candidate,
        onOpen: () {
          if (!_stopped.isCompleted && !_opened.isCompleted) _opened.complete();
        },
        onClosed: (_) => _lost(),
        onMessage: _message,
      ),
    );
    if (!_wanted) {
      peer.close().ignore();
      return false;
    }
    _peer = peer;
    final offer = await peer.createOffer(remoteDataChannelLabel);
    _check();
    _offered = true;
    owner.phase = 'offer';
    final answer = asMap(
      await rpc.call('$_prefix.offer', {
        'attemptId': id,
        'sdp': WebRtcTransport.withoutRelayCandidates(offer),
      }, timeout: const Duration(seconds: 10)),
    );
    _check();
    final sdp = asString(answer?['sdp']);
    if (answer?['attemptId'] != id || sdp == null || sdp.isEmpty || sdp.length > 131072) return false;
    owner.phase = 'answer';
    await peer.setAnswer(WebRtcTransport.withoutRelayCandidates(sdp));
    _check();
    _answered = true;
    owner.phase = 'ice';
    // The host installs its candidate slot asynchronously. Submitting local
    // ICE before the offer response can silently lose every candidate.
    for (final candidate in _local) {
      _publish(candidate);
    }
    for (final candidate in _remote) {
      peer.addIceCandidate(candidate).ignore();
    }
    _local.clear();
    _remote.clear();
    // A newly resumed device can report no usable local candidates at all.
    // Allow time for delayed callbacks and native SDP recovery, then recycle
    // the empty peer while Relay stays live. A candidate-bearing negotiation
    // still has its original full timeout.
    if (_sentIce == 0 && !offer.contains('a=candidate:')) {
      await _opened.future.timeout(const Duration(seconds: 3), onTimeout: () {});
      if (_sentIce == 0 && !_opened.isCompleted) return false;
    }
    await _opened.future;
    _check();
    owner.phase = 'pair';
    RemoteTransportMode? path;
    for (var i = 0; i < 6; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 60));
      _check();
      final stats = await peer.stats().timeout(const Duration(milliseconds: 280));
      _check();
      path = selectedPeerPath(stats);
      if (path != null) {
        _rtt = selectedPeerRoundTripTime(stats);
        _network = selectedPeerNetworkInfo(stats);
        break;
      }
    }
    if (path != RemoteTransportMode.lan && path != RemoteTransportMode.p2p) return false;
    owner.phase = 'activate';
    final result = asMap(
      await rpc.call('$_prefix.activate', {
        'attemptId': id,
        'transport': path!.name,
      }, timeout: const Duration(seconds: 4)),
    );
    _check();
    if (result?['activated'] != true) return false;
    final verified = result?['mode'];
    if (verified != 'LAN' && verified != 'P2P') return false;
    mode = verified == 'LAN' && path == RemoteTransportMode.lan ? RemoteTransportMode.lan : RemoteTransportMode.p2p;
    return true;
  }

  void _candidate(JsonMap candidate) {
    if (!_wanted || _opened.isCompleted || WebRtcTransport.isRelayCandidate(candidate)) return;
    if (++_sentIce > 64) return;
    if (_answered) {
      _publish(candidate);
    } else {
      _local.add(candidate);
    }
  }

  void _publish(JsonMap candidate) {
    rpc.call('$_prefix.ice', {'attemptId': id, 'candidate': candidate}, timeout: const Duration(seconds: 4)).ignore();
  }

  void _event(RemoteEvent event) {
    if (!_wanted || _opened.isCompleted || event.event != '$_prefix.ice') return;
    final data = asMap(event.data);
    if (data?['attemptId'] != id) return;
    final candidate = asMap(data?['candidate']);
    if (candidate == null || WebRtcTransport.isRelayCandidate(candidate) || ++_receivedIce > 64) return;
    if (_answered) {
      _peer?.addIceCandidate(candidate).ignore();
    } else {
      _remote.add(candidate);
    }
  }

  @override
  void bind(TransportDataHandler receive, void Function() closed) {
    _receive = receive;
    _disconnected = closed;
  }

  // DSHU v1, 12-byte sequence header inside the usual ordered RTCH chunks.
  static const _magic = 0x44534855;
  static const _header = 12;
  void _message(Uint8List frame) {
    if (_stopped.isCompleted) return;
    try {
      final bytes = _incoming.decode(frame);
      if (bytes == null) return;
      final header = ByteData.sublistView(bytes);
      if (_receive == null || bytes.length <= _header || header.getUint32(0) != _magic) return _lost();
      _receive!(Uint8List.sublistView(bytes, _header), header.getUint64(4));
    } on Object {
      _lost();
    }
  }

  @override
  Future<void> send(Uint8List ciphertext, {required int counter}) async {
    final bytes = Uint8List(_header + ciphertext.length)..setRange(_header, _header + ciphertext.length, ciphertext);
    ByteData.sublistView(bytes)
      ..setUint32(0, _magic)
      ..setUint64(4, counter);
    for (final part in _outgoing.encode(bytes)) {
      if (!alive) throw StateError('Direct path closed');
      await _peer!.send(part);
    }
  }

  void _lost() {
    if (_stopped.isCompleted) return;
    final notify = _disconnected;
    close();
    notify?.call();
  }

  void cancel() {
    // A drain already in flight must finish or fail closed.
    if (_receive == null) close();
  }

  @override
  void close() {
    if (_stopped.isCompleted) return;
    _stopped.complete();
    if (!_opened.isCompleted) _opened.complete();
    _disconnected = null;
    _incoming.reset();
    _outgoing.reset();
    _peer?.close().ignore();
    _peer = null;
  }
}
