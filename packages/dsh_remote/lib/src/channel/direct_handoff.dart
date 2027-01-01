part of 'secure_channel.dart';

/// Both legs are independently ordered. The new leg's first frame may
/// overtake the tail of the old one. Preserve the original strict receiver:
/// no decryption until every preceding frame has arrived exactly once.
class _Handoff {
  _Handoff(this.path);
  final DirectPath path;
  final waiting = Queue<(Uint8List, int)>();
  int bytes = 0;
  int? first;
  int? next;
  bool delivered = false;
  bool confirmed = false;
}

extension DirectHandoff on SecureChannel {
  /// A bounded, authenticated round trip is already in flight. Starting a
  /// shorter health probe behind its send barrier could falsely kill it.
  bool get awaitingDrain => _handoff?.confirmed == false;

  bool get canUpgrade {
    final source = _transport;
    return !_closed && _handoff == null && source is UpgradeSource && source.permitsDirect;
  }

  void _receiveOriginal(Uint8List data, int? counter) {
    final h = _handoff;
    if (_closed) return;
    if (h != null && h.delivered) {
      _fail(const SecureChannelClosed('SECURE_CHANNEL_FAILED', 'Unexpected retired path data.'));
      return;
    }
    _onData(data, counter);
    if (h != null) _deliverDirect(h);
  }

  void _receiveDirect(_Handoff h, Uint8List data, int? counter) {
    if (_closed || h != _handoff) return;
    checkControlHealth();
    if (_closed) return;
    if (counter == null ||
        counter < _noise.receivingCounter ||
        (h.next != null && counter != h.next) ||
        h.waiting.length >= 256 ||
        h.bytes + data.length > 4 * 1024 * 1024) {
      _fail(const SecureChannelClosed('SECURE_CHANNEL_FAILED', 'Invalid direct frame sequence.'));
      return;
    }
    h.first ??= counter;
    h.next = counter + 1;
    h.waiting.add((data, counter));
    h.bytes += data.length;
    _deliverDirect(h);
  }

  void _deliverDirect(_Handoff h) {
    while (!_closed && h.waiting.isNotEmpty) {
      final (data, counter) = h.waiting.first;
      if (counter != _noise.receivingCounter) return; // old leg is still draining
      h.waiting.removeFirst();
      h.bytes -= data.length;
      h.delivered = true;
      _onData(data, counter);
    }
  }

  /// The host changes its transmitter only when it receives the drain RPC.
  /// Queue it as the first complete message on the new leg. Keep application
  /// sends behind that barrier until the authenticated reply confirms both
  /// directions. The old path remains usable throughout ICE and activation.
  Future<bool> moveToDirect({
    required DirectPath path,
    required bool Function() stillWanted,
    required Future<Object?> Function(int) drain,
  }) async {
    final tail = _sendTail;
    try {
      await tail.timeout(const Duration(seconds: 1));
    } on TimeoutException {
      return false; // a large send is in progress; leave it alone
    }
    if (tail != _sendTail || !canUpgrade || !stillWanted() || !path.alive) return false;
    final source = _transport as UpgradeSource;
    final committed = _Handoff(path);
    final gate = Completer<void>();
    try {
      _handoff = committed;
      source.beginDrain(() => path.alive);
      path.bind((data, counter) => _receiveDirect(committed, data, counter), () {
        if (!_closed && _handoff == committed) {
          _fail(const SecureChannelClosed('CONNECTION_FAILED', 'Direct channel closed.'));
        }
      });
      // RemoteRpcClient.call enqueues its request synchronously. Nothing
      // else can reserve a send between reading the boundary and the gate.
      final receipt = drain(_noise.sendingCounter);
      final sent = _sendTail;
      _sendTail = gate.future;
      final results = await Future.wait<Object?>([
        receipt,
        sent.then<Object?>((_) => null),
      ], eagerError: true).timeout(const Duration(seconds: 6));
      final reply = results.first;
      if (_closed) return false;
      if (reply is! Map ||
          reply['ok'] != true ||
          !committed.delivered ||
          reply['previousLegEndCounter'] != committed.first) {
        throw const ProtocolError('Missing or inconsistent direct handoff receipt.');
      }
      committed.confirmed = true;
      source.finishDrain();
      return true;
    } on Object {
      // After drain was sent we cannot tell which leg the Host now owns.
      // Never replay or resume on an ambiguous connection.
      _fail(const SecureChannelClosed('CONNECTION_FAILED', 'Direct handoff not confirmed.'));
      return false;
    } finally {
      gate.complete();
    }
  }
}
