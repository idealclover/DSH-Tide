import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/tools_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const first = r.ToolChatItem(
    callId: 'read',
    name: 'read_file',
    arguments: '{"path":"README.md"}',
    status: r.ToolStatus.succeeded,
  );
  const second = r.ToolChatItem(
    callId: 'cmd',
    name: 'exec_command',
    arguments: '{"cmd":"dart analyze"}',
    status: r.ToolStatus.failed,
  );
  const progress = r.AssistantChatItem(id: 'p', text: '检查目录中。', reasoning: '');
  const answer = r.AssistantChatItem(
    id: 'a',
    text: '已经处理。',
    reasoning: '',
    isFinalAnswer: true,
  );
  const notice = r.NoticeChatItem(seq: 8, kind: 'error', text: '执行失败');
  final user = r.UserChatItem(
    seq: 9,
    time: DateTime(2026),
    text: '再查一下',
    images: const [],
    files: const [],
  );
  test(
    'a progress span is folded, final answer and human/notice boundaries survive',
    () {
      final rows = foldWork([
        first,
        progress,
        second,
        answer,
        user,
        first,
        notice,
        second,
        progress,
      ]);
      expect(rows, hasLength(7));
      expect((rows.first as WorkBlock).steps, [first, progress, second]);
      expect((rows.first as WorkBlock).tools, [first, second]);
      expect(rows[1], same(answer));
      expect(rows[2], same(user));
      expect(rows[4], same(notice));
      expect(rows.last, same(progress));
      expect(CallInfo(second).failed, isTrue);
      expect(CallInfo(first).summary, 'README.md');
    },
  );
  test(
    'search shows pattern and directory; unstructured arguments are still readable',
    () {
      final search = CallInfo(
        const r.ToolChatItem(
          callId: 's',
          name: 'grep',
          arguments: '{"path":"lib","pattern":"User"}',
          status: r.ToolStatus.succeeded,
        ),
      );
      expect(search.summary, '「User」 · lib');
      final other = CallInfo(
        const r.ToolChatItem(
          callId: 'r',
          name: 'shell',
          arguments: 'echo hello',
          status: r.ToolStatus.awaitingApproval,
        ),
      );
      expect(other.summary, 'echo hello');
      expect(other.state, '待批准');
    },
  );
}
