import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'files.dart';
import 'together.dart';

// Keep the closure separate from sendWithFiles' live transport and timers.
Future<String> _encodePhoto(Uint8List data) =>
    Isolate.run(() => base64Encode(data));

/// A private, file-backed draft. Nothing is transferred until Send.
class DraftFile {
  const DraftFile(this.file, this.name, this.length, this.mediaType);
  final File file;
  final String name;
  final int length;
  final String? mediaType;
  bool get inlinePhoto => mediaType != null && length <= 20 * 1024 * 1024;

  static Future<DraftFile> inspect(File copy, String title) async {
    final handle = await copy.open();
    try {
      final head = await handle.read(12);
      final size = await handle.length();
      bool matches(List<int> bytes, [int start = 0]) =>
          head.length >= start + bytes.length &&
          bytes.asMap().entries.every(
            (entry) => head[entry.key + start] == entry.value,
          );
      final type = matches([0xff, 0xd8, 0xff])
          ? 'image/jpeg'
          : matches([137, 80, 78, 71, 13, 10, 26, 10])
          ? 'image/png'
          : matches([71, 73, 70, 56])
          ? 'image/gif'
          : matches([82, 73, 70, 70]) && matches([87, 69, 66, 80], 8)
          ? 'image/webp'
          : null;
      return DraftFile(copy, safeFileName(title), size, type);
    } finally {
      await handle.close();
    }
  }

  Future<void> release() async {
    // Native pickers and photos are copied to their own disposable subfolders.
    if (file.parent.parent.path.endsWith('/tide-files') &&
        file.parent.path.split('/').last.startsWith('draft-')) {
      await FileTransfer.discard(file.parent);
    }
  }

  Future<Uint8List> bytes() async {
    try {
      final data = await file.readAsBytes();
      if (data.length == length) return data;
    } on FileSystemException {
      throw Issue('无法读取「$name」，请移除后重新选择。');
    }
    throw Issue('「$name」内容已变化，请重新选择。');
  }
}

/// Bound inline images before loading a single file. Include escaped text,
/// space for the RPC envelope and per-file metadata. Remote is authoritative.
class PhotoBudget {
  const PhotoBudget(this.images, this.bytes, this.limit, this.canStage);
  final int images, bytes, limit;
  final bool canStage;
  bool get overLimit => images > 0 && bytes > limit;
  // Base64, JSON, and transport buffers may coexist in memory.
  bool get needsChoice => overLimit || images > 1 && bytes > 32 * 1024 * 1024;

  static PhotoBudget estimate(
    r.DshClient? client,
    String text,
    List<DraftFile> files, {
    int? limit,
  }) {
    final tunnel = client?.remoteCarrier;
    final ceiling =
        limit ??
        (tunnel?.session?.supportsTransfer == false
            ? r.directRemoteCallBytes
            : r.maxRemoteTransferBytes);
    int bytes = 4096, images = 0;
    bool canStage = true;
    for (final file in files) {
      bytes += 256 + utf8.encode(jsonEncode(file.name)).length;
      if (!file.inlinePhoto) continue;
      images++;
      final encoded = ((file.length + 2) ~/ 3) * 4;
      bytes += encoded;
      if (tunnel != null &&
          !tunnel.supportsWorkspaceUpload &&
          !tunnel.canSendInlineFile({
            'agentId': '',
            'request': {'name': file.name, 'data': ''},
          }, encoded)) {
        canStage = false;
      }
    }
    if (images > 0) bytes += utf8.encode(jsonEncode(text)).length;
    return PhotoBudget(images, bytes, ceiling, canStage);
  }
}

class OutgoingDraft {
  const OutgoingDraft(this.text, this.files);
  final String text;
  final List<DraftFile> files;

  void release() {
    for (final file in files) {
      unawaited(file.release());
    }
  }
}

typedef UploadStatus = void Function(String? label);

