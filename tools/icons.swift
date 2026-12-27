// G3 · 摇尾. Run swift tools/icons.swift from the project root on macOS.
// Use --check for a read-only comparison with every shipped asset.
import AppKit
import Foundation

let sky = 0xd2f3f1
let tailBlue = 0x134dc7
let blue = 0x3188fb
let ink = 0x062448
let spray = 0x207cef
let highlight = 0x77b9ff
let white = 0xfdfffc
let mint = 0x79e5d7
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ n: Int) -> CGColor {
  CGColor(
    srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
    blue: CGFloat(n & 255) / 255, alpha: 1)
}
func hex(_ n: Int) -> String { String(format: "%06x", n) }
func number(_ n: CGFloat) -> String { String(format: "%.8g", Double(n)) }

// One path model for the full-bleed app mark, adaptive layers, SVG and Flutter.
// Each row after the initial point describes a line (2) or a cubic (6).
typealias Coordinates = [[CGFloat]]
struct Layer {
  let rgb: Int
  let path: CGPath
  let pen: CGFloat
  init(_ rgb: Int, _ points: Coordinates, pen: CGFloat = 0) {
    self.rgb = rgb
    self.pen = pen
    let p = CGMutablePath()
    p.move(to: CGPoint(x: points[0][0], y: points[0][1]))
    for a in points.dropFirst() {
      if a.count == 2 {
        p.addLine(to: CGPoint(x: a[0], y: a[1]))
      } else {
        precondition(a.count == 6)
        p.addCurve(
          to: CGPoint(x: a[4], y: a[5]), control1: CGPoint(x: a[0], y: a[1]),
          control2: CGPoint(x: a[2], y: a[3]))
      }
    }
    if pen == 0 { p.closeSubpath() }
    path = p
  }
  init(eyeAt x: CGFloat) {
    rgb = ink
    pen = 0
    path = CGPath(
      roundedRect: CGRect(x: x, y: 52, width: 5.5, height: 9), cornerWidth: 2.75,
      cornerHeight: 2.75, transform: nil)
  }
  func draw(_ ctx: CGContext) {
    ctx.addPath(path)
    if pen == 0 {
      ctx.setFillColor(color(rgb))
      ctx.fillPath()
    } else {
      ctx.setStrokeColor(color(rgb))
      ctx.setLineWidth(pen)
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      ctx.strokePath()
    }
  }
  var svg: String {
    let style =
      pen == 0
      ? "fill=\"#\(hex(rgb))\""
      : "fill=\"none\" stroke=\"#\(hex(rgb))\" stroke-width=\"\(number(pen))\" stroke-linecap=\"round\" stroke-linejoin=\"round\""
    return "  <path \(style) d=\"\(path.data)\"/>"
  }
  var dart: String {
    let ops = path.commands.map { "        ..\($0.name)(\($0.args.joined(separator:", ")))" }
      .joined(separator: "\n")
    let stroke =
      pen == 0
      ? ""
      : """

              ..style = PaintingStyle.stroke
              ..strokeWidth = \(number(pen))
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
      """
    return """
          canvas.drawPath(
            Path()
      \(ops),
            Paint()..color = const Color(0xff\(hex(rgb)))\(stroke),
          );
      """
  }
  var android: String {
    let style =
      pen == 0
      ? "android:fillColor=\"#\(hex(rgb))\""
      : "android:strokeColor=\"#\(hex(rgb))\" android:strokeWidth=\"\(number(pen))\" android:strokeLineCap=\"round\" android:strokeLineJoin=\"round\""
    return "        <path \(style) android:pathData=\"\(path.data)\" />"
  }
}

