import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

typedef SelectionListenerCallback =
    void Function(VoidCallback clear, bool active);

/// One selection per answer or document. MarkdownBody must use Text.rich
/// (selectable: false), otherwise each paragraph owns its own handles.
class ReadingSelection extends StatefulWidget {
  const ReadingSelection({super.key, required this.child, this.onSelecting});

  final Widget child;
  final SelectionListenerCallback? onSelecting;

  @override
  State<ReadingSelection> createState() => _ReadingSelectionState();
}

class _ReadingSelectionState extends State<ReadingSelection> {
  late final _delegate = _ParagraphSelection()..addListener(_changed);
  final _area = GlobalKey<SelectionAreaState>();
  bool _selecting = false;

  void _clear() => _area.currentState?.selectableRegion.clearSelection();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _delegate.bind(Scrollable.maybeOf(context, axis: Axis.vertical));
  }

  void _changed() {
    // Only assemble the text when copying, not on every drag update.
    final active = _delegate.value.status == SelectionStatus.uncollapsed;
    if (_selecting == active) return;
    _selecting = active;
    widget.onSelecting?.call(_clear, active);
  }

  @override
  void dispose() {
    if (_selecting) widget.onSelecting?.call(_clear, false);
    _delegate.removeListener(_changed);
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerUp: (_) => _delegate.stopDrag(),
      onPointerCancel: (_) => _delegate.stopDrag(),
      child: SelectionArea(
        key: _area,
        child: SelectionContainer(delegate: _delegate, child: widget.child),
      ),
    );
  }
}

/// Flutter normally concatenates selected widgets without delimiters.
/// Join only the fragments the platform selected, in reading order. A
/// wrapped line or inline style is part of its original paragraph.
class _ParagraphSelection extends StaticSelectionContainerDelegate {
  static final _bullet = RegExp(r'^(?:•|\d+\.)$');
  EdgeDraggingAutoScroller? _scroller;
  SelectionEdgeUpdateEvent? _wordDrag;

  // Each reply owns an independent selection inside a reversed ListView.
  // Flutter only adds edge scrolling to scrollables *inside* a region.
  void bind(ScrollableState? viewport) {
    if (_scroller?.scrollable == viewport) return;
    stopDrag();
    _scroller = viewport == null
        ? null
        : EdgeDraggingAutoScroller(
            viewport,
            velocityScalar: 25,
            onScrollViewScrolled: _extend,
          );
  }

  // Handle drags are repeated by SelectableRegion while pending. Long
  // presses only send word updates when the pointer itself moves.
  void _extend() {
    final drag = _wordDrag;
    if (drag != null) dispatchSelectionEvent(drag);
  }

  void stopDrag() {
    _wordDrag = null;
    _scroller?.stopAutoScroll();
  }

  @override
  SelectionResult handleClearSelection(ClearSelectionEvent event) {
    stopDrag();
    return super.handleClearSelection(event);
  }

  @override
  SelectionResult handleSelectionEdgeUpdate(SelectionEdgeUpdateEvent event) {
    final result = super.handleSelectionEdgeUpdate(event);
    final scroller = _scroller;
    if (scroller == null) return result;
    if (result == SelectionResult.pending || !scroller.scrollable.mounted) {
      stopDrag();
      return result;
    }
    final box = scroller.scrollable.context.findRenderObject()! as RenderBox;
    final viewport = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final content = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & containerSize,
    );
    final edge = (viewport.height / 2).clamp(0.0, 20.0);
    final y = event.globalPosition.dy.clamp(viewport.top, viewport.bottom);
    if ((y < viewport.top + edge && content.top < viewport.top) ||
        (y > viewport.bottom - edge && content.bottom > viewport.bottom)) {
      _wordDrag = event.granularity == TextGranularity.word ? event : null;
      scroller.startAutoScrollIfNecessary(
        Rect.fromLTWH(event.globalPosition.dx, y - edge, 0, edge * 2),
      );
      if (scroller.scrolling) return SelectionResult.pending;
    } else {
      stopDrag();
    }
    return result;
  }

  @override
  void dispose() {
    bind(null);
    super.dispose();
  }

  @override
  SelectedContent? getSelectedContent() {
    final output = StringBuffer();
    Rect? last;
    bool row = false, marker = false;
    for (final child in selectables) {
      final text = child.getSelectedContent()?.plainText;
      if (text == null || text.isEmpty || child.boundingBoxes.isEmpty) continue;
      final bounds = MatrixUtils.transformRect(
        getTransformFrom(child),
        child.boundingBoxes.first,
      );
      final bullet = _bullet.hasMatch(text);
      if (last != null) {
        final sameRow =
            bounds.top < last.bottom - .5 && bounds.bottom > last.top + .5;
        if (sameRow) {
          output.write(marker ? ' ' : '\t');
        } else {
          output.write(row || bullet ? '\n' : '\n\n');
        }
        row = sameRow;
      }
      output.write(text);
      marker = bullet;
      last = bounds;
    }
    return output.isEmpty
        ? null
        : SelectedContent(plainText: output.toString());
  }
}
