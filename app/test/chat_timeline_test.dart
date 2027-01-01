import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat_timeline.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/session_flow.dart';
import 'package:dsh_tide/tools_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'session_flow_test.dart' show event, message;
import 'support/fake_remote.dart' show followSnapshot, logRecord;

r.SessionLogEvent user(int seq) =>
    event(seq, 'user/message', message('$seq', '文本$seq'));
r.SessionLogEvent reply(int seq, String provider) =>
    event(seq, 'assistant/message', {
      'turn': seq,
      'step': 1,
      'message': {
        'id': 'r$seq',
        'role': 'assistant',
        'source': {'kind': 'model', 'provider': provider},
        'content': [
          {'type': 'text', 'text': '回答$seq'},
        ],
      },
    });
r.SessionLogEvent file(int seq, String name) =>
    event(seq, 'deliverables/presented', {
      'files': [
        {'path': name},
      ],
    });

String key(Object row) => switch (row) {
  WorkBlock b => b.steps.map(key).join('/'),
  PresentedFiles p => p.files.map((f) => f.path).join(','),
  AgentChange a => a.to,
  r.AssistantChatItem a => a.text,
  r.ChatItem m => m.key,
  _ => row.toString(),
};
void main() {
  test(
    'timeline agrees with a full fold during streaming, tool updates, switches and prepends',
    () {
      final t = r.ChatTranscript();
      final cache = ChatTimeline(t);
      final changes = <AgentChange>[];
      List<Object> check() {
        final rows = cache.rows(changes: changes);
        final full = foldWork(
          withSwitches(withDeliveries(t.items, t.events), changes),
        );
        expect(rows.map(key), full.map(key));
        return rows;
      }

      t
        ..apply(user(5))
        ..apply(reply(6, 'federated/codex'))
        ..apply(file(7, '/report.md'));
      final initial = check();
      expect(cache.senders[6], 'codex');
      expect(check(), same(initial));
      changes.add(const AgentChange(8, 'codex', 'dsh'));
      check();
      t
        ..apply(user(9))
        ..apply(
          event(10, 'tool/call', {
            'callId': 'first',
            'name': 'read_file',
            'arguments': '{}',
          }),
        )
        ..apply(
          const r.AssistantStreamStarted(
            'a',
            1,
            turn: 11,
            step: 1,
            startedAfterSeq: 10,
          ),
        );
      int index = 0;
      void chunk(r.StreamChunk chunk) {
        t.apply(
          r.AssistantChunkEvent(
            'a',
            2 + index,
            index: index++,
            time: DateTime(2026),
            chunk: chunk,
          ),
        );
        check();
      }

      chunk(const r.BlockStartChunk(0, 'tool-call'));
      chunk(
        const r.ToolCallDeltaChunk(
          0,
          id: 'live',
          name: 'test',
          argumentsDelta: '{}',
        ),
      );
      chunk(const r.BlockStartChunk(1, 'text'));
      chunk(const r.TextDeltaChunk(1, '从前'));
      final before = check();
      final snapshot = before.map(key).toList();
      chunk(const r.TextDeltaChunk(1, '有座山'));
      final after = check();
      expect(after.first, same(before.first));
      expect(after.map(key), contains('从前有座山'));
      expect(before.map(key), snapshot);
      expect(cache.rows(changes: changes, extras: const ['排队']).last, '排队');
      t.prependHistory(
        r.HistoryPage([
          user(1),
          reply(2, 'federated/antigravity'),
          file(3, '/old'),
        ], false),
      );
      check();
      expect(cache.senders[2], 'antigravity');
      t.apply(file(7, '/replacement'));
      expect(check().map(key), contains('/replacement'));
      t.apply(reply(6, 'local'));
      check();
      expect(cache.senders[6], 'dsh');
      t.apply(file(12, '/end'));
      expect(check().map(key), contains('/end'));
      changes.clear();
      t.apply(
        r.SessionSnapshotEvent.fromJson(
          'test',
          followSnapshot(
            'test',
            cursor: 5,
            records: [logRecord(5, 'user/message', message('reset', 'reset'))],
          ),
        ),
      );
      expect(check(), hasLength(1));
      expect(cache.senders, isEmpty);
    },
  );
}