extension CGPath {
  typealias Command = (op: String, name: String, args: [String])
  var commands: [Command] {
    var list = [Command]()
    applyWithBlock { ptr in
      let e = ptr.pointee
      let op: String
      let name: String
      let count: Int
      switch e.type {
      case .moveToPoint: (op, name, count) = ("M", "moveTo", 1)
      case .addLineToPoint: (op, name, count) = ("L", "lineTo", 1)
      case .addQuadCurveToPoint: (op, name, count) = ("Q", "quadraticBezierTo", 2)
      case .addCurveToPoint: (op, name, count) = ("C", "cubicTo", 3)
      case .closeSubpath: (op, name, count) = ("Z", "close", 0)
      @unknown default: fatalError("Unexpected path command")
      }
      list.append(
        (op, name, (0..<count).flatMap { [number(e.points[$0].x), number(e.points[$0].y)] }))
    }
    return list
  }
  var data: String { commands.map { $0.op + $0.args.joined(separator: " ") }.joined() }
  func outline(_ width: CGFloat) -> String {
    copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1).data
  }
}

let tail = [
  Layer(tailBlue, [[69, 69], [78, 44, 84, 35, 99, 34], [99, 50, 88, 62, 69, 69]]),
  Layer(
    tailBlue,
    [
      [82, 54], [69, 48, 61, 34, 65, 19], [79, 21, 85, 34, 84, 43], [88, 32, 100, 28, 109, 29],
      [108, 45, 100, 53, 82, 54],
    ]),
]
let forehead: Coordinates = [
  [-6, 65], [-2, 44, 15, 24, 39, 24], [68, 24, 82.65, 54.4, 82.65, 79],
]
let drops = [
  Layer(
    spray,
    [
      [34, 20], [31.3, 14.6, 28.6, 8.3, 22.3, 7.76], [17.26, 7.31, 15.73, 14.24, 19.87, 17.21],
      [22.39, 19.1, 28.87, 18.29, 34, 20],
    ]),
  Layer(
    spray,
    [
      [36.7, 20], [37.51, 14.87, 39.355, 10.1, 43.81, 10.1],
      [48.13, 10.1, 48.67, 15.509, 45.25, 17.309], [43.405, 18.38, 39.76, 18.83, 36.7, 20],
    ]),
]
let shine = Layer(highlight, [[13, 45], [15, 42.3, 18.8, 39.2, 23, 37]], pen: 3.4)
let eyes = [Layer(eyeAt: 18), Layer(eyeAt: 53)]
let smile = Layer(ink, [[32.6, 59], [34.4, 63.7, 41.7, 63.7, 43.7, 59]], pen: 2.85)
let foamLine: Coordinates = [
  [-2, 74], [24, 68, 43, 89.75, 73, 74.85], [87, 68, 98, 68, 110, 71],
]
let tideLine: Coordinates = [[-3, 79], [23, 73, 44, 96.5, 74, 80], [87, 73, 98, 73, 110, 77]]

func artwork(bleed: Bool = false) -> [Layer] {
  let side: Coordinates = bleed ? [[87, 110], [-40, 110], [-6, 65]] : [[83, 96], [0, 105]]
  let body = Layer(blue, forehead + side)
  func sea(_ rgb: Int, _ crest: Coordinates) -> Layer {
    let left: Coordinates = bleed ? [[-40, crest[0][1] + 8]] : []
    let bottom: Coordinates =
      bleed ? [[140, crest.last![5] + 8], [140, 140], [-40, 140]] : [[110, 105], [-4, 105]]
    return Layer(rgb, left + crest + bottom)
  }
  return tail + [body] + drops + [shine] + eyes + [
    smile, sea(white, foamLine), sea(mint, tideLine),
  ]
}
let shapes = artwork()

let checking = CommandLine.arguments.contains("--check")
let android = "app/android/app/src/main/res/"
let ios = "app/ios/Runner/Assets.xcassets/"
let docs = "docs/branding/"
var checked = 0
func save(_ name: String, _ data: Data) throws {
  let url = URL(fileURLWithPath: name)
  checked += 1
  if (try? Data(contentsOf: url)) == data { return }
  guard !checking else { fatalError("Rebuild \(name) with swift tools/icons.swift") }
  try FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try data.write(to: url, options: .atomic)
}
func save(_ name: String, _ s: String) throws { try save(name, Data((s + "\n").utf8)) }

