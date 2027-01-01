import 'package:dsh_remote/dsh_remote.dart' as r;

import 'files.dart';
import 'together.dart';

/// A successfully accepted submission may be claimed before it is written
/// into history (for instance while the host is compacting a long session).
class PromptEcho {
  const PromptEcho(this.text, this.files, this.time, {this.requestId, this.id});
  final String text;
  final List<String> files;
  final DateTime time;
  final String? requestId, id;

  factory PromptEcho.fromMessage(r.Message m, DateTime time) {
    final visible = splitUploads(m.text);
    return PromptEcho(
      visible.text,
      [
        for (final part in m.parts)
          if (part is r.ImagePart)
            '图片'
          else if (part is r.FilePart)
            part.attachment.name ?? '文件',
        for (final file in visible.files) file.name,
      ],
      time,
      requestId: m.source.requestId,
      id: m.id,
    );
  }

  String get key => requestId ?? id ?? time.microsecondsSinceEpoch.toString();
}

enum QueueAction { edit, remove, steer }

class AgentChange {
  const AgentChange(this.seq, this.from, this.to, {this.pending = false});
  final int seq;
  final String? from;
  final String to;
  final bool pending;
}

bool editablePrompt(r.QueuedPrompt item) =>
    item.message.source.isHuman &&
    item.message.parts.every((part) => part is r.TextPart);

String queuePreview(r.QueuedPrompt item) {
  final value = PromptEcho.fromMessage(
    item.message,
    DateTime.fromMillisecondsSinceEpoch(0),
  );
  return [
    if (value.text.isNotEmpty) value.text,
    ...value.files.map((f) => '〔$f〕'),
  ].join(' ');
}

/// Follow the same journal that powers the transcript. Index every inbox
/// slot, including engine context, because splice offsets count those too.
/// Only human submissions ever reach the widgets.
class SessionFlow {
  final _slots = <String, List<r.Message>>{'next-turn': [], 'next-step': []};
  final _claimed = <String, PromptEcho>{};
  final _known = <String>{};
  final _committed = <String>{};
  final _commands = <String, AgentChange>{};
  int _last = -1;
  String? _agent;
  bool compacting = false;
  bool running = false;

  List<AgentChange> get changes => _commands.values.toList(growable: false);
  bool _committedMessage(r.Message m) =>
      _committed.contains('m:${m.id}') ||
      (m.source.requestId != null &&
          _committed.contains('r:${m.source.requestId}'));

  List<r.QueuedPrompt> get waiting {
    // Keep every wire slot for splice offsets. Only presentation is deduplicated.
    final ids = <String>{}, requests = <String>{};
    return [
      for (final target in ['next-step', 'next-turn'])
        for (final m in _slots[target]!)
          if (m.source.isHuman &&
              m.id.isNotEmpty &&
              !_committedMessage(m) &&
              ids.add(m.id) &&
              (m.source.requestId == null || requests.add(m.source.requestId!)))
            r.QueuedPrompt(m, steering: target == 'next-step'),
    ];
  }

  List<PromptEcho> visibleEchoes(Iterable<PromptEcho> local) => [
    ..._claimed.values,
    for (final echo in local)
      if (!_known.contains(echo.requestId)) echo,
  ];
  bool observed(String requestId) => _known.contains(requestId);

  void reset(
    Iterable<r.SessionLogEvent> log, {
    r.SessionProjections? projections,
    bool keepInbox = false,
  }) {
    final current = keepInbox
        ? _slots.map((k, v) => MapEntry(k, v.toList()))
        : null;
    _slots.forEach((_, v) => v.clear());
    _claimed.clear();
    _commands.clear();
    _known.clear();
    _committed.clear();
    _agent = null;
    _last = -1;
    compacting = false;
    running = false;
    for (final event in log) {
      apply(event);
    }
    if (current != null || projections?.values['inbox'] is Map) {
      final inbox = current ?? projections!.inbox;
      for (final k in _slots.keys) {
        _slots[k] = [...?inbox[k]];
        for (final m in _slots[k]!) {
          _observe(m);
        }
      }
    }
    final external = projections?.values['federatedHarness'];
    final selected = external is Map ? external['selected'] : null;
    if (selected is Map && _commands.isNotEmpty) {
      final id = _commands.keys.last, last = _commands[id]!;
      final prev = selected['previousHarness'];
      if (last.from == null &&
          selected['harness'] == last.to &&
          prev is String &&
          agents.containsKey(prev) &&
          prev != last.to) {
        _commands[id] = AgentChange(
          last.seq,
          prev,
          last.to,
          pending: last.pending,
        );
      }
    }
  }

