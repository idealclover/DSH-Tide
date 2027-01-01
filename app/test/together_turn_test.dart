import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/chat.dart';
import 'package:dsh_tide/chat_preview.dart';
import 'package:dsh_tide/chat_timeline.dart';
import 'package:dsh_tide/desk.dart';
import 'package:dsh_tide/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'protocol_test.dart' show FixtureCarrier;
import 'support/fake_remote.dart' show followSnapshot, logRecord;
import 'session_flow_test.dart' show event;

r.SessionLogEvent answer({
  int seq = 11,
  int turn = 2,
  String agent = 'codex',
  String? phase = 'final',
  String? provider,
  String text = '已完成',
  bool interrupted = false,
  bool tool = false,
}) => event(seq, 'assistant/message', {
  'turn': turn,
  'step': 7,
  'interrupted': interrupted,
  'message': {
    'id': 'answer-$seq',
    'role': 'assistant',
    'source': {
      'kind': 'model',
      'provider': provider ?? 'federated/$agent',
      'model': 'fixture',
      if (phase != null)
        'replayState': {
          'schema': 'dsh.federated.replay.v1',
          'harness': agent,
          'phase': phase,
        },
    },
    'content': [
      {'type': 'text', 'text': text},
      if (tool)
        {'type': 'tool-call', 'id': 'tool', 'name': 'read', 'arguments': '{}'},
    ],
  },
});
r.SessionLogEvent step({int turn = 2, int number = 7}) =>
    event(12, 'step/end', {'turn': turn, 'step': number});
r.SessionLogEvent end({
  int seq = 13,
  int turn = 2,
  String kind = 'blocked',
  bool hasReason = false,
}) => event(seq, 'turn/end', {
  'turn': turn,
  'reason': {'kind': kind, if (hasReason) 'message': 'policy'},
});

Iterable<String> notices(Iterable<Object> rows) =>
    rows.whereType<r.NoticeChatItem>().map((e) => e.kind);

void main() {
  testWidgets('only a genuine block renders in the conversation', (t) async {
    final host = FixtureCarrier();
    final client = await r.DshClient.connectCarrier(host);
    final desk = Desk('test', client: client)..start();
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(
      TideApp(
        start: Chat(desk: desk, initial: 'a'),
      ),
    );
    await t.pump();
    void push(Object frame) => host.link.push('session/follow', frame);
    push(
      followSnapshot(
        'a',
        cursor: 13,
        records: [
          for (final e in [answer(phase: null), step(), end()])
            logRecord(e.seq, e.type, e.data),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('Turn blocked'), findsNothing);
    expect(find.text('本轮执行被阻止。'), findsNothing);
    push(logRecord(14, 'turn/start', {'turn': 3}));
    push(
      logRecord(15, 'turn/end', {
        'turn': 3,
        'reason': {'kind': 'blocked'},
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('本轮执行被阻止。'), findsOneWidget);
    expect(find.text('Turn blocked'), findsNothing);
    await t.pumpWidget(const SizedBox());
    desk.dispose();
    await client.close();
    await t.pump(const Duration(seconds: 1));
  });

  for (final agent in ['codex', 'antigravity']) {
    test(
      'Together $agent live reply suppresses only the redundant end notice',
      () {
        final transcript = r.ChatTranscript();
        final timeline = ChatTimeline(transcript);
        for (final e in [answer(agent: agent), step(), end()]) {
          transcript.apply(e);
          expect(notices(timeline.rows()), isEmpty);
        }
        expect(
          timeline.rows().whereType<r.AssistantChatItem>().single.text,
          '已完成',
        );
        expect(timeline.senders[11], agent);
        expect(notices(transcript.items), ['blocked']);
        expect(
          (transcript.events.last as r.TurnEndedEvent).reason.kind,
          'blocked',
        );
        transcript.apply(end(seq: 14, turn: 3));
        expect(notices(timeline.rows()), ['blocked']);
      },
    );
    test(
      'Remote compact $agent history is consistent on preview and pagination',
      () {
        final rows = [answer(agent: agent, phase: null), step(), end()];
        final preview = ChatPreview.fromPage(r.HistoryPage(rows, false));
        expect(notices(preview.rows), isEmpty);
        expect(
          preview.rows.whereType<r.AssistantChatItem>().single.text,
          '已完成',
        );
        final transcript = r.ChatTranscript()
          ..prependHistory(r.HistoryPage(rows.skip(1).toList(), true));
        final timeline = ChatTimeline(transcript);
        expect(notices(timeline.rows()), ['blocked']);
        transcript.prependHistory(r.HistoryPage([rows.first], false));
        expect(notices(timeline.rows()), isEmpty);
        transcript.apply(answer(phase: 'commentary'));
        expect(notices(timeline.rows()), ['blocked']);
      },
    );
  }

  test('an explicit final can be followed directly by the end', () {
    final view = ChatPreview.fromPage(
      r.HistoryPage([answer(), end(seq: 12)], false),
    );
    expect(notices(view.rows), isEmpty);
  });

  test(
    'missing, nonfinal or contradictory evidence keeps a real block visible',
    () {
      for (final scenario in <String, List<r.SessionLogEvent>>{
        'no reply': [end()],
        'local': [answer(provider: 'local', phase: null), step(), end()],
        'mismatched source': [
          answer(provider: 'federated/claude'),
          step(),
          end(),
        ],
        'commentary': [answer(phase: 'commentary'), step(), end()],
        'unknown': [answer(phase: 'unknown'), step(), end()],
        'empty': [answer(text: '  '), step(), end()],
        'tool': [answer(phase: null, tool: true), step(), end()],
        'interrupted': [answer(interrupted: true), step(), end()],
        'other turn': [answer(turn: 1), step(), end()],
        'other step': [answer(phase: null), step(number: 8), end()],
        'gap': [answer(seq: 10), step(), end()],
        'explicit cause': [answer(), step(), end(hasReason: true)],
        'missing compact step': [answer(phase: null), end(seq: 12)],
        'new step': [
          answer(),
          event(12, 'step/start', {'turn': 2, 'step': 8}),
          end(),
        ],
      }.entries) {
        final view = ChatPreview.fromPage(r.HistoryPage(scenario.value, false));
        expect(notices(view.rows), ['blocked'], reason: scenario.key);
      }
    },
  );

  test('errors, interruption, cancellation and length limits stay visible', () {
    for (final kind in [
      'aborted',
      'interrupted',
      'max-tokens',
      'error',
      'completed',
    ]) {
      final view = ChatPreview.fromPage(
        r.HistoryPage([answer(), step(), end(kind: kind)], false),
      );
      expect(
        notices(view.rows),
        kind == 'completed' ? isEmpty : equals([kind]),
        reason: kind,
      );
    }
  });
}
