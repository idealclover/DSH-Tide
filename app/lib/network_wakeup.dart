import 'dart:async';

/// Collapse the lost/available pair from a single handover. Background
/// notifications survive suspension even if their debounce timer never fires.
class NetworkWakeup {
  NetworkWakeup(this.wake);
  final void Function({required bool changed}) wake;
  Timer? _debounce;
  bool _pending = false, _foreground = true;

  void changed() {
    _pending = true;
    _debounce?.cancel();
    if (_foreground) {
      _debounce = Timer(const Duration(milliseconds: 320), _flush);
    }
  }

  void visibility(bool foreground) {
    _debounce?.cancel();
    _foreground = foreground;
    if (foreground) _flush();
  }

  void _flush() {
    final changed = _pending;
    _pending = false;
    wake(changed: changed);
  }

  void dispose() => _debounce?.cancel();
}
