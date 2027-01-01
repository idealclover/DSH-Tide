import 'dart:collection';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/foundation.dart';
import 'files.dart';
import 'session_flow.dart';
import 'together.dart' show togetherAnswered;
import 'tools_view.dart';

/// Per conversation. Snapshot replacement and history prepends change the
/// log epoch, while streamed text changes only the short, uncommitted tail.
class ChatTimeline {
  ChatTimeline(this.transcript);
  final r.ChatTranscript transcript;
  final senders = <int, String>{};
  final _files = <PresentedFiles>[];
  final _handledEnds = <int>{};
  int? _epoch, _last;
  String? _native;
  Object? _answers;
  List<r.ChatItem>? _base;
  List<AgentChange> _changes = const [];
  List<Object> _prefix = const [];
  List<r.ChatItem> _open = const [];

  List<AgentChange> get changes => _changes;

  void _index(String? native) {
    final events = transcript.events as r.SessionLogView;
    final projection = transcript.projections.values['federatedHarness'];
    final answers = projection is Map ? projection['answers'] : null;
    if (_epoch != events.epoch ||
        _native != native ||
        !identical(answers, _answers)) {
      _epoch = events.epoch;
      _answers = answers;
      _native = native;
      _last = null;
      _base = null;
      senders.clear();
      _files.clear();
      _handledEnds.clear();
    }
    if (_last == events.newestSeq) return;
    final added = _last == null ? events : events.eventsAfter(_last!);
    _last = events.newestSeq;
    final groups = deliveriesFrom(added);
    if (groups.isNotEmpty) {
      _files.addAll(groups);
      _base = null;
    }
    for (final event in added) {
      if (event is r.TurnEndedEvent && togetherAnswered(events, event)) {
        _handledEnds.add(event.seq);
      }
      if (event is! r.AssistantMessageEvent) continue;
      final answer = answers is Map ? answers[event.message.id] : null;
      final provider = event.message.source.provider;
      if (answer is Map && answer['harness'] is String) {
        senders[event.seq] = answer['harness'] as String;
      } else if (provider != null && provider.startsWith('federated/')) {
        senders[event.seq] = provider.split('/').last;
      } else if (provider != null && provider.isNotEmpty) {
        senders[event.seq] = native ?? 'dsh';
      }
    }
  }

  List<Object> rows({
    String? native,
    List<AgentChange> changes = const [],
    Iterable<Object> extras = const [],
  }) {
    _index(native);
    final items = transcript.items;
    final old = _base;
    final live = items is r.LiveChatItems ? items : null;
    final unchanged =
        identical(items, old) ||
        (live != null &&
            old is r.LiveChatItems &&
            live.sharesDurablePrefix(old));
    if (!unchanged || !listEquals(changes, _changes)) {
      _base = items;
      _changes = List.unmodifiable(changes);
      final durable = live == null
          ? items
          : live.sublist(0, live.durableLength);
      _open = [];
      final rows = withSwitches(mergeDeliveries(durable, _files), _changes);
      _prefix = foldWork(
        _handledEnds.isEmpty ? rows : rows.where(_visible),
        openGroup: live == null ? null : _open,
      );
    }
    final tail = live == null
        ? <Object>[]
        : foldWork(_open.followedBy(live.skip(live.durableLength)));
    tail.addAll(extras);
    return tail.isEmpty ? _prefix : _Rows(_prefix, tail);
  }

  bool _visible(Object row) =>
      row is! r.NoticeChatItem ||
      row.kind != 'blocked' ||
      !_handledEnds.contains(row.seq);
}

/// Keep old snapshots valid when the reader scrolls up or selects text.
/// Avoid copying the prefix just to append a draft or queue receipt.
class _Rows extends ListBase<Object> {
  _Rows(this.head, this.tail);
  final List<Object> head, tail;
  @override
  int get length => head.length + tail.length;
  @override
  Object operator [](int index) =>
      index < head.length ? head[index] : tail[index - head.length];
  @override
  void operator []=(int index, Object value) =>
      throw UnsupportedError('read-only');
  @override
  set length(int value) => throw UnsupportedError('read-only');
}
