import 'package:dsh_remote/dsh_remote.dart' as r;
import 'chat_timeline.dart';
import 'files.dart';
import 'session_flow.dart';

/// Read-only rows. This is never the authority for read marks, model choice,
/// message submission or the queue. Only the primary follow can enable those.
class ChatPreview {
  const ChatPreview(this.rows, this.senders);
  final List<Object> rows;
  final Map<int, String> senders;

  static bool readable(Object row) =>
      row is r.UserChatItem ||
      row is r.AssistantChatItem ||
      row is PresentedFiles;

  /// A small session/page reply does not contain the session-wide projections.
  /// Keep the journal only for this opening, not in the cross-page cache.
  static ChatPreview fromPage(r.HistoryPage page) {
    final history = r.ChatTranscript()..prependHistory(page);
    final timeline = ChatTimeline(history);
    final flow = SessionFlow()..reset(page.events);
    return ChatPreview(timeline.rows(changes: flow.changes), timeline.senders);
  }
}

/// Owned by exactly one Desk. Retain only bounded, visible, committed text.
/// In particular keep neither the projections nor hidden tool/assistant data.
class RecentMessages {
  RecentMessages({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _items = <String, ({DateTime expires, ChatPreview preview})>{};
  static const capacity = 8;
  static const rowLimit = 16;
  static const textLimit = 64 * 1024;
  static const lifetime = Duration(minutes: 10);

  ChatPreview? read(String id) {
    final entry = _items.remove(id);
    if (entry == null || !entry.expires.isAfter(_now())) return null;
    _items[id] = entry;
    return entry.preview;
  }

  void remember(String id, List<Object> rows, Map<int, String> senders) {
    final items = <r.ChatItem>[];
    final names = <int, String>{};
    var remaining = textLimit;
    for (final row in rows.reversed) {
      if (items.length == rowLimit) break;
      if (row is r.UserChatItem && row.text.isNotEmpty) {
        if (row.text.length > remaining) break;
        remaining -= row.text.length;
        items.add(
          r.UserChatItem(
            seq: row.seq,
            time: row.time,
            text: row.text,
            images: const [],
            files: const [],
            sourceKind: row.sourceKind,
          ),
        );
      } else if (row is r.AssistantChatItem &&
          row.seq != null &&
          !row.streaming &&
          row.text.isNotEmpty) {
        if (row.text.length > remaining) break;
        remaining -= row.text.length;
        final seq = row.seq!;
        final name = senders[seq];
        if (name != null) names[seq] = name;
        items.add(
          r.AssistantChatItem(
            id: row.id,
            rowKey: row.rowKey,
            seq: seq,
            time: row.time,
            text: row.text,
            reasoning: '',
            isFinalAnswer: row.isFinalAnswer,
            interrupted: row.interrupted,
          ),
        );
      }
    }
    remove(id);
    if (items.isEmpty) return;
    final now = _now();
    _items.removeWhere((_, entry) => !entry.expires.isAfter(now));
    if (_items.length >= capacity) remove(_items.keys.first);
    _items[id] = (
      expires: now.add(lifetime),
      preview: ChatPreview(items.reversed.toList(growable: false), names),
    );
  }

  void remove(String id) => _items.remove(id);
  void clear() => _items.clear();
}

/// A page is a hint. Never splice over a gap, a projection rewind, a reset
/// or a different opening. The authoritative part always wins on overlap.
r.HistoryPage? earlierPreview(
  r.HistoryPage? page,
  r.SessionSnapshotEvent snapshot,
) {
  if (page == null ||
      page.events.isEmpty ||
      !snapshot.hasMore ||
      snapshot.isResync ||
      snapshot.events.isEmpty ||
      page.events.last.seq > snapshot.cursor) {
    return null;
  }
  final first = snapshot.events.first.seq;
  if (page.events.first.seq >= first || page.events.last.seq + 1 < first) {
    return null;
  }
  final older = page.events
      .takeWhile((e) => e.seq < first)
      .toList(growable: false);
  if (older.last.seq != first - 1) return null;
  for (var i = 1; i < older.length; i++) {
    if (older[i].seq != older[i - 1].seq + 1) return null;
  }
  return r.HistoryPage(older, page.hasMore);
}