func icon(_ path: String, _ size: Int, rounded: Bool) throws {
  let info: CGImageAlphaInfo = rounded ? .premultipliedLast : .noneSkipLast
  let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: srgb, bitmapInfo: info.rawValue)!
  ctx.scaleBy(x: CGFloat(size) / 100, y: CGFloat(size) / 100)
  ctx.translateBy(x: 0, y: 100)
  ctx.scaleBy(x: 1, y: -1)
  let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
  if rounded {
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 24, cornerHeight: 24, transform: nil))
    ctx.clip()
  }
  ctx.setFillColor(color(sky))
  ctx.fill(rect)
  for path in shapes { path.draw(ctx) }
  let img = NSBitmapImageRep(cgImage: ctx.makeImage()!)
  try save(path, img.representation(using: .png, properties: [:])!)
}

// iOS applies its system mask to an opaque square. The static launch artwork
// and pre-adaptive Android launchers use the rounded version.
let root = ios + "AppIcon.appiconset/"
let json =
  try JSONSerialization.jsonObject(
    with: Data(contentsOf: URL(fileURLWithPath: root + "Contents.json"))) as! [String: Any]
var dimensions: [String: Int] = [:]
for row in json["images"] as! [[String: String]] {
  dimensions[row["filename"]!] = Int(
    Double(row["size"]!.split(separator: "x")[0])! * Double(row["scale"]!.dropLast())!)
}
for (file, n) in dimensions { try icon(root + file, n, rounded: false) }
for (suffix, n) in [("", 64), ("@2x", 128), ("@3x", 192)] {
  try icon(ios + "LaunchImage.imageset/LaunchImage" + suffix + ".png", n, rounded: true)
}
for (name, n) in ["mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192] {
  try icon(android + "mipmap-" + name + "/ic_launcher.png", n, rounded: true)
}

// Android masks the central 72dp of its 108dp adaptive canvas. Keep the
// eyes, smile and spray inside the safe circle. Tail and sea reach the edge.
func vector(_ layers: [String]) -> String {
  """
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
      android:width="108dp" android:height="108dp"
      android:viewportWidth="170" android:viewportHeight="170">
      <group android:translateX="35" android:translateY="37">
  \(layers.joined(separator:"\n"))
      </group>
  </vector>
  """
}
try save(
  android + "drawable/tide_background.xml",
  vector([
    "        <path android:fillColor=\"#\(hex(sky))\" android:pathData=\"M-40 -40H140V140H-40Z\" />"
  ]))
try save(android + "drawable/tide_foreground.xml", vector(artwork(bleed: true).map(\.android)))

// Themed icons use the alpha channel only. Carve out the eyes, grin and
// highlight. Leave a channel between the whale and the lower wave.
func mask(_ d: String) -> String {
  "        <path android:fillColor=\"#ffffff\" android:fillType=\"evenOdd\" android:pathData=\"\(d)\" />"
}
let monoBody = Layer(
  white,
  [
    [-7.5, 73.5], [-4, 44, 15, 24, 39, 24], [65.3, 24, 80, 49, 82, 71],
    [78.8, 72, 75.7, 73.5, 73, 74.85], [43, 89.75, 24, 68, -2, 74], [-7.5, 75],
  ])
let features =
  eyes.map { $0.path.data }.joined() + smile.path.outline(3.6) + shine.path.outline(3.4)
let monoTail = Layer(
  white,
  [
    [67, 31], [65.25, 27, 64.5, 23.4, 65, 19], [79, 21, 85, 34, 84, 43],
    [88, 32, 100, 28, 109, 29], [108, 42, 102, 50, 94, 52], [90, 56, 86.3, 59, 83.8, 60],
    [81, 49, 76, 39.5, 67, 31],
  ])
let monoTide = Layer(white, [[-40, 88]] + tideLine + [[140, 86], [140, 140], [-40, 140]])
try save(
  android + "drawable/tide_monochrome.xml",
  vector([
    mask(monoBody.path.data + features), mask(monoTail.path.data),
    mask(drops.map { $0.path.data }.joined()), mask(monoTide.path.data),
  ]))

