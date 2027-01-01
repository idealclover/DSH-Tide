import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reading_selection.dart';
import 'style.dart';

class CopyDiagramButton extends StatelessWidget {
  const CopyDiagramButton(this.source, {super.key});
  final String source;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '复制源码',
    icon: const Icon(CupertinoIcons.doc_on_doc, size: 18),
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: source));
      if (context.mounted) context.tell('已复制流程图源码');
    },
  );
}

class FlowchartView extends StatefulWidget {
  const FlowchartView({
    super.key,
    required this.source,
    required this.showSource,
    required this.canvas,
    required this.size,
    required this.entry,
    required this.description,
  });
  final String source;
  final bool showSource;
  final WidgetBuilder? canvas;
  final Size? size;
  final Offset? entry;
  final String? description;

  @override
  State<FlowchartView> createState() => _FlowchartViewState();
}

class _FlowchartViewState extends State<FlowchartView> {
  late bool source = widget.showSource;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Text(
        source ? '流程图源码' : '流程图',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        if (widget.canvas != null)
          TextButton(
            onPressed: () => setState(() => source = !source),
            child: Text(source ? '图示' : '源码'),
          ),
        CopyDiagramButton(widget.source),
        const SizedBox(width: 5),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.canvas != null)
            Offstage(
              offstage: source,
              child: LayoutBuilder(
                builder: (ctx, box) => _ZoomCanvas(
                  key: ValueKey(box.biggest),
                  viewport: box.biggest,
                  entry: widget.entry ?? widget.size!.center(Offset.zero),
                  size: widget.size!,
                  description: widget.description!,
                  child: widget.canvas!(ctx),
                ),
              ),
            ),
          if (source)
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
              child: ReadingSelection(
                child: Text(
                  widget.source,
                  style: context.t.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                    height: 1.6,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ZoomCanvas extends StatefulWidget {
  const _ZoomCanvas({
    super.key,
    required this.viewport,
    required this.size,
    required this.entry,
    required this.description,
    required this.child,
  });
  final Size viewport, size;
  final Offset entry;
  final String description;
  final Widget child;

  @override
  State<_ZoomCanvas> createState() => _ZoomCanvasState();
}

class _ZoomCanvasState extends State<_ZoomCanvas>
    with SingleTickerProviderStateMixin {
  static const double maxZoom = 6;
  static const double barHeight = 60;
  late final space = Size(
    widget.viewport.width,
    math.max(1, widget.viewport.height - barHeight),
  );
  late final fit = math
      .min(space.width / widget.size.width, space.height / widget.size.height)
      .clamp(.001, 1.5);
  late final controller = _Viewport(space, widget.size);
  late final initial = math.max(
    fit,
    (space.width / widget.size.width).clamp(.78, 1.0),
  );
  late final AnimationController animation;

  @override
  void initState() {
    super.initState();
    // A whole-page fit can make a tall chart unreadable. Open on its
    // entry point with an explicit overview button one tap away.
    controller.value = _matrix(
      initial,
      space.center(Offset.zero) - widget.entry * initial,
    );
    animation = AnimationController(vsync: this)..addListener(_tick);
  }

  Matrix4Tween? tween;
  Offset? tap;

  Matrix4 _matrix(double scale, Offset offset) => Matrix4.identity()
    ..setTranslationRaw(offset.dx, offset.dy, 0)
    ..scaleByDouble(scale, scale, scale, 1);

  void _tick() {
    controller.value = tween!.transform(
      Curves.easeOutCubic.transform(animation.value),
    );
  }

  void zoom(double target, [Offset? focal]) {
    final center = focal ?? space.center(Offset.zero);
    final point = controller.toScene(center);
    final scale = target.clamp(fit, maxZoom);
    final next = _matrix(scale, center - point * scale);
    animation.stop();
    final duration = context.motion(180);
    if (duration == Duration.zero) {
      controller.value = next;
    } else {
      tween = Matrix4Tween(begin: controller.value, end: next);
      animation.duration = duration;
      animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    animation.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: Semantics(
          image: true,
          label: widget.description,
          child: GestureDetector(
            onDoubleTapDown: (details) => tap = details.localPosition,
            onDoubleTap: () {
              final current = controller.value.getMaxScaleOnAxis();
              zoom(
                current > initial + .01 ? fit : math.max(1.2, current * 2),
                tap,
              );
            },
            child: InteractiveViewer(
              minScale: fit,
              maxScale: maxZoom,
              transformationController: controller,
              constrained: false,
              alignment: Alignment.topLeft,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              onInteractionStart: (_) => animation.stop(),
              child: widget.child,
            ),
          ),
        ),
      ),
      SizedBox(
        height: barHeight,
        child: ValueListenableBuilder(
          valueListenable: controller,
          builder: (ctx, matrix, _) {
            final scale = matrix.getMaxScaleOnAxis();
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: '缩小',
                  icon: const Icon(CupertinoIcons.minus, size: 19),
                  onPressed: scale > fit + .001
                      ? () => zoom(scale / 1.4)
                      : null,
                ),
                Flexible(
                  child: SizedBox(
                    width: 76,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${(scale * 100).round()}%',
                        style: ctx.t.labelLarge,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '放大',
                  icon: const Icon(CupertinoIcons.plus, size: 19),
                  onPressed: scale < maxZoom - .001
                      ? () => zoom(scale * 1.4)
                      : null,
                ),
                const SizedBox(height: 18, child: VerticalDivider(width: 24)),
                Tooltip(
                  message: '适应屏幕',
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.fit_screen_outlined, size: 21),
                    label: const Text('全图'),
                    onPressed: () => zoom(fit),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

/// Keep the short axis centred and clamp the long one during a fling or
/// pinch. Even a very tall / wide drawing cannot be dragged off screen.
class _Viewport extends TransformationController {
  _Viewport(this.viewport, this.content);
  final Size viewport, content;

  @override
  set value(Matrix4 next) {
    final scale = next.getMaxScaleOnAxis();
    double position(double available, double extent, double offset) {
      final room = available - extent * scale;
      return room >= 0 ? room / 2 : offset.clamp(room, 0.0);
    }

    final offset = next.getTranslation();
    super.value = next.clone()
      ..setTranslationRaw(
        position(viewport.width, content.width, offset.x),
        position(viewport.height, content.height, offset.y),
        0,
      );
  }
}
