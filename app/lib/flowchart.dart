import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:mermaid_flowchart/mermaid_flowchart.dart';

import 'flowchart_view.dart';
import 'style.dart';

/// A partial answer normally stays plain text. Freeze Markdown through the last
/// closed diagram, so later token deltas only rebuild the uncommitted text.
final _fenceLine = RegExp(r'^ {0,3}(`{3,}|~{3,})([^\r\n]*)', multiLine: true);
int diagramPrefix(String text) {
  if (!text.contains('```') && !text.contains('~~~')) return 0;
  String? marker;
  var diagram = false, end = 0;
  for (final line in _fenceLine.allMatches(text)) {
    final fence = line[1]!;
    if (marker == null) {
      marker = fence;
      diagram = _DiagramFence._opening.hasMatch(line[0]!);
    } else if (fence.startsWith(marker) && line[2]!.trim().isEmpty) {
      if (diagram) end = line.end;
      marker = null;
    }
  }
  return end;
}

/// Reuse Markdown's fence parser (indentation, block quotes, language metadata,
/// four-backtick escapes). Leave ordinary pre/code nodes entirely unchanged.
class _DiagramFence extends md.FencedCodeBlockSyntax {
  const _DiagramFence();

  static final _opening = RegExp(
    r'^ {0,3}(?:`{3,}|~{3,})[ \t]*(mermaid|mmd|flowchart)(?:[ \t]|$)',
    caseSensitive: false,
  );

  @override
  bool canParse(md.BlockParser parser) =>
      _opening.hasMatch(parser.current.content) && super.canParse(parser);

  @override
  md.Node parse(md.BlockParser parser) {
    final pre = super.parse(parser) as md.Element;
    final code = pre.children!.single as md.Element;
    final bare =
        code.attributes['class']?.toLowerCase() == 'language-flowchart';
    final raw = code.textContent;
    final source = raw.endsWith('\n') ? raw.substring(0, raw.length - 1) : raw;
    final declared = FlowchartParser.isFlowchart(source);
    if (!bare && !declared) return pre;
    final attributes = {'source': source};
    if (bare && !declared) {
      final meta = pre.attributes['data-metadata']?.trim().toUpperCase();
      attributes['header'] = const {'TD', 'TB', 'BT', 'LR', 'RL'}.contains(meta)
          ? 'flowchart $meta\n'
          : 'flowchart ';
    }
    return md.Element.empty('tide-flow', attributes);
  }
}

class _DiagramBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) => FlowchartBlock(
    element.attributes['source']!,
    header: element.attributes['header'] ?? '',
  );
}

const flowchartFences = [_DiagramFence()];
final flowchartBuilders = <String, MarkdownElementBuilder>{
  'tide-flow': _DiagramBuilder(),
};

const _config = FlowLayoutConfig(
  nodeMinWidth: 70,
  nodeMinHeight: 36,
  nodePaddingX: 10,
  nodePaddingY: 7,
  rankSeparation: 26,
  nodeSeparation: 18,
  edgeNodeSeparation: 10,
  clusterPadding: 14,
  trackMargin: 12,
  trackSeparation: 9,
  labelPaddingX: 5,
  labelPaddingY: 2,
  diagramPadding: 9,
);

/// Balance narrow CJK labels visually without changing the parsed label or
/// clipboard. Explicit breaks and mixed-language labels are left as authored.
class _MobileLabels extends FlowchartTextStyles {
  _MobileLabels(FlowchartTextStyles base)
    : super(
        node: base.node,
        edgeLabel: base.edgeLabel,
        clusterTitle: base.clusterTitle,
        nodeWrapWidth: base.nodeWrapWidth,
        edgeLabelWrapWidth: base.edgeLabelWrapWidth,
      );
  static final _twoLines = RegExp(r'^[\u3400-\u9fff]{7,12}[？?]?$');

  @override
  TextPainter layout(String text, FlowTextRole role, {TextStyle? overrides}) {
    if (role == FlowTextRole.node &&
        _twoLines.hasMatch(text) &&
        text.length <= 12) {
      final cut = (text.length + 1) ~/ 2;
      text = text.replaceRange(cut, cut, '\n');
    }
    return super.layout(text, role, overrides: overrides);
  }
}