for v in [26, 33] {
  let layer = v == 33 ? "\n    <monochrome android:drawable=\"@drawable/tide_monochrome\" />" : ""
  try save(
    android + "mipmap-anydpi-v\(v)/ic_launcher.xml",
    """
    <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
        <background android:drawable="@drawable/tide_background" />
        <foreground android:drawable="@drawable/tide_foreground" />\(layer)
    </adaptive-icon>
    """)
}

// Named layers keep the motion and the still mark on the same source curves.
let layers: [(String, Range<Int>)] = [
  ("tail", 0..<2), ("head", 2..<3), ("leftDrop", 3..<4), ("rightDrop", 4..<5),
  ("shine", 5..<6), ("eyes", 6..<8), ("grin", 8..<9), ("foam", 9..<10), ("tide", 10..<11),
]
precondition(layers.flatMap { Array($0.1) } == Array(shapes.indices))
let methods = layers.map { name, range in
  "  static void \(name)(Canvas canvas) {\n" + shapes[range].map(\.dart).joined(separator: "\n") + "\n  }"
}.joined(separator: "\n\n")

// Native drawing at first paint. No SVG parser or asynchronous image loading.
try save(
  "app/lib/tide_mark.g.dart",
  """
  // Generated by swift tools/icons.swift. Edit the original curves there.
  // dart format off
  part of 'coast.dart';

  class _Mark extends CustomPainter {
    const _Mark();

    @override
    void paint(Canvas canvas, Size size) {
      prepare(canvas, size);
  \(layers.map { "    \($0.0)(canvas);" }.joined(separator: "\n"))
    }

    static void prepare(Canvas canvas, Size size) {
      canvas.scale(size.width / 100, size.height / 100);
      const area = Rect.fromLTWH(0, 0, 100, 100);
      canvas.clipRRect(RRect.fromRectAndRadius(area, const Radius.circular(24)));
      canvas.drawRect(area, Paint()..color = const Color(0xff\(hex(sky))));
    }

  \(methods)

    @override
    bool shouldRepaint(_Mark old) => false;
  }
  """)

// The plugin list supplies its own background. Use the same silhouette
// without the sky, clipped like the in-app mark.
func svg(tile: Bool) -> String {
  let side = tile ? 512 : 36
  let view = tile ? 100 : 36
  let clip = tile ? "tide-g3-app" : "tide-g3-list"
  let transform = tile ? "" : " transform=\"translate(2 2) scale(.32)\""
  var out = [
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(side)\" height=\"\(side)\" viewBox=\"0 0 \(view) \(view)\">",
    "<title>潮信 · 摇尾</title>",
    "<defs><clipPath id=\"\(clip)\"><rect width=\"100\" height=\"100\" rx=\"24\"/></clipPath></defs>",
    "<g\(transform) clip-path=\"url(#\(clip))\">",
  ]
  if tile { out.append("  <rect width=\"100\" height=\"100\" fill=\"#\(hex(sky))\"/>") }
  out += shapes.map(\.svg)
  return (out + ["</g>", "</svg>"]).joined(separator: "\n")
}

let tile = svg(tile: true)
try icon(docs + "tide.png", 512, rounded: true)
try save(docs + "tide.svg", tile)
try save("plugin/icon.svg", svg(tile: false))

// The management pane displays the full product mark. The plugin list above
// supplies its own tile, so it receives a transparent standalone glyph.
let client = "plugin/client.js"
var code = try String(contentsOfFile: client, encoding: .utf8)
let prefix = "tide: 'data:image/svg+xml;base64,"
guard let start = code.range(of: prefix)?.upperBound, let end = code[start...].firstIndex(of: "'")
else {
  fatalError("Missing management pane icon")
}
code.replaceSubrange(start..<end, with: Data((tile + "\n").utf8).base64EncodedString())
try save(client, Data(code.utf8))
print("Tide mark: \(checked) assets \(checking ? "verified" : "synchronized").")
