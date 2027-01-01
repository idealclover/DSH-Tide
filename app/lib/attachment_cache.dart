import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;

import 'files.dart';

typedef RestoreDownload = Future<bool> Function(String key, File destination);

/// A viewer holds its copy until it (and any native action) has finished.
class AttachmentCopy {
  AttachmentCopy._(this.file, this.key);
  final File file;
  final String? key;
  bool _released = false;

  Future<void> release({bool external = false}) async {
    if (_released) return;
    _released = true;
    if (key == null) {
      if (!external) await FileTransfer.discard(file.parent);
      return;
    }
    final dir = file.parent;
    if (external) AttachmentCache._shared[dir.path] = DateTime.now();
    if (AttachmentCache._unpin(dir.path)) {
      await AttachmentCache(dir.parent).trim();
    }
  }
}

/// Stored under the OS cache directory, one level below tide-files, as
/// required by all three native preview bridges. Only complete directories
/// are ever promoted from read-* to cache-*.
class AttachmentCache {
  AttachmentCache(this.root);
  final Directory root;
  static const retention = Duration(days: 7);
  static const byteLimit = 512 * 1024 * 1024;
  static final _cachedName = RegExp(r'^cache-[a-f0-9]{64}$');
  static final _pins = <String, int>{};
  static final _added = <String>{};
  static final _shared = <String, DateTime>{};
  static final _preparing = <String, Future<void>>{};

  static bool _unpin(String path) {
    if (_pins[path] == 1) {
      _pins.remove(path);
      return _added.remove(path);
    }
    _pins[path] = _pins[path]! - 1;
    return false;
  }

  String? _identity(String? scope, FileTransfer job, r.DshFileStat? stat) {
    if (scope == null || scope.isEmpty || job.sessionId.isEmpty) return null;
    final source = job.source;
    final List<Object?> ref;
    if (source.upload case final upload?) {
      final id = upload.ref.attachmentId;
      if (id == null || id.isEmpty) return null;
      ref = ['file', upload.seq, upload.index, id];
    } else if (source.image case final image?) {
      if (image.attachmentId.isEmpty) return null;
      ref = ['image', image.attachmentId, image.mediaType];
    } else if (source.sample case final sample?) {
      ref = ['demo', sha256.convert(sample).toString()];
    } else {
      if (stat == null || stat.version.isEmpty) return null;
      ref = [
        'workspace',
        stat.absolutePath.isEmpty ? source.path : stat.absolutePath,
        stat.version,
        stat.bytes,
      ];
    }
    final identity = [scope, job.sessionId, source.name, source.size, ...ref];
    return sha256.convert(utf8.encode(jsonEncode(identity))).toString();
  }

  static String _stamp(FileStat stat) =>
      '${stat.size}:${stat.modified.microsecondsSinceEpoch}';

  Future<bool> _valid(File file, int? expected) async {
    try {
      final marker = File('${file.path}.tide');
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file ||
          expected != null && stat.size != expected ||
          DateTime.now().difference(await marker.lastModified()) > retention ||
          await marker.readAsString() != _stamp(stat)) {
        return false;
      }
      await marker.setLastModified(DateTime.now());
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<AttachmentCopy> open(
    FileTransfer job, {
    required String? scope,
    required FileProgress progress,
    RestoreDownload? restore,
    void Function()? onDownload,
  }) async {
    job.check();
    final path = job.source.path;
    // Workspace paths can be overwritten, removed or stop being accessible.
    // Never return old bytes after a failed permission/version check.
    final stat = path == null
        ? null
        : await job.client?.statFile(job.sessionId, path);
    job.check();
    final key = _identity(scope, job, stat);
    if (key == null) {
      return AttachmentCopy._(
        await job.fetch(
          root,
          progress,
          initialStat: stat,
          onDownload: onDownload,
        ),
        null,
      );
    }
    final dir = Directory('${root.path}/cache-$key');
    final file = File('${dir.path}/${job.source.name}');
    // Serialize only callers for this revision; canceling one viewer must
    // never cancel another viewer or publish a partial file.
    final previous = _preparing[dir.path];
    final gate = Completer<void>();
    _preparing[dir.path] = gate.future;
    _pins[dir.path] = (_pins[dir.path] ?? 0) + 1;
    try {
      if (previous != null) await previous;
      job.check();
      if (!await _valid(file, stat?.bytes ?? job.source.size)) {
        if (await dir.exists()) await FileTransfer.discard(dir);
        job.check();
        final staged = await job.fetch(
          root,
          progress,
          initialStat: stat,
          onDownload: onDownload,
          restore: restore == null ? null : (target) => restore(key, target),
        );
        try {
          final marker = File('${staged.path}.tide');
          await marker.writeAsString(_stamp(await staged.stat()), flush: true);
          job.check();
          await staged.parent.rename(dir.path);
          _added.add(dir.path);
        } catch (_) {
          await FileTransfer.discard(staged.parent);
          rethrow;
        }
      }
      job.check();
      return AttachmentCopy._(file, key);
    } catch (_) {
      if (_unpin(dir.path)) await trim();
      rethrow;
    } finally {
      if (identical(_preparing[dir.path], gate.future)) {
        _preparing.remove(dir.path);
      }
      gate.complete();
    }
  }

  /// Drafts and in-progress reads are separate. Only clean abandoned staging
  /// directories on cold start, never while someone is composing a message.
  Future<bool> trim({
    bool startup = false,
    bool clear = false,
    int limit = byteLimit,
  }) async {
    final now = DateTime.now();
    const grace = Duration(hours: 1);
    _shared.removeWhere((_, time) => now.difference(time) > grace);
    final entries = <({Directory dir, int size, DateTime used})>[];
    try {
      if (!await root.exists()) return true;
      await for (final dir in root.list(followLinks: false)) {
        if (dir is! Directory) continue;
        final name = dir.uri.pathSegments.where((e) => e.isNotEmpty).last;
        if (!_cachedName.hasMatch(name)) {
          if (startup &&
              (name.startsWith('read-') || name.startsWith('draft-')) &&
              now.difference((await dir.stat()).modified) > grace) {
            await FileTransfer.discard(dir);
          }
          continue;
        }
        var bytes = 0;
        var used = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final part in dir.list(followLinks: false)) {
          if (part is! File) continue;
          final stat = await part.stat();
          bytes += stat.size;
          if (stat.modified.isAfter(used)) used = stat.modified;
        }
        entries.add((dir: dir, size: bytes, used: used));
      }
      entries.sort((a, b) => b.used.compareTo(a.used));
      var available = limit;
      var slots = 256;
      for (final entry in entries) {
        final path = entry.dir.path;
        if (_pins.containsKey(path) || (!clear && _shared.containsKey(path))) {
          continue;
        }
        if (clear ||
            now.difference(entry.used) > retention ||
            entry.size > available ||
            slots == 0) {
          await FileTransfer.discard(entry.dir);
          if (clear && await entry.dir.exists()) return false;
        } else {
          available -= entry.size;
          slots--;
        }
      }
      return true;
    } on FileSystemException {
      // The operating system may evict files while a cleanup pass runs.
      return false;
    }
  }
}
