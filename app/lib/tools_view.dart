import 'dart:convert';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'style.dart';

/// Fold transient progress prose together with its calls, without crossing
/// human messages, notices or a durable answer. The last answer stays outside.
class WorkBlock {
  WorkBlock(this.steps);
  final List<r.ChatItem> steps;
  late final tools = steps.whereType<r.ToolChatItem>().toList();
  String get key => 'work-${tools.first.key}';
}

List<Object> foldWork(Iterable<Object> input, {List<r.ChatItem>? openGroup}) {
  final output = <Object>[];
  final pending = <r.ChatItem>[];
  void flush() {
    final last = pending.lastIndexWhere((e) => e is r.ToolChatItem);
    if (last >= 0) {
      output.add(WorkBlock(pending.sublist(0, last + 1)));
    }
    output.addAll(pending.skip(last + 1));
    pending.clear();
  }

  for (final line in input) {
    if (line is! r.ChatItem) {
      flush();
      output.add(line);
      continue;
    }
    if (line is r.AssistantChatItem && line.text.trim().isEmpty) continue;
    if (line is r.ToolChatItem ||
        line is r.AssistantChatItem &&
            !line.isFinalAnswer &&
            !line.streaming &&
            !line.interrupted) {
      pending.add(line);
    } else {
      flush();
      output.add(line);
    }
  }
  // A streaming tool may still join this group across the durable boundary.
  if (openGroup == null) {
    flush();
  } else {
    openGroup.addAll(pending);
  }
  return output;
}

Object? _parsed(String data) {
  final s = data.trim();
  if (s.length <= 150000 && (s.startsWith('{') || s.startsWith('['))) {
    try {
      return jsonDecode(s);
    } on FormatException {
      return null;
    }
  }
  return null;
}

String _plain(Object? v, [int depth = 0]) {
  if (depth > 7) return '…';
  if (v is Map) {
    return v.entries
        .map(
          (e) => '${labelFor(e.key.toString())}　${_plain(e.value, depth + 1)}',
        )
        .join('\n');
  }
  if (v is List) return v.map((e) => _plain(e, depth + 1)).join('\n');
  return switch (v) {
    true => '是',
    false => '否',
    null => '—',
    _ => v.toString(),
  };
}

String labelFor(String raw) =>
    const {
      'cmd': '命令',
      'command': '命令',
      'workdir': '工作目录',
      'cwd': '工作目录',
      'path': '路径',
      'filePath': '文件',
      'file_path': '文件',
      'pattern': '匹配内容',
      'query': '关键词',
      'text': '文字',
      'output': '输出',
      'stdout': '标准输出',
      'stderr': '错误输出',
      'exit_code': '退出码',
      'content': '内容',
      'url': '网址',
      'instructions': '操作说明',
      'description': '说明',
      'patch': '变更',
      'diff': '变更',
      'input': '输入',
      'old_string': '原内容',
      'new_string': '新内容',
      'start_line': '起始行',
      'end_line': '结束行',
      'limit': '读取数量',
      'offset': '偏移',
      'timeout': '超时',
      'timeout_ms': '超时（毫秒）',
      'max_output_tokens': '最大返回量',
      'yield_time_ms': '等待（毫秒）',
      'title': '标题',
    }[raw] ??
    raw.replaceAll('_', ' ');

class CallInfo {
  CallInfo(this.item);
  final r.ToolChatItem item;
  late final Map fields = switch (_parsed(item.arguments)) {
    Map m => m,
    List l => {'input': l},
    _ => item.arguments.trim().isEmpty ? {} : {'input': item.arguments},
  };
  String get name => item.name.split('__').last;
  String get kind {
    final n = name.toLowerCase();
    if (n.contains('patch') || n.contains('edit') || n.contains('write_file')) {
      return '修改文件';
    }
    if (n.contains('read') || n == 'cat' || n == 'view_image') {
      return n == 'view_image' ? '查看图片' : '读取文件';
    }
    if (n.contains('exec') ||
        n.contains('bash') ||
        n == 'shell' ||
        n == 'terminal' ||
        n == 'command') {
      return '运行命令';
    }
    if (n.contains('search') ||
        n.contains('grep') ||
        n.contains('find') ||
        n == 'glob') {
      return '搜索';
    }
    if (n.contains('fetch') || n.contains('web')) return '访问网页';
    if (n.contains('todo')) return '更新计划';
    if (n.contains('list')) return '列出内容';
    return name.replaceAll('_', ' ');
  }

