import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'attachment_cache.dart';
import 'device.dart';
import 'download_progress.dart';
import 'files.dart';
import 'reading_selection.dart';
import 'message_links.dart';
import 'flowchart.dart';
import 'style.dart';
import 'together.dart';

const _platform = MethodChannel('cn.idealclover.tide/files');

Future<Directory> _root() async =>
    Directory('${(await temporaryDirectory()).path}/tide-files');

Future<bool> maintainFileCache({bool clear = false}) async {
  try {
    return await AttachmentCache(
      await _root(),
    ).trim(startup: !clear, clear: clear);
  } catch (_) {
    return false;
  }
}

typedef OpenFile = void Function(SessionFile file, {bool save});

class FileCard extends StatelessWidget {
  const FileCard(this.file, this.open, {super.key, this.sent = false});
  final SessionFile file;
  final OpenFile open;
  final bool sent;
  @override
  Widget build(BuildContext context) {
    final meta = [
      if (file.size case final n?) readableBytes(n),
      if (file.description?.trim().isNotEmpty == true) file.description!.trim(),
      if (file.description == null && file.size == null)
        file.ext.isEmpty ? '文件' : file.ext.toUpperCase(),
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: sent ? context.c.surface : context.c.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => open(file),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 0, 11),
                  child: Row(
                    children: [
                      Icon(
                        file.picture
                            ? CupertinoIcons.photo
                            : file.ext == 'pdf'
                            ? Icons.picture_as_pdf_outlined
                            : file.text
                            ? CupertinoIcons.doc_text
                            : CupertinoIcons.doc,
                        size: 24,
                        color: context.c.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.name,
                              style: context.t.titleMedium!.copyWith(
                                fontSize: 14.5,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (meta.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                meta,
                                style: context.t.bodySmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '下载 ${file.name}',
              icon: const Icon(CupertinoIcons.arrow_down_to_line, size: 20),
              color: context.c.primary,
              onPressed: () => open(file, save: true),
            ),
          ],
        ),
      ),
    );
  }
}

class FileViewer extends StatefulWidget {
  const FileViewer({
    super.key,
    required this.client,
    required this.sessionId,
    required this.file,
    this.scope,
    this.save = false,
  });
  final r.DshClient? client;
  final String? scope;
  final String sessionId;
  final SessionFile file;
  final bool save;
  @override
  State<FileViewer> createState() => _FileViewerState();
}

class _FileViewerState extends State<FileViewer> {
  FileTransfer? job;
  AttachmentCopy? copy;
  File? get local => copy?.file;
  Timer? reveal;
  bool showActivity = false, fetching = false;
  int received = 0;
  int? total;
  String? text, failure, feedback;
  bool nativeBusy = false, handedOff = false;
  SessionFile get file => widget.file;

