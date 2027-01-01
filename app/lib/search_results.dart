import 'dart:async';

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'session_search.dart';

/// Scoped to the home search UI, independent of the inbox cursor and read feed.
/// A continuation excludes *all* returned sessions, including hits hidden by
/// the workspace filter. Never send more than one search at a time.
class SearchResults extends ChangeNotifier {
  SearchResults(this._source);

  final SearchSource _source;
  final _hits = <String, SessionHit>{};
  Iterable<SessionHit> get hits => _hits.values;
  Timer? _delay;
  StreamSubscription<SearchFrame>? _stream;
  int _generation = 0, _attempt = 0, _fills = 0;
  bool _scheduled = false;
  String _query = '';
  int? _connection;
  bool busy = false, more = false, partial = false, indexing = false;
  bool disabled = false, failed = false, invalid = false;

  // Called from layout. The current build sees all synchronous changes.
  void configure(String text, int? connection) {
    if (_query == text && _connection == connection) return;
    _stop();
    if (_query != text) _hits.clear();
    _query = text;
    _connection = connection;
    _attempt = _fills = 0;
    more = partial = indexing = disabled = failed = false;
    invalid = text.length > 500 || text.contains('\u0000');
    if (text.isEmpty || invalid || connection == null) return;
    busy = true;
    _delay = Timer(const Duration(milliseconds: 220), _read);
  }

  void _stop() {
    _generation++;
    _scheduled = false;
    _delay?.cancel();
    unawaited(_stream?.cancel());
    _stream = null;
    busy = false;
  }

  void retry() {
    if (_query.isEmpty || _connection == null || invalid) return;
    _attempt = 0;
    _read(append: failed && more);
  }

  // The public stream is global. A workspace may have no hits on page
  // one. Try up to three extra windows before leaving pagination to the user.
  void fillSparsePage() {
    if (!more || busy || failed || _scheduled || _fills >= 3) return;
    final token = _generation;
    _scheduled = true;
    scheduleMicrotask(() {
      if (token != _generation) return;
      _scheduled = false;
      _fills++;
      next();
    });
  }

  void next() {
    if (!busy && more && !failed) _read(append: true);
  }

  void _read({bool append = false}) {
    _stop();
    final token = _generation;
    final seen = append ? _hits.keys.toList(growable: false) : const <String>[];
    var firstBatch = true;
    busy = true;
    failed = disabled = false;
    notifyListeners();

    void failure(Object error) {
      if (token != _generation) return;
      _stop();
      disabled = unavailableExtension(error);
      failed = !disabled;
      if (disabled) _hits.clear();
      notifyListeners();
    }

    try {
      _stream = _source(_query, seen).listen(
        (frame) {
          if (token != _generation) return;
          switch (frame) {
            case SearchBatch(:final hits):
              if (firstBatch && !append) _hits.clear();
              firstBatch = false;
              for (final hit in hits) {
                _hits.putIfAbsent(hit.id, () => hit);
              }
            case SearchEnd():
              _stop();
              disabled = !frame.available;
              if (disabled || firstBatch && !append) _hits.clear();
              // An older or broken Host may repeat the same page forever.
              more = !disabled && frame.more && _hits.length > seen.length;
              partial = !disabled && !frame.complete;
              indexing = partial && frame.indexing;
              // A freshly built desktop index can answer with zero matches.
              // Limit automatic retries, and never reset a paged list.
              if (indexing && !append && _attempt < 3) {
                _delay = Timer(Duration(seconds: 2 << _attempt++), _read);
              }
          }
          notifyListeners();
        },
        onError: failure,
        onDone: () => failure(StateError('Missing search end')),
      );
    } catch (error) {
      failure(error);
    }
  }

  @override
  void dispose() {
    _stop();
    _hits.clear();
    super.dispose();
  }
}