  String get summary {
    if (kind == '搜索') {
      final term = fields['pattern'] ?? fields['query'];
      if (term is String && term.isNotEmpty) {
        final path = fields['path'];
        return path is String ? '「$term」 · $path' : '「$term」';
      }
    }
    for (final key in [
      'description',
      'title',
      'file_path',
      'filePath',
      'path',
      'command',
      'cmd',
      'pattern',
      'query',
      'url',
      'workdir',
      'input',
    ]) {
      final value = fields[key];
      if (value == null) continue;
      final s = value is List ? value.join(' ') : _plain(value);
      if (s.startsWith('*** Begin Patch')) {
        final path = RegExp(
          r'\*\*\* (?:Add|Delete|Update) File: ([^\n]+)',
        ).firstMatch(s)?.group(1);
        if (path != null) return path;
      }
      if (s.trim().isNotEmpty) return s.trim().split('\n').first;
    }
    return item.name;
  }

  String get state => switch (item.status) {
    r.ToolStatus.streaming => '准备中',
    r.ToolStatus.awaitingApproval => '待批准',
    r.ToolStatus.running => '执行中',
    r.ToolStatus.succeeded => '完成',
    r.ToolStatus.failed => '失败',
    r.ToolStatus.denied => '已拒绝',
    r.ToolStatus.cancelled => '已取消',
  };
  bool get failed => [
    r.ToolStatus.failed,
    r.ToolStatus.denied,
    r.ToolStatus.cancelled,
  ].contains(item.status);
  IconData get icon => switch (kind) {
    '读取文件' => CupertinoIcons.doc_text,
    '运行命令' => CupertinoIcons.chevron_left_slash_chevron_right,
    '搜索' => CupertinoIcons.search,
    '修改文件' => CupertinoIcons.pencil,
    '访问网页' => CupertinoIcons.globe,
    '查看图片' => CupertinoIcons.photo,
    _ => CupertinoIcons.gear,
  };
}

class WorkSummary extends StatefulWidget {
  const WorkSummary(this.block, {super.key});
  final WorkBlock block;

  @override
  State<WorkSummary> createState() => _WorkSummaryState();
}

class _WorkSummaryState extends State<WorkSummary> {
  static const batch = 6;
  int shown = 0;
  late final _details = GlobalKey();
  WorkBlock get block => widget.block;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    shown =
        PageStorage.maybeOf(context)?.readState(context, identifier: block.key)
            as int? ??
        shown;
  }

  // In a reversed transcript, growing a child would push its label above
  // the viewport. Preserve the tapped row while revealing the rows below.
  void reveal(int count) {
    final scroll = Scrollable.maybeOf(context)?.position;
    final box = context.findRenderObject() as RenderBox?;
    final anchor = box?.localToGlobal(Offset.zero).dy;
    // In a reversed sliver the current offset still includes the details.
    // Once removed, the header may be outside the cache and its transform
    // no longer finite. Compensate while both it and the panel are laid out.
    final collapse = count == 0;
    if (collapse &&
        scroll != null &&
        scroll.axisDirection == AxisDirection.up &&
        scroll.hasPixels &&
        scroll.hasContentDimensions) {
      final height = _details.currentContext?.size?.height ?? 0;
      final target = (scroll.pixels - height).clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if ((target - scroll.pixels).abs() > .5) scroll.jumpTo(target);
    }
    setState(() => shown = count);
    PageStorage.maybeOf(
      context,
    )?.writeState(context, count, identifier: block.key);
    if (collapse ||
        scroll == null ||
        scroll.axisDirection != AxisDirection.up ||
        anchor == null ||
        !anchor.isFinite) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !box!.attached ||
          !scroll.hasPixels ||
          !scroll.hasContentDimensions) {
        return;
      }
      final moved = box.localToGlobal(Offset.zero).dy;
      if (!moved.isFinite) return;
      final next = (scroll.pixels + anchor - moved).clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if ((next - scroll.pixels).abs() > .5) scroll.jumpTo(next);
    });
  }

  @override
  Widget build(BuildContext ctx) {
    final open = shown > 0;
    final calls = block.tools;
    final ask = calls.any((e) => e.status == r.ToolStatus.awaitingApproval);
    final live = calls.any(
      (e) =>
          e.status == r.ToolStatus.running ||
          e.status == r.ToolStatus.streaming,
    );
    final status = ask
        ? '等待批准'
        : live
        ? '正在执行'
        : '执行过程';
    final color = ask
        ? ctx.amber
        : live
        ? ctx.c.primary
        : ctx.c.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            expanded: open,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: color,
                minimumSize: const Size(48, 46),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              onPressed: () => reveal(open ? 0 : batch),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.layers, size: 17),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      '$status · ${calls.length} 次工具调用',
                      style: ctx.t.bodySmall!.copyWith(color: color),
                    ),
                  ),
                  const SizedBox(width: 5),
                  AnimatedRotation(
                    turns: open ? .25 : 0,
                    duration: ctx.motion(170),
                    child: const Icon(CupertinoIcons.chevron_right, size: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          TweenAnimationBuilder<double>(
            key: _details,
            duration: ctx.motion(170),
            curve: Curves.easeOut,
            tween: Tween(begin: 0, end: 1),
            builder: (_, v, child) => Opacity(opacity: v, child: child),
            child: Container(
              margin: const EdgeInsets.only(left: 12, bottom: 12),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: ctx.c.outlineVariant, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in block.steps.take(shown)) _step(ctx, item),
                  if (shown < block.steps.length)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => reveal(shown + batch),
                        child: Text(
                          '继续展开 · 剩余 ${block.steps.length - shown} 步',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _step(BuildContext ctx, r.ChatItem step) {
    if (step is r.AssistantChatItem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: SelectableText(step.text, style: ctx.t.bodyMedium),
      );
    }
    final info = CallInfo(step as r.ToolChatItem);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 20,
      horizontalTitleGap: 10,
      leading: Icon(info.icon, size: 21, color: ctx.c.onSurfaceVariant),
      title: Text(info.kind, style: ctx.t.titleMedium),
      subtitle: Text(
        info.summary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            info.state,
            style: ctx.t.bodySmall!.copyWith(
              color: info.failed ? ctx.c.error : ctx.c.primary,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_right, size: 14),
        ],
      ),
      onTap: () => ctx.push(ToolDetails(info)),
    );
  }
}