  void _observe(r.Message m) {
    if (!m.source.isHuman) return;
    final request = m.source.requestId;
    if (request != null) _known.add(request);
    _claimed.removeWhere(
      (id, e) => id == m.id || (request != null && e.requestId == request),
    );
  }

  /// True when the live model selector needs revalidation.
  bool apply(r.SessionLogEvent e, {String? currentAgent}) {
    if (e.seq <= _last) return false;
    _last = e.seq;
    if (e is r.InboxSplicedEvent) {
      final list = _slots[e.target];
      if (list == null) return false;
      final start = e.start.clamp(0, list.length);
      final end = (start + e.removedCount).clamp(start, list.length);
      for (final m in list.getRange(start, end)) {
        _observe(m);
        if (!e.canceled &&
            m.source.isHuman &&
            m.id.isNotEmpty &&
            !_committedMessage(m)) {
          _claimed[m.id] = PromptEcho.fromMessage(m, e.time);
        }
      }
      for (final m in e.inserted) {
        _observe(m);
      }
      list.replaceRange(start, end, e.inserted);
    } else if (e is r.UserMessageEvent) {
      _observe(e.message);
      if (e.message.source.isHuman) {
        if (e.message.id.isNotEmpty) _committed.add('m:${e.message.id}');
        if (e.message.source.requestId case final req?) {
          _committed.add('r:$req');
        }
      }
    } else if (e is r.TurnStartedEvent) {
      running = true;
    } else if (e is r.TurnEndedEvent) {
      running = false;
      compacting = false;
      _claimed.clear();
    } else if (e.type == 'compaction/start') {
      compacting = true;
    } else if (e.type == 'compaction/end') {
      compacting = false;
    } else if (e.type == 'command/run' && e.data['name'] == 'harness') {
      final args = e.data['args'];
      final command = e.data['commandId'];
      if (args is! String || command is! String || command.isEmpty) {
        return false;
      }
      var next = args.trim().split(RegExp(r'\s+')).first;
      if (next == 'agy') next = 'antigravity';
      if (!agents.containsKey(next)) return false;
      final source = _agent ?? currentAgent;
      _commands[command] = AgentChange(
        e.seq,
        source == next ? null : source,
        next,
        pending: true,
      );
    } else if (e.type == 'command/done') {
      final command = e.data['commandId'];
      final line = _commands[command];
      if (line == null || command is! String) return false;
      if (e.data['kind'] != 'success') {
        _commands.remove(command);
        return true;
      }
      if (line.to == _agent) {
        _commands.remove(command);
      } else {
        _commands[command] = AgentChange(line.seq, line.from, line.to);
      }
      _agent = line.to;
      return true;
    } else if (e is r.AssistantMessageEvent) {
      final provider = e.message.source.provider;
      if (provider != null && provider.isNotEmpty) {
        if (provider.startsWith('federated/')) {
          final name = provider.split('/').last;
          if (agents.containsKey(name)) _agent = name;
        } else {
          _agent ??= 'dsh';
        }
      }
    }
    return false;
  }
}

Iterable<Object> withSwitches(
  Iterable<Object> items,
  List<AgentChange> changes,
) sync* {
  int index = 0;
  for (final item in items) {
    final seq = timelineSequence(item);
    while (index < changes.length &&
        (seq == null || changes[index].seq <= seq)) {
      yield changes[index++];
    }
    yield item;
  }
  yield* changes.skip(index);
}