/// Resolve labels against the actual fill. A common pasted diagram sets only
/// a pale background, which would otherwise inherit white text in dark mode.
class _TideChart extends Flowchart {
  _TideChart(Flowchart base, BuildContext ctx)
    : surface = ctx.c.surface,
      text = ctx.c.onSurface,
      decision = FlowStyle(fill: ctx.honey, stroke: ctx.amber),
      super(
        direction: base.direction,
        nodes: base.nodes,
        edges: base.edges,
        subgraphs: base.subgraphs,
        classDefs: base.classDefs,
      );

  final Color surface, text;
  final FlowStyle decision;

  FlowStyle _legible(FlowStyle style) {
    final background = Color.alphaBlend(style.fill ?? surface, surface);
    final ink = Color.alphaBlend(style.color ?? text, background);
    final a = background.computeLuminance(), b = ink.computeLuminance();
    if ((math.max(a, b) + .05) / (math.min(a, b) + .05) >= 4.5) return style;
    return style.merge(
      FlowStyle(color: a > .179 ? Colors.black : Colors.white),
    );
  }

  @override
  FlowStyle nodeStyle(FlowNode node) {
    final style = super.nodeStyle(node);
    return _legible(
      node.shape == FlowNodeShape.rhombus ? decision.merge(style) : style,
    );
  }

  @override
  FlowStyle subgraphStyle(FlowSubgraph group) =>
      _legible(super.subgraphStyle(group));
}

/// Never fetch assets, follow links or eval Mermaid directives. Bound work
/// before expanding grouped edges and before starting the layered layout.
class _Drawing {
  _Drawing(this.chart, this.layout, this.styles);
  final Flowchart chart;
  final FlowchartLayout layout;
  final FlowchartTextStyles styles;

  static final _dangling = RegExp(
    r'(?:--+>|==+>|-\.+->)\s*(?:\|[^|\n]*\|)?\s*;?\s*$',
  );
  static _Drawing? create(String source, FlowchartTextStyles styles) {
    if (source.length > 16384 ||
        '&'.allMatches(source).length > 96 ||
        _dangling.hasMatch(source.trimRight())) {
      return null;
    }
    final syntax = source.replaceAll(RegExp(r'"[^"]*"|%%[^\n]*'), '');
    for (final pair in ['[]', '{}', '()']) {
      if (pair[0].allMatches(syntax).length >
          pair[1].allMatches(syntax).length) {
        return null;
      }
    }
    try {
      final chart = const FlowchartParser().parse(source);
      if (chart == null ||
          chart.nodes.length > 100 ||
          chart.edges.length > 160 ||
          chart.subgraphs.length > 24 ||
          chart.edges.any((e) => e.length > 12) ||
          chart.nodes.values.any((n) => n.label.length > 512)) {
        return null;
      }

      // Invalid nesting and excessive style values must not reach the painter.
      for (final group in chart.subgraphs.values) {
        final seen = <String>{};
        for (
          FlowSubgraph? g = group;
          g != null;
          g = chart.subgraphs[g.parent]
        ) {
          if (!seen.add(g.id)) return null;
        }
      }
      for (final style in [
        ...chart.nodes.values.map((n) => n.style),
        ...chart.subgraphs.values.map((s) => s.style),
        ...chart.classDefs.values,
        ...chart.edges.map((e) => e.style),
      ]) {
        final stroke = style.strokeWidth ?? 1;
        if (!stroke.isFinite ||
            stroke < 0 ||
            stroke > 12 ||
            (style.dashArray?.any((d) => !d.isFinite) ?? false)) {
          return null;
        }
      }
      final layout = FlowchartLayout.compute(
        chart,
        styles.measure,
        config: _config,
      );
      if (layout.size.isEmpty ||
          !layout.size.isFinite ||
          layout.size.longestSide > 16000 ||
          layout.edges.length != chart.edges.length) {
        return null;
      }
      return _Drawing(chart, layout, styles);
    } on Object {
      // An incomplete reply or unsupported drawing must leave the source usable.
      return null;
    }
  }

  late final String description = _describe();
  String _describe() {
    String label(String id) =>
        chart.nodes[id]?.label ?? chart.subgraphs[id]?.title ?? id;
    return [
      '流程图，共 ${chart.nodes.length} 个节点',
      if (chart.edges.isEmpty) ...chart.nodes.values.map((node) => node.label),
      for (final edge in chart.edges)
        if (edge.line != FlowLineStyle.invisible)
          [label(edge.from), ?edge.label, label(edge.to)].join('，'),
    ].join('。');
  }

