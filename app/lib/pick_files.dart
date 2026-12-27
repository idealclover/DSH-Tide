import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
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
    if (mode == _Pick.files) {
      final rows = await const MethodChannel(
        'cn.idealclover.tide/files',
      ).invokeListMethod<Object?>('pick');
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
      final root = Directory(
        '${(await getTemporaryDirectory()).path}/tide-files',
      );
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