  @override
  void initState() {
    super.initState();
    total = file.size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    final work = FileTransfer(widget.client, widget.sessionId, file);
    job = work;
    setState(() {
      failure = null;
      received = 0;
      total = file.size;
      showActivity = fetching = false;
    });
    reveal = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() => showActivity = true);
    });
    AttachmentCopy? result;
    try {
      final target = await _root();
      result = await AttachmentCache(target).open(
        work,
        scope: widget.scope,
        restore: Platform.isAndroid ? _restore : null,
        onDownload: () {
          if (mounted) setState(() => fetching = true);
        },
        progress: (count, size) {
          if (mounted) {
            setState(() {
              received = count;
              total = size ?? total;
            });
          }
        },
      );
      final bytes = await result.file.length();
      if (file.text && bytes <= 512 * 1024) {
        try {
          text = await result.file.readAsString(encoding: utf8);
        } on FormatException {
          text = null;
        }
      }
      if (!mounted || work.canceled) return;
      setState(() {
        copy = result;
        total = bytes;
      });
      reveal?.cancel();
      if (widget.save || !inline) await native(widget.save);
    } catch (e) {
      if (mounted && !work.canceled) {
        setState(() => failure = _transferError(e));
      }
    } finally {
      reveal?.cancel();
      if (result != null && copy == null) await result.release();
    }
  }

  Future<bool> _restore(String key, File target) async {
    try {
      return await _platform.invokeMethod<bool>('restoreDownload', {
            'key': key,
            'path': target.path,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  bool get pdf => Platform.isAndroid && file.ext == 'pdf';
  bool get inline => file.picture || text != null || pdf;
  String _transferError(Object error) {
    if (error is Issue) return error.message;
    if (error is FileSystemException) return '手机无法保存文件，请检查可用空间。';
    final code = error is r.DshRemoteException ? error.code : null;
    return switch (code) {
      'workspace-file/not-found' ||
      'session/attachment-invalid' => '原文件已移动或删除，请在电脑上确认。',
      'workspace-file/not-allowed' => '电脑不允许读取这个文件。',
      'workspace-file/changed' => '文件在传输时发生变化，请重新下载。',
      'workspace-file/too-large' => '文件超过电脑允许的读取大小。',
      'workspace-file/unsupported' => '当前连接未开放文件读取，请检查 DSH Remote。',
      _ => '没有收到完整的文件，请检查电脑连接后重试。',
    };
  }

  Future<void> native(bool save, {bool choose = false}) async {
    if (nativeBusy || local == null) return;
    setState(() {
      nativeBusy = true;
      feedback = null;
    });
    try {
      final args = {'path': local!.path, 'key': ?copy?.key};
      Map<String, dynamic>? exported;
      if (save && !choose && Platform.isAndroid) {
        exported = await _platform.invokeMapMethod<String, dynamic>(
          'download',
          args,
        );
        if (!mounted || job?.canceled == true) return;
      }
      // Older Android versions and the other platforms use their system picker.
      final ok =
          exported != null ||
          await _platform.invokeMethod<bool>(save ? 'save' : 'open', args) ==
              true;
      if (!save && ok && (Platform.isAndroid || harmony)) {
        handedOff = true;
      }
      if (!mounted) return;
      if (ok && save) {
        final message = exported == null
            ? '文件已保存'
            : '${exported['existing'] == true ? '文件已在' : '已保存到'} 下载/潮信/${exported['name']}';
        context.tell(message);
        if (widget.save && ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).pop();
        }
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => feedback = e.code == 'no_viewer'
            ? '没有可用的查看器，可以先保存文件。'
            : save
            ? (Platform.isAndroid
                  ? '未能保存，请检查空间或点右上角另存为。'
                  : '未能保存，请检查空间或换个位置重试。')
            : '无法直接打开，可以先保存文件。',
      );
    } finally {
      if (mounted) {
        setState(() => nativeBusy = false);
      } else {
        await copy?.release(external: handedOff);
      }
    }
  }

  @override
  void dispose() {
    job?.canceled = true;
    reveal?.cancel();
    final cached = local;
    if (cached != null) {
      if (file.picture) unawaited(FileImage(cached).evict());
      if (!nativeBusy) unawaited(copy?.release(external: handedOff));
    }
    super.dispose();
  }

  Widget preview(BuildContext ctx, File local) {
    if (file.picture) {
      return Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 6,
          child: Image.file(
            local,
            fit: BoxFit.contain,
            semanticLabel: file.name,
            errorBuilder: (_, _, _) => const Text('图片无法预览，可保存后查看。'),
          ),
        ),
      );
    }
    if (pdf) return _PdfPreview(local);
    if (text != null) {
      if (text!.isEmpty) return const Center(child: Text('空文件'));
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ReadingSelection(
          child: file.diagram
              ? FlowchartBlock(text!)
              : file.ext == 'md' || file.ext == 'markdown'
              ? MarkdownBody(
                  blockSyntaxes: flowchartFences,
                  inlineSyntaxes: contentLinkSyntaxes,
                  onTapLink: (_, href, _) => followContentLink(ctx, href),
                  builders: flowchartBuilders,
                  data: text!,
                  imageBuilder: (_, _, alt) => Text(alt ?? '图片'),
                  styleSheet: MarkdownStyleSheet.fromTheme(
                    Theme.of(ctx),
                  ).copyWith(p: ctx.t.bodyLarge),
                )
              : Text(text!, style: ctx.t.bodyMedium),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.doc, size: 54, color: ctx.c.primary),
            const SizedBox(height: 18),
            Text(
              file.name,
              style: ctx.t.titleMedium,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Text(readableBytes(total!), style: ctx.t.bodySmall),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext ctx) {
    final done = local != null;
    final exporting = widget.save && nativeBusy && Platform.isAndroid;
    final fraction = total != null && total! > 0
        ? (received / total!).clamp(0.0, 1.0)
        : null;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) {
          job?.canceled = true;
          reveal?.cancel();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (done && Platform.isAndroid)
              IconButton(
                tooltip: '另存为',
                onPressed: nativeBusy ? null : () => native(true, choose: true),
                icon: const Icon(CupertinoIcons.folder_badge_plus, size: 21),
              ),
          ],
        ),
        body: SafeArea(
          child: centered(
            Column(
              children: [
                Expanded(
                  child: exporting
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TideActivity(),
                              SizedBox(height: 14),
                              Text('正在保存文件'),
                            ],
                          ),
                        )
                      : done
                      ? preview(ctx, local!)
                      : Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (failure != null) ...[
                                  Icon(
                                    CupertinoIcons.doc,
                                    color: ctx.c.primary,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 14),
                                  Text(failure!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                    onPressed: load,
                                    child: const Text('重试'),
                                  ),
                                ] else if (showActivity) ...[
                                  Text(
                                    !fetching
                                        ? '正在打开文件'
                                        : fraction == 1
                                        ? '正在核对文件'
                                        : '正在下载',
                                    style: ctx.t.titleMedium,
                                  ),
                                  const SizedBox(height: 14),
                                  if (fetching)
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 360,
                                      ),
                                      child: DownloadProgress(
                                        received: received,
                                        total: total,
                                      ),
                                    )
                                  else
                                    const TideActivity(),
                                  const SizedBox(height: 14),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: Text(fetching ? '取消下载' : '取消'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                ),
                if (done && !exporting) ...[
                  const Divider(),
                  if (feedback != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(feedback!, style: ctx.t.bodySmall),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: nativeBusy ? null : () => native(false),
                            child: Text(
                              Platform.isIOS ? '系统预览' : '其他应用',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: nativeBusy ? null : () => native(true),
                            child: Text(
                              nativeBusy ? '处理中…' : '保存到手机',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            width: 940,
          ),
        ),
      ),
    );
  }
}

class _PdfPreview extends StatefulWidget {
  const _PdfPreview(this.file);
  final File file;
  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<_PdfPreview> {
  int index = 0, pages = 1;
  late Future<Uint8List> data = read();
  Future<Uint8List> read() async {
    final reply = await _platform.invokeMapMethod<String, dynamic>('pdf', {
      'path': widget.file.path,
      'page': index,
    });
    pages = reply!['count'] as int;
    return reply['data'] as Uint8List;
  }

  void jump(int i) => setState(() {
    index = i;
    data = read();
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: data,
    builder: (ctx, s) {
      if (s.hasError) return const Center(child: Text('此 PDF 无法预览，可以用其他应用打开。'));
      if (s.connectionState != ConnectionState.done) {
        return const Center(child: TideActivity(markSize: 44));
      }
      return Column(
        children: [
          Expanded(
            child: Center(
              child: InteractiveViewer(
                key: ValueKey(index),
                maxScale: 5,
                child: Image.memory(s.requireData, fit: BoxFit.contain),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '上一页',
                onPressed: index > 0 ? () => jump(index - 1) : null,
                icon: const Icon(CupertinoIcons.chevron_left),
              ),
              Text('${index + 1} / $pages'),
              IconButton(
                tooltip: '下一页',
                onPressed: index + 1 < pages ? () => jump(index + 1) : null,
                icon: const Icon(CupertinoIcons.chevron_right),
              ),
            ],
          ),
        ],
      );
    },
  );
}