/// Stage regular files in their target session. Only retry an image as a
/// document on an explicit pre-admission refusal from a text-only model.
Future<String> sendWithFiles(
  r.DshClient client,
  String id,
  String text,
  List<DraftFile> files, {
  required Future<void> Function() validate,
  required UploadStatus progress,
  r.PromptMode mode = r.PromptMode.queue,
  bool photosAsFiles = false,
}) async {
  final budget = PhotoBudget.estimate(client, text, files);
  if (!photosAsFiles && budget.overLimit) {
    throw const Issue('图片总量超过连接上限，请分批发送或改作文件。');
  }
  if (photosAsFiles && !budget.canStage) {
    throw const Issue('当前连接无法上传这些文件，请分批发送。');
  }
  final generation = client.mux.generation;
  void current() {
    if (!identical(client.mux.generation, generation) ||
        client.mux.state != r.DshConnectionState.connected) {
      throw const Issue('连接已变化，附件仍在草稿里，请重新发送。');
    }
  }

  final receipts = <String>[], paths = <String>[], photos = <r.PromptImage>[];
  final inline = <DraftFile>[];
  Future<void> stage(DraftFile f) async {
    current();
    try {
      final tunnel = client.remoteCarrier;
      if (tunnel != null &&
          (f.length > 30 * 1024 * 1024 ||
              !tunnel.canSendInlineFile({
                'agentId': id,
                'request': {'data': '', 'name': f.name},
              }, ((f.length + 2) ~/ 3) * 4))) {
        if (!tunnel.supportsWorkspaceUpload) {
          throw Issue('「${f.name}」超出此连接的附件上限，请切换到支持工作区上传的电脑。');
        }
        final source = await f.file.open();
        try {
          int percentage = -1;
          final saved = await tunnel.uploadWorkspaceChunks(
            id,
            name: f.name,
            totalBytes: f.length,
            read: (offset, length) {
              current();
              return source.read(length);
            },
            onProgress: (n) {
              final percent = n * 100 ~/ f.length;
              if (percent != percentage) {
                percentage = percent;
                progress('上传 $percent% · ${f.name}');
              }
            },
          );
          paths.add(saved.path);
        } finally {
          await source.close();
        }
        return;
      }
      final bytes = await f.bytes();
      current();
      final receipt = await client.tryStagePromptFile(id, bytes, name: f.name);
      if (receipt != null) {
        receipts.add(receipt.receiptId);
      } else {
        current();
        final saved = await client.uploadWorkspaceFile(id, bytes, name: f.name);
        paths.add(saved.path);
      }
    } on r.DshRemoteException catch (e) {
      if (e.code.contains('TOO_LARGE')) throw Issue('「${f.name}」超过当前连接的上传限制。');
      throw Issue('「${f.name}」上传失败，请检查电脑连接和可用空间。');
    }
  }

  Future<String> submit() async {
    current();
    await validate();
    current();
    progress('正在发送');
    return client.prompt(
      id,
      [
        if (text.isNotEmpty) text,
        if (paths.isNotEmpty)
          '工作区附件\n${paths.map((path) => '- ${jsonEncode(path)}').join('\n')}',
      ].join('\n\n'),
      images: photos,
      fileReceiptIds: receipts,
      mode: mode,
    );
  }

  for (final (i, f) in files.indexed) {
    current();
    progress('正在准备附件 ${i + 1}/${files.length}');
    if (!photosAsFiles && f.inlinePhoto) {
      final encoded = await _encodePhoto(await f.bytes());
      photos.add(
        r.PromptImage(
          mediaType: f.mediaType!,
          base64Data: encoded,
          name: f.name,
        ),
      );
      inline.add(f);
    } else {
      await stage(f);
    }
  }
  try {
    return await submit();
  } on r.DshRemoteException catch (e) {
    if (inline.isEmpty ||
        e.details['reason'] != 'MODEL_DOES_NOT_SUPPORT_IMAGES' ||
        !client.supportsFileUpload) {
      rethrow;
    }
    progress('模型仅支持文字，正在转为文件');
    photos.clear();
    for (final file in inline) {
      await stage(file);
    }
    return await submit();
  }
}
