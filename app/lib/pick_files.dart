import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'device.dart';
import 'files.dart';
import 'outgoing.dart';
import 'style.dart';

enum _Pick { images, camera, files }

Future<List<DraftFile>> pickFiles(BuildContext context) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final mode = await sheet<_Pick>(
    context,
    Builder(
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (kind, icon, label) in [
            (_Pick.images, CupertinoIcons.photo_on_rectangle, '从相册选择'),
            (_Pick.camera, CupertinoIcons.camera, '拍照'),
            (_Pick.files, CupertinoIcons.folder, '选择文件'),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, color: ctx.c.primary, size: 23),
              title: Text(label),
              onTap: () => Navigator.pop(ctx, kind),
            ),
        ],
      ),
    ),
  );
  if (mode == null) return const [];
  final selected = <DraftFile>[];
  try {
    if (harmony || mode == _Pick.files) {
      final rows = await const MethodChannel('cn.idealclover.tide/files')
          .invokeListMethod<Object?>(switch (mode) {
            _Pick.images => 'images',
            _Pick.camera => 'camera',
            _Pick.files => 'pick',
          });
      for (final item in rows?.whereType<Map>() ?? const <Map>[]) {
        selected.add(
          await DraftFile.inspect(
            File(item['path'] as String),
            item['name'] as String,
          ),
        );
      }
    } else {
      final picker = ImagePicker();
      final photos = mode == _Pick.images
          ? await picker.pickMultiImage(
              maxWidth: 4096,
              maxHeight: 4096,
              imageQuality: 94,
            )
          : <XFile>[
              ?await picker.pickImage(
                source: ImageSource.camera,
                maxWidth: 4096,
                maxHeight: 4096,
                imageQuality: 94,
              ),
            ];
      final root = Directory('${(await temporaryDirectory()).path}/tide-files');
      await root.create(recursive: true);
      for (final photo in photos) {
        final dir = await root.createTemp('draft-');
        try {
          final file = File('${dir.path}/attachment');
          await photo.saveTo(file.path);
          final draft = await DraftFile.inspect(file, photo.name);
          final generated = RegExp(
            r'^(scaled_|image_picker|IMG_?\d{8}|\d{8})',
            caseSensitive: false,
          ).hasMatch(photo.name);
          if (generated && draft.mediaType != null) {
            final ext = draft.mediaType!.split('/').last;
            selected.add(
              DraftFile(
                file,
                '照片 ${selected.length + 1}.$ext',
                draft.length,
                draft.mediaType,
              ),
            );
          } else {
            selected.add(draft);
          }
        } catch (_) {
          await FileTransfer.discard(dir);
          rethrow;
        }
      }
    }
    return selected;
  } catch (e) {
    for (final file in selected) {
      await file.release();
    }
    if (context.mounted) {
      context.tell(
        mode == _Pick.camera ? '相机不可用，请检查相机权限。' : '无法读取选中的文件，请重新选择。',
      );
    }
    return const [];
  }
}

/// Null keeps the complete draft in the editor. Conversion is opt-in and
/// applies to this submission only, never to the cached originals.
Future<bool?> choosePhotoMode(BuildContext context, PhotoBudget budget) {
  String mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
  final summary = '共 ${budget.images} 张图片，发送时约需 ${mib(budget.bytes)} MiB。';
  final reason = budget.overLimit
      ? '当前连接上限为 ${mib(budget.limit)} MiB。'
      : '同时处理较多大图可能让手机卡顿。';
  return showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: Text(budget.overLimit ? '图片总量超出上限' : '这组图片比较大'),
      content: SingleChildScrollView(
        child: Text(
          '$summary$reason\n\n返回后可移除部分图片，分批发送。${budget.canStage ? '改作文件会保留原图，但助手可能无法直接看图。' : ''}',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('返回分批'),
        ),
        if (!budget.overLimit)
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('仍发图片'),
          ),
        if (budget.canStage)
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('改作文件'),
          ),
      ],
    ),
  );
}

class DraftFiles extends StatelessWidget {
  const DraftFiles({
    super.key,
    required this.files,
    required this.remove,
    required this.enabled,
  });
  final List<DraftFile> files;
  final ValueChanged<DraftFile> remove;
  final bool enabled;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(top: 6, left: 3, right: 6),
      itemCount: files.length,
      separatorBuilder: (_, _) => const SizedBox(width: 7),
      itemBuilder: (ctx, i) {
        final item = files[i];
        return Material(
          color: ctx.c.surface,
          borderRadius: BorderRadius.circular(12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 7),
              if (item.mediaType != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.file(
                    item.file,
                    width: 38,
                    height: 38,
                    cacheWidth: 138,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(CupertinoIcons.photo),
                  ),
                )
              else
                Icon(CupertinoIcons.doc, size: 23, color: ctx.c.primary),
              const SizedBox(width: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 122),
                child: Text(
                  item.name,
                  style: ctx.t.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: '移除 ${item.name}',
                onPressed: enabled ? () => remove(item) : null,
                icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 17),
              ),
            ],
          ),
        );
      },
    ),
  );
}
