import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'desk.dart';
import 'search_results.dart';
import 'session_search.dart';
import 'style.dart';

/// DSH excerpts can start a paragraph before the first match. Trim the prefix
/// on grapheme boundaries so the hit is visible even in a narrow split pane.
/// Normalize whitespace only *after* slicing the original UTF-16 offsets.
TextSpan hitSpan(BuildContext context, SessionHit hit, {bool compact = true}) {
  final text = hit.snippet;
  final first = hit.highlights.firstOrNull?.start ?? 0;
  final prefix = text.substring(0, first);
  final width = MediaQuery.sizeOf(context).width;
  final font = MediaQuery.textScalerOf(context).scale(14);
  final keep = ((width - 80) / font * .7).floor().clamp(4, 22);
  final before = compact ? prefix.characters.takeLast(keep).toString() : prefix;
  final matchStyle = TextStyle(
    fontWeight: FontWeight.w700,
    color: context.c.onPrimaryContainer,
    backgroundColor: context.c.primaryContainer,
  );
  String clean(String s) => compact ? s.replaceAll(RegExp(r'\s+'), ' ') : s;
  final spans = <InlineSpan>[
    if (before.length < prefix.length) const TextSpan(text: '…'),
    TextSpan(text: clean(before)),
  ];
  var cursor = first;
  for (final range in hit.highlights) {
    if (cursor < range.start) {
      spans.add(TextSpan(text: clean(text.substring(cursor, range.start))));
    }
    spans.add(
      TextSpan(
        text: clean(text.substring(range.start, range.end)),
        style: matchStyle,
      ),
    );
    cursor = range.end;
  }
  spans.add(TextSpan(text: clean(text.substring(cursor))));
  return TextSpan(children: spans);
}

class SearchRow extends StatelessWidget {
  const SearchRow({
    super.key,
    required this.hit,
    required this.topic,
    required this.folder,
    required this.selected,
    required this.open,
  });
  final SessionHit hit;
  final Topic? topic;
  final String? folder;
  final bool selected;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final title = topic?.title ?? (hit.title.isEmpty ? '未命名会话' : hit.title);
    final agent = topic?.engine ?? nativeAgent(hit.id);
    final subtitle = [
      hit.label,
      if (folder?.isNotEmpty == true) folder,
    ].join(' · ');
    final titleMatch =
        (hit.titleOnly || title == hit.snippet) && hit.snippet.isNotEmpty;
    final titleStyle = context.t.titleMedium!.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    return Material(
      color: selected ? context.c.surfaceContainerHigh : context.c.surface,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 11, 16, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 33,
                child: agent == null || agent == unresolved
                    ? Icon(
                        CupertinoIcons.chat_bubble_text,
                        size: 23,
                        color: context.c.primary,
                      )
                    : AgentMark(agent, size: 33),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (titleMatch)
                      Text.rich(
                        hitSpan(context, hit),
                        style: titleStyle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        title,
                        style: titleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (!titleMatch && hit.snippet.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text.rich(
                        hitSpan(context, hit),
                        style: context.t.bodyMedium!.copyWith(
                          fontSize: 14,
                          height: 1.45,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.bodySmall!.copyWith(
                        color: context.c.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SearchStatus extends StatelessWidget {
  const SearchStatus(
    this.results, {
    super.key,
    required this.empty,
    required this.online,
    required this.sessions,
  });
  final SearchResults results;
  final bool empty, online;
  final VoidCallback sessions;

  @override
  Widget build(BuildContext context) {
    final r = results;
    Widget status() {
      if (r.invalid) return const Hint('请缩短关键词，最多 500 个字符。');
      if (!online) return const SizedBox.shrink();
      if (r.disabled) return Hint('电脑未提供全文搜索。', action: '搜会话', onTap: sessions);
      if (r.failed) return Hint('搜索中断了。', action: '重试', onTap: r.retry);
      if (r.busy) {
        return Semantics(
          liveRegion: true,
          label: '正在搜索',
          child: const Center(child: TideActivity(markSize: 28)),
        );
      }
      if (r.more) {
        return TextButton(onPressed: r.next, child: const Text('加载更多结果'));
      }
      if (r.partial) {
        return Hint(
          r.indexing ? '电脑正在建立索引，结果可能不全。' : '部分历史暂时无法搜索。',
          action: '刷新',
          onTap: r.retry,
        );
      }
      if (empty) return Hint('没有找到匹配的消息或标题。', action: '搜会话', onTap: sessions);
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: status(),
    );
  }
}

/// Reading a search result doesn't move the live bottom anchor. Only build
/// the viewport around the matching row, with older rows above the center.
class HitContext extends StatelessWidget {
  const HitContext({
    super.key,
    required this.index,
    required this.length,
    required this.item,
    required this.earlier,
  });
  final int index, length;
  final IndexedWidgetBuilder item;
  final WidgetBuilder? earlier;

  @override
  Widget build(BuildContext context) {
    const center = ValueKey('matched-message');
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 6, 17, 8),
      child: CustomScrollView(
        primary: false,
        center: center,
        anchor: index == 0 ? 0 : .24,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverList.builder(
            itemCount: index + (earlier == null ? 0 : 1),
            itemBuilder: (ctx, i) =>
                i == index ? earlier!(ctx) : item(ctx, index - i - 1),
          ),
          SliverList.builder(
            key: center,
            itemCount: length - index,
            itemBuilder: (ctx, i) => item(ctx, index + i),
          ),
        ],
      ),
    );
  }
}

class HitBar extends StatelessWidget {
  const HitBar(
    this.hit, {
    super.key,
    required this.latest,
    required this.updated,
    this.seek,
    this.loading = false,
  });
  final SessionHit hit;
  final VoidCallback latest;
  final bool updated, loading;
  final VoidCallback? seek;

  @override
  Widget build(BuildContext context) => Material(
    color: context.c.surfaceContainer,
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => sheet<void>(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hit.label, style: context.t.titleMedium),
                  const SizedBox(height: 10),
                  SelectableText.rich(
                    hitSpan(context, hit, compact: false),
                    style: context.t.bodyMedium,
                  ),
                ],
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 7, 0, 7),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.search,
                      color: context.c.primary,
                      size: 16,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text.rich(
                        hitSpan(context, hit),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.bodySmall!.copyWith(
                          color: context.c.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!updated && loading)
          const SizedBox(
            width: 44,
            child: Center(child: TideActivity(markSize: 23)),
          )
        else if (!updated && seek != null)
          TextButton(onPressed: seek, child: const Text('向前查找')),
        if (updated)
          TextButton(onPressed: latest, child: const Text('有新消息'))
        else
          IconButton(
            tooltip: '回到最新消息',
            onPressed: latest,
            icon: const Icon(CupertinoIcons.xmark, size: 17),
          ),
      ],
    ),
  );
}
