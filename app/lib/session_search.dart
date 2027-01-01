import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as r;

typedef HitRange = ({int start, int end});

/// A DSH 0.4 search excerpt. The public endpoint intentionally returns one
/// excerpt per session, not the private index's event sequence number.
class SessionHit {
  const SessionHit({
    required this.id,
    required this.title,
    required this.field,
    required this.snippet,
    required this.highlights,
  });

  final String id, title, field, snippet;
  final List<HitRange> highlights;

  bool get titleOnly => field == 'title';
  String get label => switch (field) {
    'title' => '标题',
    'prompt' => '我的消息',
    'response' => '助手回复',
    'thinking' => '思考',
    'tool-call' => '工具调用',
    'tool-result' => '工具结果',
    _ => '消息',
  };

  static List<HitRange> literalRanges(String text, String query) {
    if (query.isEmpty) return const [];
    final literal = RegExp(
      RegExp.escape(query),
      caseSensitive: false,
      unicode: true,
    );
    return [
      for (final m in literal.allMatches(text).take(64))
        (start: m.start, end: m.end),
    ];
  }

  /// The public stream carries no event seq. Use only an unambiguous excerpt
  /// in a loaded row of the same role, never a loose keyword match.
  r.ChatItem? locate(Iterable<Object> rows) {
    if (field != 'prompt' && field != 'response') return null;
    final excerpt = snippet
        .replaceFirst(RegExp(r'^…'), '')
        .replaceFirst(RegExp(r'…$'), '')
        .trim();
    if (excerpt.isEmpty) return null;
    r.ChatItem? match;
    for (final row in rows.whereType<r.ChatItem>()) {
      final text = switch (row) {
        r.UserChatItem m when field == 'prompt' => m.text,
        r.AssistantChatItem m when field == 'response' && !m.streaming =>
          m.text,
        _ => null,
      };
      if (text == null || !text.contains(excerpt)) continue;
      if (match != null) return null;
      match = row;
    }
    return match;
  }

  factory SessionHit.parse(Object? raw, String query) {
    if (raw is! Map ||
        raw['sessionId'] is! String ||
        (raw['sessionId'] as String).isEmpty ||
        raw['snippet'] is! String) {
      throw const r.DshProtocolException('Invalid session search match');
    }
    final snippet = raw['snippet'] as String;
    // Both DSH and Dart index UTF-16 code units. Never split a surrogate pair
    // or let malformed/overlapping offsets break the rest of the result list.
    bool boundary(int i) =>
        i == 0 ||
        i == snippet.length ||
        (snippet.codeUnitAt(i) & 0xfc00) != 0xdc00;
    final ranges = <HitRange>[];
    if (raw['highlights'] case final List spans) {
      for (final span in spans) {
        if (span case {'start': final int start, 'end': final int end}) {
          if (start >= (ranges.lastOrNull?.end ?? 0) &&
              start < end &&
              end <= snippet.length &&
              boundary(start) &&
              boundary(end)) {
            ranges.add((start: start, end: end));
          }
        }
      }
    }
    return SessionHit(
      id: raw['sessionId'] as String,
      title: raw['title'] is String ? (raw['title'] as String).trim() : '',
      field: raw['field'] is String ? raw['field'] as String : '',
      snippet: snippet,
      highlights: ranges.isEmpty ? literalRanges(snippet, query) : ranges,
    );
  }
}

sealed class SearchFrame {
  const SearchFrame();
  static SearchFrame parse(Object? raw, String query) => switch (raw) {
    {'type': 'matches', 'items': final List rows} => SearchBatch([
      for (final row in rows) SessionHit.parse(row, query),
    ]),
    {
      'type': 'done',
      'available': final bool available,
      'complete': final bool complete,
      'hasMore': final bool more,
    } =>
      SearchEnd(
        available: available,
        complete: complete,
        more: more,
        indexing: switch (raw['progress']) {
          {'state': 'indexing'} => true,
          _ => false,
        },
      ),
    _ => throw const r.DshProtocolException('Invalid session search frame'),
  };
}

class SearchBatch extends SearchFrame {
  const SearchBatch(this.hits);
  final List<SessionHit> hits;
}

class SearchEnd extends SearchFrame {
  const SearchEnd({
    this.available = true,
    this.complete = true,
    this.more = false,
    this.indexing = false,
  });
  final bool available, complete, more, indexing;
}

typedef SearchSource =
    Stream<SearchFrame> Function(String query, List<String> seen);

/// Use the public stream on HTTP and Remote alike. The unary compatibility
/// bridge drops title, field, highlights and index coverage. Cancelling the
/// subscription cancels the mux request all the way back to the Host.
Stream<SearchFrame> searchSessions(
  r.DshClient client,
  String query,
  List<String> seen,
) {
  final stream = client.mux.open('session/searchStream', {
    'request': {
      'query': query,
      'archived': 'exclude',
      if (seen.isNotEmpty) ...{'continuation': true, 'seen': seen},
    },
  });
  return stream.items
      .timeout(const Duration(seconds: 12))
      .map((raw) => SearchFrame.parse(raw, query));
}
