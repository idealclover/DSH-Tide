// Opt-in benchmark. Report times for the UI projection only, without setting
// a machine-dependent performance threshold in the regression suite.
import 'package:flutter/foundation.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat_timeline.dart';
import 'package:dsh_tide/tools_view.dart';
import 'package:dsh_tide/files.dart';
import 'package:dsh_tide/session_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import '../test/chat_timeline_test.dart' show user, reply;

void main() {
  test('compare full and cached UI projections', () {
    for (final n in [100, 1000, 10000]) {
      final t = r.ChatTranscript();
      final cache = ChatTimeline(t);
      for (int i = 1; i <= n; i++) {
        t.apply(i.isEven ? reply(i, 'federated/codex') : user(i));
      }
      t.apply(
        r.AssistantStreamStarted(
          'a',
          1,
          turn: n + 2,
          step: 1,
          startedAfterSeq: n,
        ),
      );
      final before = <int>[], after = <int>[];
      for (var i = 0; i < 96; i++) {
        t.apply(
          r.AssistantChunkEvent(
            'a',
            2 + i,
            index: i,
            time: DateTime(2026),
            chunk: i == 0
                ? const r.BlockStartChunk(0, 'text')
                : const r.TextDeltaChunk(0, '。'),
          ),
        );
        final lines = t.items;
        final sw = Stopwatch()..start();
        final full = foldWork(
          withSwitches(withDeliveries(lines, t.events), const []),
        );
        sw.stop();
        final fast = Stopwatch()..start();
        final incremental = cache.rows();
        fast.stop();
        expect(incremental.length, full.length);
        expect(incremental.last, same(full.last));
        if (i >= 15) {
          before.add(sw.elapsedMicroseconds);
          after.add(fast.elapsedMicroseconds);
        }
      }
      before.sort();
      after.sort();
      debugPrint(
        'timeline $n p50.us=${before[40]}->${after[40]} p95.us=${before[76]}->${after[76]}',
      );
    }
  });
}
