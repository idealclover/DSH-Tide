import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'catalog.dart';
import 'together.dart';

/// Display names never select a file on the computer or a directory on the phone.
String safeFileName(String? value) {
  var name = (value ?? '')
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(
        RegExp(r'[\x00-\x1F\x7F<>:"|?*\u202A-\u202E\u2066-\u2069]'),
        '_',
      )
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty) return '附件';
  if (utf8.encode(name).length > 220) {
    final ext =
        RegExp(r'\.[A-Za-z0-9]{1,16}$').firstMatch(name)?.group(0) ?? '';
    name = '${String.fromCharCodes(name.runes.take(48))}…$ext';
  }
  return name;
}

/// Decimal units agree with Android Downloads and the signed update size.
String readableBytes(int size) => switch (size) {
  < 1000 => '$size B',
  < 1000000 => '${(size / 1000).toStringAsFixed(1)} KB',
  < 1000000000 => '${(size / 1000000).toStringAsFixed(2)} MB',
  _ => '${(size / 1000000000).toStringAsFixed(3)} GB',
};

/// Extract a computer path without opening it. Network links are handled
/// separately, and a workspace path is never read from the phone.
String? workspaceLink(String? href) {
  if (href == null || href.isEmpty || href.startsWith('//')) return null;
  final windows = RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(href);
  final uri = Uri.tryParse(href);
  if (uri == null || uri.hasAuthority && uri.host.isNotEmpty) return null;
  if (!windows && !{'', 'file', 'sandbox'}.contains(uri.scheme)) return null;
  try {
    var path = windows ? href.split('#').first : Uri.decodeComponent(uri.path);
    if (path == '/api/file') path = uri.queryParameters['path'] ?? '';
    if (path.isEmpty ||
        path.startsWith('//') ||
        path.startsWith(r'\\') ||
        path.contains('\x00') ||
        path.endsWith('/')) {
      return null;
    }
    if (!windows && !path.contains('/') && !path.contains('.')) return null;
    return path;
  } on FormatException {
    return null;
  }
}

class SessionFile {
  SessionFile.workspace(this.path, {this.description})
    : name = safeFileName(path),
      image = null,
      upload = null,
      sample = null;
  SessionFile.uploaded(int seq, int index, r.FileAttachment file)
    : name = safeFileName(file.name),
      upload = (seq: seq, index: index, ref: file),
      path = null,
      image = null,
      description = null,
      sample = null;
  SessionFile.picture(r.ImageAttachment ref)
    : image = ref,
      name = safeFileName(
        ref.name?.isNotEmpty == true
            ? ref.name
            : '图片.${switch (ref.mediaType) {
                'image/jpeg' => 'jpg',
                'image/gif' => 'gif',
                'image/webp' => 'webp',
                _ => 'png',
              }}',
      ),
      upload = null,
      path = null,
      description = null,
      sample = null;
  SessionFile.example(String title, Uint8List bytes)
    : sample = bytes,
      name = safeFileName(title),
      image = null,
      upload = null,
      description = null,
      path = null;

  final String name;
  final String? path, description;
  final r.ImageAttachment? image;
  final ({int seq, int index, r.FileAttachment ref})? upload;
  final Uint8List? sample;
  int? get size => sample?.length ?? image?.bytes ?? upload?.ref.bytes;
  String get ext =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';
  bool get picture =>
      image != null ||
      const {
        'png',
        'jpg',
        'jpeg',
        'webp',
        'gif',
        'bmp',
        'heic',
        'heif',
      }.contains(ext);
  bool get diagram => ext == 'mmd' || ext == 'mermaid';
  bool get text =>
      diagram ||
      const {
        'txt',
        'md',
        'markdown',
        'log',
        'csv',
        'xml',
        'yaml',
        'yml',
        'js',
        'ts',
        'dart',
        'kt',
        'swift',
        'css',
        'html',
        'json',
        'py',
        'rs',
        'c',
        'cpp',
        'sh',
        'toml',
        'go',
        'tsv',
        'java',
        'diff',
        'patch',
      }.contains(ext);
}

