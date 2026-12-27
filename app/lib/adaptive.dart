import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureType, DisplayFeatureState;
import 'package:flutter/material.dart';
import 'style.dart';
import 'desk.dart';

/// Logical window coordinates. A real hinge may be off-centre or have a gap.
class PanePlan {
  const PanePlan(
    this.bounds,
    this.listWidth,
    this.gap,
    this.canSplit,
    this.split,
  );
  final Rect bounds;
  final double listWidth, gap;
  final bool canSplit, split;
  static PanePlan of(
    Size size,
    List<DisplayFeature> features,
    bool preferSplit,
  ) {
    var bounds = Offset.zero & size;
    Rect? seam;
    for (final f in features) {
      final b = f.bounds;
      if (f.type != DisplayFeatureType.hinge &&
          f.type != DisplayFeatureType.fold) {
        continue;
      }
      if (b.height >= size.height * .6 && b.left > 0 && b.right < size.width) {
        seam = b;
      }
      if (b.width >= size.width * .6 &&
          b.top > 0 &&
          b.bottom < size.height &&
          (b.height > 0 || f.state == DisplayFeatureState.postureHalfOpened)) {
        bounds = b.top >= size.height - b.bottom
            ? Rect.fromLTRB(0, 0, size.width, b.top)
            : Rect.fromLTRB(0, b.bottom, size.width, size.height);
      }
    }
    final canSplit = seam == null
        ? size.width >= 640
        : seam.left >= 278 && size.width - seam.right >= 310;
    final split = canSplit && preferSplit;
    // A physical gap cannot render a single unbroken page. Use the larger
    // region in full-screen, but use the whole display on a seamless fold.
    if (!split && seam != null && seam.width > 0) {
      bounds = seam.left > size.width - seam.right
          ? Rect.fromLTRB(0, bounds.top, seam.left, bounds.bottom)
          : Rect.fromLTRB(seam.right, bounds.top, size.width, bounds.bottom);
    }
    return PanePlan(
      bounds,
      seam?.left ?? (size.width * .403).clamp(298.0, 394.0),
      math.max(1.0, seam?.width ?? 0),
      canSplit,
      split,
    );
  }
}

class LayoutToggle extends StatelessWidget {
  const LayoutToggle({super.key, required this.split, required this.toggle});
  final bool split;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: split ? '切换到全屏' : '切换到分栏',
    icon: Icon(
      split ? Icons.open_in_full_rounded : Icons.vertical_split_outlined,
      size: 21,
    ),
    onPressed: toggle,
  );
}

/// Keep the chosen assistant visible even when a wide window folds shut.
class EngineRail extends StatefulWidget {
  const EngineRail({
    super.key,
    required this.value,
    required this.options,
    required this.change,
  });
  final String? value;
  final Iterable<String> options;
  final ValueChanged<String?> change;
  @override
  State<EngineRail> createState() => _EngineRailState();
}

class _EngineRailState extends State<EngineRail> {
  final keys = <String, GlobalKey>{};
  double width = -1;
  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final item = keys[widget.value ?? '']?.currentContext;
      if (item != null) {
        Scrollable.maybeOf(item, axis: Axis.horizontal)?.position.ensureVisible(
          item.findRenderObject()!,
          alignment: .5,
          duration: context.motion(190),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void didUpdateWidget(EngineRail old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) reveal();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      if (width != box.maxWidth) {
        width = box.maxWidth;
        reveal();
      }
      final order = <String>{
        '',
        for (final key in agents.keys)
          if (widget.options.contains(key)) key,
      };
      return SingleChildScrollView(
        key: const ValueKey('engine-rail'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(13, 0, 10, 0),
        child: Row(
          children: [
            for (final value in order)
              Builder(
                builder: (ctx) {
                  final active = value == (widget.value ?? '');
                  return Semantics(
                    selected: active,
                    button: true,
                    child: GestureDetector(
                      key: keys.putIfAbsent(value, () => GlobalKey()),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (!active) {
                          widget.change(value.isEmpty ? null : value);
                        } else {
                          reveal();
                        }
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 46),
                        alignment: Alignment.center,
                        margin: const EdgeInsets.only(right: 7),
                        child: AnimatedContainer(
                          key: ValueKey('filter-$value'),
                          duration: ctx.motion(170),
                          curve: Curves.easeOut,
                          padding: EdgeInsets.symmetric(
                            horizontal: value.isEmpty ? 14 : 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? ctx.c.primaryContainer
                                : ctx.c.surfaceContainer,
                            border: Border.all(
                              color: active
                                  ? ctx.c.primary.withValues(alpha: .48)
                                  : Colors.transparent,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (value.isNotEmpty) ...[
                                AgentMark(value, size: 19),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                value.isEmpty ? '全部' : agentName(value),
                                maxLines: 1,
                                style: ctx.t.labelMedium!.copyWith(
                                  fontSize: 13,
                                  letterSpacing: 0,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: active
                                      ? ctx.c.primary
                                      : ctx.c.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}