  late final _artwork = Builder(builder: _paint);
  Widget canvas(BuildContext _) => _artwork;
  Widget _paint(BuildContext ctx) {
    final colors = ctx.c;
    return RepaintBoundary(
      child: CustomPaint(
        size: layout.size,
        painter: FlowchartPainter(
          chart: _TideChart(chart, ctx),
          layout: layout,
          styles: styles,
          config: _config,
          palette: FlowchartPalette(
            background: Colors.transparent,
            nodeFill: colors.surface,
            nodeStroke: colors.primary,
            edge: Color.lerp(colors.primary, colors.onSurfaceVariant, .55)!,
            text: colors.onSurface,
            labelBackground: colors.primaryContainer,
            clusterFills: [
              colors.primaryContainer.withValues(alpha: .42),
              ctx.honey,
            ],
            clusterStrokes: [colors.primary.withValues(alpha: .6), ctx.amber],
          ),
        ),
      ),
    );
  }
}

/// One parsed layout per visible source and type scale. Rebuilding the chat
/// on a receipt or streaming event does not parse all previous diagrams again.
class FlowchartBlock extends StatefulWidget {
  const FlowchartBlock(this.source, {super.key, this.header = ''});
  final String source, header;

  @override
  State<FlowchartBlock> createState() => _FlowchartBlockState();
}

class _FlowchartBlockState extends State<FlowchartBlock> {
  final _pan = ScrollController();
  _Drawing? drawing;

  @override
  void dispose() {
    _pan.dispose();
    super.dispose();
  }

  FlowchartTextStyles? styles;

  @override
  void didUpdateWidget(FlowchartBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source ||
        widget.header != oldWidget.header) {
      styles = null;
    }
  }

  void _open({bool source = false}) {
    final art = drawing;
    final code = widget.source;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (ctx) => FlowchartView(
          source: code,
          showSource: source || art == null,
          size: art?.layout.size,
          entry: art?.layout.nodeRects.values.firstOrNull?.center,
          canvas: art?.canvas,
          description: art?.description,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final family = context.t.bodyMedium!;
    final typography = _MobileLabels(
      FlowchartTextStyles.from(
        family,
        nodeFontSize: 15 * scale,
        labelFontSize: 13 * scale,
        nodeWrapWidth: 97 * scale,
        edgeLabelWrapWidth: 104 * scale,
      ),
    );
    if (styles != typography) {
      styles = typography;
      drawing = _Drawing.create(widget.header + widget.source, typography);
    }
    final art = drawing;
    return SelectionContainer.disabled(
      child: Material(
        color: context.c.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 14, right: 3),
              child: Row(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 17,
                    color: context.c.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      art == null ? '流程图源码' : '流程图',
                      style: context.t.labelLarge?.copyWith(
                        color: context.c.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (art != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () => _open(source: true),
                      child: const Text('源码'),
                    ),
                  CopyDiagramButton(widget.source),
                  IconButton(
                    tooltip: art == null ? '查看完整源码' : '全屏查看流程图',
                    onPressed: _open,
                    icon: const Icon(
                      CupertinoIcons.arrow_up_left_arrow_down_right,
                      size: 17,
                    ),
                  ),
                ],
              ),
            ),
            if (art != null)
              InkWell(
                onTap: _open,
                child: Semantics(
                  image: true,
                  label: art.description,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 9),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final size = art.layout.size;
                        // Horizontal diagrams scroll independently. Vertical
                        // drags always stay with the chat or document.
                        final scale = math.min(
                          (box.maxWidth / size.width).clamp(.72, 1.0),
                          1080 / size.height,
                        );
                        final scaled = SizedBox.fromSize(
                          size: size * scale,
                          child: FittedBox(child: art.canvas(ctx)),
                        );
                        if (size.width * scale <= box.maxWidth + .1) {
                          return Center(child: scaled);
                        }
                        return Scrollbar(
                          controller: _pan,
                          thumbVisibility: true,
                          thickness: 3,
                          child: SingleChildScrollView(
                            controller: _pan,
                            scrollDirection: Axis.horizontal,
                            primary: false,
                            padding: const EdgeInsets.only(bottom: 5),
                            reverse:
                                art.chart.direction == FlowDirection.rightLeft,
                            child: scaled,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              )
            else
              InkWell(
                onTap: _open,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.source,
                      maxLines: 7,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