/// Recover only the exact, quoted relative names produced by the workspace
/// upload transport. Never interpret normal prose or an arbitrary path as a file.
({String text, List<SessionFile> files}) splitUploads(String input) {
  final ordinary = (text: input, files: const <SessionFile>[]);
  const marker = '工作区附件\n';
  final start = input.lastIndexOf(marker);
  if (start < 0 || start != 0 && !input.substring(0, start).endsWith('\n\n')) {
    return ordinary;
  }
  final files = <SessionFile>[];
  try {
    for (final row in input.substring(start + marker.length).split('\n')) {
      if (!row.startsWith('- "')) return ordinary;
      final path = jsonDecode(row.substring(2));
      if (path is! String ||
          !path.startsWith('./') ||
          path.length < 3 ||
          safeFileName(path) != path.substring(2)) {
        return ordinary;
      }
      files.add(SessionFile.workspace(path));
    }
  } on FormatException {
    return ordinary;
  }
  return (text: input.substring(0, start).trimRight(), files: files);
}

class PresentedFiles {
  const PresentedFiles(this.seq, this.files);
  final int seq;
  final List<SessionFile> files;
}

/// Delivery events are outside the SDK message fold. Keep them visible after
/// their answer even when all tool rows in that turn are collapsed.
int? timelineSequence(Object item) => switch (item) {
  r.ToolChatItem v => v.callSeq ?? v.seq,
  r.UserChatItem v => v.seq,
  r.AssistantChatItem v => v.seq,
  r.NoticeChatItem v => v.seq,
  PresentedFiles v => v.seq,
  _ => null,
};

List<Object> withDeliveries(
  List<Object> items,
  Iterable<r.SessionLogEvent> events,
) => mergeDeliveries(items, deliveriesFrom(events));

List<PresentedFiles> deliveriesFrom(Iterable<r.SessionLogEvent> events) {
  final groups = <PresentedFiles>[];
  for (final event in events) {
    final files = <SessionFile>[];
    if (event.type == 'deliverables/presented') {
      final raw = event.data['files'];
      if (raw is! List) continue;
      for (final entry in raw.whereType<Map>()) {
        final path = entry['path'];
        if (path is! String || path.trim().isEmpty || path.contains('\x00')) {
          continue;
        }
        files.add(
          SessionFile.workspace(
            path,
            description: entry['description'] is String
                ? entry['description']
                : null,
          ),
        );
      }
    } else if (event is r.AssistantMessageEvent) {
      files.addAll(
        event.message.parts.whereType<r.ImagePart>().map(
          (p) => SessionFile.picture(p.attachment),
        ),
      );
    }
    if (files.isNotEmpty) groups.add(PresentedFiles(event.seq, files));
  }
  return groups;
}

List<Object> mergeDeliveries(List<Object> items, List<PresentedFiles> groups) {
  if (groups.isEmpty) return items;
  final output = <Object>[];
  var index = 0;
  for (final item in items) {
    final seq = timelineSequence(item);
    while (index < groups.length && (seq == null || groups[index].seq < seq)) {
      output.add(groups[index++]);
    }
    output.add(item);
  }
  return output..addAll(groups.skip(index));
}

typedef FileProgress = void Function(int completed, int? total);
typedef FileChunk = Future<void> Function(Uint8List data);

