import 'package:flutter/material.dart';
import 'style.dart';
import 'refresh.dart';

/// The request/suggestion area scrolls away. The inbox tabs remain reachable
/// and the composer returns as soon as the user scrolls back toward the top.
class SessionFeed extends StatefulWidget {
  const SessionFeed({
    super.key,
    required this.identity,
    required this.appBar,
    required this.intro,
    required this.tabs,
    required this.rowCount,
    required this.builder,
    required this.refresh,
    this.rail,
    this.more,
    this.composer,
    this.locked = false,
  });
  final Object identity;
  final Widget appBar, intro;
  final Widget Function(VoidCallback top) tabs;
  final Widget? rail, composer;
  final int rowCount;
  final IndexedWidgetBuilder builder;
  final Future<void> Function() refresh;
  final VoidCallback? more;
  final bool locked;
  @override
  State<SessionFeed> createState() => _SessionFeedState();
}

class _SessionFeedState extends State<SessionFeed> {
  final scroll = ScrollController(keepScrollOffset: false);
  bool collapsed = false;
  double beforeRows = 0;
  @override
  void didUpdateWidget(SessionFeed old) {
    super.didUpdateWidget(old);
    if (old.identity != widget.identity) {
      collapsed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
      });
    }
  }

  void top() {
    if (scroll.hasClients) {
      final duration = context.motion(220);
      if (duration == Duration.zero) {
        scroll.jumpTo(0);
      } else {
        scroll.animateTo(0, duration: duration, curve: Curves.easeOutCubic);
      }
    }
    if (collapsed) setState(() => collapsed = false);
  }

  bool moved(ScrollUpdateNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final delta = n.scrollDelta ?? 0;
    if (delta > 0 && n.metrics.extentAfter < 430) widget.more?.call();
    if (widget.composer != null && !widget.locked && n.dragDetails != null) {
      final next = delta < -1 || n.metrics.pixels < 24
          ? false
          : n.metrics.pixels > 80 && delta > 0
          ? true
          : collapsed;
      if (next != collapsed) setState(() => collapsed = next);
    }
    return false;
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        collapsed &&
        !widget.locked &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return LayoutBuilder(
      builder: (ctx, bounds) => Column(
        children: [
          Expanded(
            child: TideRefresh(
              onRefresh: widget.refresh,
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: moved,
                child: CustomScrollView(
                  key: const ValueKey('session-scroll'),
                  controller: scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    widget.appBar,
                    SliverToBoxAdapter(child: widget.intro),
                    PinnedHeaderSliver(
                      child: ColoredBox(
                        color: context.c.surface,
                        child: widget.tabs(top),
                      ),
                    ),
                    if (widget.rail != null)
                      SliverToBoxAdapter(child: widget.rail),
                    SliverLayoutBuilder(
                      builder: (_, constraints) {
                        beforeRows = constraints.precedingScrollExtent;
                        return SliverList.separated(
                          itemCount: widget.rowCount,
                          itemBuilder: widget.builder,
                          separatorBuilder: (_, i) =>
                              const Divider(indent: 60, endIndent: 16),
                        );
                      },
                    ),
                    SliverLayoutBuilder(
                      builder: (_, constraints) {
                        // A short viewport of results should still reach the tabs,
                        // even when hiding the composer increases the available space.
                        final rows =
                            constraints.precedingScrollExtent - beforeRows;
                        final room =
                            constraints.viewportMainAxisExtent - rows - 46;
                        final extra = widget.rowCount >= 5
                            ? room.clamp(
                                12.0,
                                constraints.viewportMainAxisExtent + 12,
                              )
                            : 12.0;
                        return SliverToBoxAdapter(
                          child: SizedBox(height: extra),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.composer != null)
            // AnimatedSize can still be interpolating from the pre-IME height.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight),
              child: motionSize(
                context,
                milliseconds: 170,
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: compact
                    ? const SizedBox(width: double.infinity)
                    : widget.composer!,
              ),
            ),
        ],
      ),
    );
  }
}
