import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:dsh_tide/tools_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'protocol_test.dart' show FixtureCarrier;
import 'session_flow_test.dart' show message;
import 'support/fake_remote.dart' show followSnapshot, logRecord;

Map<String, Object?> call(int seq) => logRecord(seq, 'tool/call', {
  'name': 'read_file',
  'callId': 'call-$seq',
  'arguments': '{"path":"app/lib/session_$seq.dart"}',
});

void main() {
  for (final (earlier, after, live) in [
    (36, 0, true),
    (36, 4, true),
    (36, 7, true),
    (36, 0, false),
    (3, 0, true),
  ]) {
    testWidgets(
      'running tool fold restores reading position, previous=$earlier trailing=$after live=$live',
      (t) async {
        t.view.physicalSize = const Size(390, 760);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final host = FixtureCarrier();
        final client = await r.DshClient.connectCarrier(host);
        final d = Desk('fixture', client: client)..start();
        await t.pump(const Duration(milliseconds: 100));
        await t.pumpWidget(
          TideApp(
            start: Chat(desk: d, initial: 'a'),
          ),
        );
        await t.pump();
        final records = <Map<String, Object?>>[];
        void addText(String text) {
          final idx = records.length;
          records.add(logRecord(idx, 'user/message', message('m-$idx', text)));
        }

        for (int i = 0; i < earlier; i++) {
          addText('之前的消息 $i');
        }
        records.add(logRecord(records.length, 'turn/start', {'turn': 4}));
        for (int i = 0; i < 14; i++) {
          records.add(call(records.length));
        }
        for (int i = 0; i < after; i++) {
          addText('后续消息 $i');
        }
        void push(Object value) => host.link.push('session/follow', value);
        push(followSnapshot('a', cursor: records.length - 1, records: records));
        await t.pumpAndSettle();
        final scroll = t
            .widget<ListView>(find.byType(ListView).first)
            .controller!;
        final label = find.textContaining('次工具调用');
        if (after > 0) {
          scroll.jumpTo(166);
          await t.pumpAndSettle();
        }
        final group = find.byType(WorkSummary);
        final foldedHeight = t.getSize(group).height;
        var original = scroll.offset;
        var y = t.getCenter(label).dy;
        expect(label.hitTestable(), findsOneWidget);
        await t.tap(label);
        await t.pumpAndSettle();
        expect(t.getCenter(label).dy, closeTo(y, 1));
        if (after == 7) {
          // Read two more batches, then return to the header by hand. The
          // most recent position matters, not where expansion first began.
          for (var i = 0; i < 2; i++) {
            final next = find.textContaining('继续展开');
            await t.ensureVisible(next);
            await t.pumpAndSettle();
            await t.tap(next);
            await t.pumpAndSettle();
          }
          expect(find.textContaining('继续展开'), findsNothing);
          original += 70;
          scroll.jumpTo(original + t.getSize(group).height - foldedHeight);
          await t.pumpAndSettle();
          expect(t.getCenter(label).dy, closeTo(y + 70, 1));
          y = t.getCenter(label).dy;
        }
        if (live) {
          push(call(records.length));
          await t.pumpAndSettle();
        }
        expect(label.hitTestable(), findsOneWidget);
        await t.tap(label);
        await t.pump();
        expect(scroll.offset, closeTo(original, 1));
        expect(t.getCenter(label).dy, closeTo(y, 1));
        await t.pumpAndSettle();
        expect(scroll.offset, closeTo(original, 1));
        expect(t.getCenter(label).dy, closeTo(y, 1));
        expect(find.textContaining('继续展开'), findsNothing);
        if (live && after > 0) {
          await t.tap(find.byKey(const ValueKey('new-below')));
          await t.pumpAndSettle();
          expect(scroll.offset, 0);
          expect(find.textContaining('1 次工具调用'), findsOneWidget);
        } else {
          expect(
            find.textContaining('${live ? 15 : 14} 次工具调用'),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('new-below')), findsNothing);
        }
        await t.pumpWidget(const SizedBox());
        d.dispose();
        await client.close();
        await t.pump(const Duration(seconds: 1));
      },
    );
  }
}