/// Request an uploaded file strictly by message coordinates. Each call is
/// backpressured by the preceding disk write, including on a slow relay.
Future<int> readUpload(
  Call call,
  String sessionId,
  SessionFile file,
  FileChunk write,
  FileProgress progress,
  bool Function() canceled,
) async {
  final upload = file.upload!;
  final id = upload.ref.attachmentId;
  if (id == null || id.isEmpty) throw const Issue('这条消息缺少文件引用，请在电脑上查看原文件。');
  var offset = 0;
  int? total = file.size;
  String? token;
  Future<Object?> request({bool stop = false}) =>
      call('tideMobile/attachment', {
        'request': {
          'sessionId': sessionId,
          'seq': upload.seq,
          'index': upload.index,
          'attachmentId': id,
          'offset': offset,
          'token': ?token,
          if (stop) 'cancel': true,
        },
      });
  try {
    while (!canceled()) {
      final reply = await request();
      if (reply is! Map) throw const Issue('电脑没有返回可用的文件。');
      if (reply['error'] != null) {
        throw Issue(switch (reply['error']) {
          'denied' => '当前设备无权读取这条会话的附件。',
          'expired' => '下载已超时，请重试。',
          'changed' => '文件校验失败，请重新下载。',
          'busy' => '电脑正在传输其他文件，请稍后重试。',
          'unavailable' => '请检查电脑上的 DSH 附件服务。',
          _ => '电脑上找不到这个附件，可能已被删除。',
        });
      }
      final data = reply['data'], count = reply['total'], eof = reply['eof'];
      if (reply['offset'] != offset ||
          count is! int ||
          count < 0 ||
          (total != null && total != count) ||
          data is! String ||
          data.length > 360000 ||
          eof is! bool) {
        throw const Issue('下载数据不完整，请重试。');
      }
      total = count;
      if (!eof) {
        final next = reply['token'];
        if (next is! String || next.isEmpty || token != null && next != token) {
          throw const Issue('电脑返回的下载凭据无效。');
        }
        token = next;
      }
      if (canceled()) break;
      final bytes = base64Decode(data);
      if ((bytes.isEmpty && !eof) || offset + bytes.length > total) {
        throw const Issue('文件长度发生变化，请重新下载。');
      }
      if (bytes.isNotEmpty) await write(bytes);
      offset += bytes.length;
      progress(offset, total);
      if (eof) {
        if (offset != total) throw const Issue('下载未完成，请重试。');
        token = null;
        return offset;
      }
    }
    throw const Issue('已取消下载。');
  } catch (e) {
    if (unavailableExtension(e)) {
      throw const Issue('请更新电脑上的潮信插件，重启 DSH 后在管理页允许读取附件。');
    }
    rethrow;
  } finally {
    if (token != null) {
      unawaited(request(stop: true).then<void>((_) {}, onError: (Object _) {}));
    }
  }
}

class FileTransfer {
  FileTransfer(this.client, this.sessionId, this.source);
  final r.DshClient? client;
  final String sessionId;
  final SessionFile source;
  bool canceled = false;
  void check() {
    if (canceled) throw const Issue('已取消下载。');
  }

  Future<int> stream(
    FileChunk write,
    FileProgress progress, {
    r.DshFileStat? initialStat,
  }) async {
    check();
    if (source.sample case final sample?) {
      await write(sample);
      return sample.length;
    }
    final c = client;
    if (c == null) throw const Issue('请连接电脑后再打开此文件。');
    if (source.image case final image?) {
      final result = await c.attachment(sessionId, image);
      check();
      if (result.attachment.attachmentId != image.attachmentId ||
          result.bytes.isEmpty ||
          image.bytes != null && result.bytes.length != image.bytes) {
        throw const Issue('图片不完整，请重新下载。');
      }
      await write(result.bytes);
      return result.bytes.length;
    }
    if (source.upload != null) {
      return readUpload(
        (method, args) => c.rpc.call(method, args, const Duration(seconds: 40)),
        sessionId,
        source,
        write,
        progress,
        () => canceled,
      );
    }
    int? expected;
    final count = await c.readFile(
      sessionId,
      source.path!,
      initialStat: initialStat,
      onChunk: (data) async {
        check();
        await write(data);
      },
      onProgress: (done, total) {
        check();
        expected ??= total;
        progress(done, total);
      },
    );
    if (expected != null && count != expected) {
      throw const Issue('电脑上的文件已发生变化，请重试。');
    }
    return count;
  }

  /// Keep incomplete files separate from reusable copies and public exports.
  Future<File> fetch(
    Directory root,
    FileProgress progress, {
    r.DshFileStat? initialStat,
    Future<bool> Function(File destination)? restore,
    void Function()? onDownload,
  }) async {
    check();
    await root.create(recursive: true);
    final folder = await root.createTemp('read-');
    try {
      final file = File('${folder.path}/${source.name}');
      if (restore != null) {
        final restored = await restore(file);
        check();
        final size = initialStat?.bytes ?? source.size;
        if (restored &&
            await file.exists() &&
            (size == null || await file.length() == size)) {
          return file;
        }
      }
      check();
      onDownload?.call();
      final out = await file.open(mode: FileMode.write);
      late int count;
      try {
        count = await stream(
          (bytes) async {
            check();
            await out.writeFrom(bytes);
          },
          progress,
          initialStat: initialStat,
        );
      } finally {
        await out.close();
      }
      check();
      if (count != await file.length() ||
          (initialStat?.bytes != null && initialStat!.bytes != count)) {
        throw const Issue('保存不完整，请重试。');
      }
      return file;
    } catch (_) {
      await discard(folder);
      rethrow;
    }
  }

  static Future<void> discard(Directory dir) async {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      /* OS already evicted it. */
    }
  }
}