class DetailData extends StatelessWidget {
  const DetailData(this.data, {super.key, this.canCopy = true});
  final Object? data;
  final bool canCopy;
  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final value = data;
    final items = value is Map
        ? value.entries.map((e) => MapEntry(e.key.toString(), _plain(e.value)))
        : [MapEntry('', _plain(value))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final kv in items)
          if (kv.key.isNotEmpty &&
              kv.value.length <= 36 &&
              !kv.value.contains('\n') &&
              ![
                'cmd',
                'command',
                'patch',
                'diff',
                'output',
                'stdout',
                'stderr',
              ].contains(kv.key))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 104),
                    child: Text(labelFor(kv.key), style: ctx.t.bodySmall),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: SelectableText(kv.value, style: ctx.t.bodyMedium),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (kv.key.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(labelFor(kv.key), style: ctx.t.bodySmall),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: ctx.c.surfaceContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SelectableText(
                              kv.value.isEmpty ? '—' : kv.value,
                              style: ctx.t.bodyMedium!.copyWith(
                                fontFamily:
                                    [
                                      'cmd',
                                      'command',
                                      'patch',
                                      'diff',
                                    ].contains(kv.key)
                                    ? 'monospace'
                                    : null,
                              ),
                            ),
                          ),
                          if (canCopy && kv.value.isNotEmpty)
                            IconButton(
                              tooltip: '复制内容',
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: kv.value),
                                );
                                ctx.tell('已复制');
                              },
                              icon: const Icon(
                                CupertinoIcons.doc_on_doc,
                                size: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class ToolDetails extends StatelessWidget {
  const ToolDetails(this.info, {super.key});
  final CallInfo info;
  @override
  Widget build(BuildContext ctx) {
    final item = info.item;
    final raw = item.resultText;
    final result = raw.isNotEmpty ? raw : item.failure?.reason ?? '没有文字输出';
    return Scaffold(
      appBar: AppBar(title: Text(info.kind)),
      body: SafeArea(
        child: centered(
          ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
            children: [
              Row(
                children: [
                  Expanded(child: Text(item.name, style: ctx.t.titleMedium)),
                  Text(
                    info.state,
                    style: TextStyle(
                      color: info.failed ? ctx.c.error : ctx.good,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (info.fields.isNotEmpty) DetailData(info.fields),
              const SizedBox(height: 6),
              Text('执行结果', style: ctx.t.titleMedium),
              const SizedBox(height: 8),
              DetailData(_parsed(result) ?? result),
              if (item.arguments.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('原始参数'),
                  children: [DetailData(item.arguments)],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
