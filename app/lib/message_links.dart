import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;

import 'device.dart';
import 'files.dart';
import 'style.dart';

/// Only a literal web address can leave the app. Do not resolve DNS, probe
/// the destination or delegate arbitrary URI schemes from a conversation.
Uri? webAddress(String raw) {
  if (_invalid.hasMatch(raw)) return null;
  final url = raw.startsWith('//')
      ? 'https:$raw'
      : raw.toLowerCase().startsWith('www.')
      ? 'https://$raw'
      : raw;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      _invalidHost.hasMatch(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.port > 65535 ||
      uri.port == 0) {
    return null;
  }
  return uri;
}

final _invalid = RegExp(r'[\x00-\x1f\x7f\\\u202a-\u202e\u2066-\u2069]');
final _invalidHost = RegExp(
  r'\s|%(?:00|09|0a|0d|20|23|2f|3a|3f|40|5c)',
  caseSensitive: false,
);
final _numericHost = RegExp(
  r'^(?:0x[0-9a-f]+|\d+)(?:\.(?:0x[0-9a-f]+|\d+)){0,3}$',
);

/// Loopback and wildcard addresses refer to the device opening the link.
/// Private LAN addresses, in contrast, may be reachable from the phone.
bool computerOnlyHost(String host) {
  final name = host.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
  if (name == 'localhost' ||
      name.endsWith('.localhost') ||
      name == 'localhost.localdomain' ||
      name == 'ip6-localhost') {
    return true;
  }
  if (name.contains(':')) {
    final ip = InternetAddress.tryParse(name.split('%').first);
    if (ip == null) return false;
    if (ip.isLoopback) return true;
    final bytes = ip.rawAddress;
    if (bytes.every((b) => b == 0)) return true;
    // IPv4-mapped IPv6, for example [::ffff:127.0.0.1].
    return bytes.length == 16 &&
        bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 255 &&
        bytes[11] == 255 &&
        (bytes[12] == 127 || bytes.skip(12).every((b) => b == 0));
  }
  // Browser IPv4 syntax also accepts e.g. 127.1, 0177.0.0.1 and 0x7f000001.
  if (!_numericHost.hasMatch(name)) return false;
  final labels = name.split('.');
  final first = labels.first;
  final n = first.startsWith('0x')
      ? int.tryParse(first.substring(2), radix: 16)
      : int.tryParse(first, radix: first.startsWith('0') ? 8 : 10);
  return n != null &&
      ((labels.length == 1 ? n >> 24 : n) == 127 ||
          (n == 0 &&
              labels.skip(1).every((label) => int.tryParse(label) == 0)));
}

Future<void> followContentLink(
  BuildContext context,
  String? href, {
  void Function(String path)? openFile,
}) async {
  final raw = href?.trim();
  if (raw == null || raw.isEmpty) return;
  final uri = webAddress(raw);
  final String title, detail;
  if (uri == null) {
    final path = workspaceLink(raw);
    if (path != null && openFile != null) {
      openFile(path);
      return;
    }
    title = '无法直接打开';
    detail = path == null ? '手机只会直接打开 HTTP 和 HTTPS 网页。' : '这是电脑上的文件路径。';
  } else if (computerOnlyHost(uri.host)) {
    title = '电脑本机地址';
    detail = '${uri.authority}\n\n请复制链接，在电脑浏览器中打开。';
  } else {
    try {
      if (await openExternal(uri)) return;
    } on Exception {
      // The OS can reject the request or have no available browser.
    }
    if (!context.mounted) return;
    title = '未能打开链接';
    detail = '可以复制链接，在浏览器里手动打开。';
  }
  if (!await ask(context, title, detail, '复制链接')) return;
  try {
    await Clipboard.setData(ClipboardData(text: raw));
    if (context.mounted) context.tell('链接已复制');
  } on Exception {
    if (context.mounted) context.tell('未能复制链接，请重试。');
  }
}

// GFM misses bare localhost and IPv6, and may include trailing Chinese
// punctuation. Keep the original text untouched for cross-paragraph copy.
const _webPattern =
    r'''(?<![\w@./<\[\x60])(?:https?://|www\.)(?:\[[0-9a-f:.]+\]|[^\s<>\[\]\x60"'，。！？、；：“”‘’（）【】《》])+''';
final _plainWeb = RegExp(_webPattern, caseSensitive: false);

String _destination(Match match) {
  final text = match[0]!;
  var end = text.length;
  var extra = ')'.allMatches(text).length - '('.allMatches(text).length;
  while (end > 0) {
    final last = text[end - 1];
    if (last == ')' && extra > 0) {
      extra--;
    } else if (!'.,;:!?*~'.contains(last)) {
      break;
    }
    end--;
  }
  return text.substring(0, end);
}

final contentLinkSyntaxes = <md.InlineSyntax>[_WebSyntax()];

class _WebSyntax extends md.InlineSyntax {
  _WebSyntax() : super(_webPattern, caseSensitive: false);

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final text = _destination(match);
    parser
      ..addNode(md.Element.text('a', text)..attributes['href'] = text)
      ..consume(text.length);
    return false;
  }
}

/// Preserve literal user text, including Markdown and whitespace.
class MessageText extends StatefulWidget {
  const MessageText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<MessageText> {
  final _links = <(int, String, TapGestureRecognizer)>[];

  void _parse() {
    _clear();
    for (final match in _plainWeb.allMatches(widget.text)) {
      final url = _destination(match);
      _links.add((
        match.start,
        url,
        TapGestureRecognizer()..onTap = () => followContentLink(context, url),
      ));
    }
  }

  void _clear() {
    for (final link in _links) {
      link.$3.dispose();
    }
    _links.clear();
  }

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(MessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) _parse();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_links.isEmpty) return Text(widget.text, style: widget.style);
    final spans = <TextSpan>[];
    var start = 0;
    for (final (index, url, tap) in _links) {
      spans.add(TextSpan(text: widget.text.substring(start, index)));
      spans.add(
        TextSpan(
          text: url,
          style: const TextStyle(decoration: TextDecoration.underline),
          recognizer: tap,
        ),
      );
      start = index + url.length;
    }
    spans.add(TextSpan(text: widget.text.substring(start)));
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}
