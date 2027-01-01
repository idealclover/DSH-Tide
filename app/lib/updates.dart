import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';

const updateRoot = 'https://cdn.idealclover.cn/projects/dsh-tide/production';
const _maxDocument = 16 * 1024;
const updateInterval = Duration(hours: 24);

class UpdateProblem implements Exception {
  const UpdateProblem(this.message);
  final String message;
}

class InstalledBuild {
  const InstalledBuild(
    this.code,
    this.version,
    this.cache, {
    this.automatic = true,
    this.checked = 0,
    this.skipped = 0,
  });
  final int code, checked, skipped;
  final String version;
  final Directory cache;
  final bool automatic;

  bool due(DateTime now) {
    final age = now.millisecondsSinceEpoch - checked;
    return automatic && (age < 0 || age >= updateInterval.inMilliseconds);
  }
}

class AndroidRelease {
  const AndroidRelease._(
    this.code,
    this.version,
    this.size,
    this.notes,
    this.uri,
    this.digest,
    this.envelope,
  );

  final int code, size;
  final String version, digest;
  final List<String> notes;
  final Uri uri;
  final Map<String, String> envelope;

  static Future<AndroidRelease> parse(
    List<int> bytes,
    Future<bool> Function(Map<String, String>) verify,
  ) async {
    const invalid = UpdateProblem('版本信息未通过校验，请稍后重试。');
    if (bytes.length > _maxDocument) throw invalid;
    Object? doc;
    try {
      doc = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw invalid;
    }
    if (doc is! Map ||
        doc['release'] is! Map<String, dynamic> ||
        doc['signature'] is! String) {
      throw invalid;
    }
    final value = doc['release'] as Map<String, dynamic>;
    final code = value['versionCode'],
        name = value['version'],
        size = value['size'];
    final notes = value['notes'], digest = value['sha256'];
    if (value['schema'] != 1 ||
        value['applicationId'] != 'cn.idealclover.kite' ||
        value['abi'] != 'arm64-v8a' ||
        code is! int ||
        code < 1 ||
        code > 2100000000 ||
        name is! String ||
        !RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}$').hasMatch(name) ||
        size is! int ||
        size < 1000000 ||
        size > 200 * 1024 * 1024 ||
        digest is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
        notes is! List ||
        notes.isEmpty ||
        notes.length > 6 ||
        notes.any(
          (s) =>
              s is! String ||
              s.trim().isEmpty ||
              s.length > 100 ||
              RegExp(r'[\x00-\x1f]').hasMatch(s),
        )) {
      throw invalid;
    }
    final url = '$updateRoot/tide-$code-${digest.substring(0, 12)}.apk';
    if (value['url'] != url) throw invalid;
    final envelope = <String, String>{
      'payload': jsonEncode(value),
      'signature': doc['signature'],
    };
    if (!await verify(envelope)) throw invalid;
    return AndroidRelease._(
      code,
      name,
      size,
      List.unmodifiable(notes.cast<String>()),
      Uri.parse(url),
      digest,
      Map.unmodifiable(envelope),
    );
  }
}

class UpdatePlatform {
  static const channel = MethodChannel('cn.idealclover.tide/updates');
  Future<InstalledBuild?> info() async {
    final data = await channel.invokeMapMethod<String, dynamic>('info');
    if (data == null) return null;
    return InstalledBuild(
      data['code'],
      data['version'],
      Directory(data['cache']),
      automatic: data['automatic'],
      checked: data['last'],
      skipped: data['skip'],
    );
  }

  Future<void> save({bool? automatic, int? last, int? skip}) =>
      channel.invokeMethod<void>('save', {
        'automatic': ?automatic,
        'last': ?last,
        'skip': ?skip,
      });
  Future<bool> verify(Map<String, String> envelope) async =>
      await channel.invokeMethod<bool>('verify', envelope) ?? false;
  Future<String> install(AndroidRelease release) async =>
      await channel.invokeMethod<String>('install', release.envelope) ??
      'unsupported';
  Future<bool> settings() async =>
      await channel.invokeMethod<bool>('settings') ?? false;
}

class DownloadControl {
  bool _cancelled = false;
  HttpClient? _client;
  bool get cancelled => _cancelled;
  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  void check() {
    if (cancelled) throw const UpdateProblem('下载已取消。');
  }
}

typedef UpdateRead =
    Stream<List<int>> Function(Uri url, int limit, DownloadControl control);

Stream<List<int>> _read(Uri uri, int limit, DownloadControl control) async* {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..userAgent = 'DSH-Tide-Android';
  control._client = client;
  try {
    control.check();
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (uri.path.endsWith('.json')) {
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    }
    final response = await req.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 ||
        response.contentLength > limit ||
        (uri.path.endsWith('.apk') &&
            response.contentLength >= 0 &&
            response.contentLength != limit)) {
      throw const UpdateProblem('下载地址暂不可用，请稍后重试。');
    }
    yield* response.timeout(const Duration(seconds: 20));
  } finally {
    control._client = null;
    client.close(force: true);
  }
}

class TideUpdater {
  TideUpdater({
    UpdatePlatform? platform,
    UpdateRead? read,
    DateTime Function()? now,
  }) : platform = platform ?? UpdatePlatform(),
       read = read ?? _read,
       now = now ?? DateTime.now;
  static final TideUpdater? shared = Platform.isAndroid && kReleaseMode
      ? TideUpdater()
      : null;
  final UpdatePlatform platform;
  final UpdateRead read;
  final DateTime Function() now;
  Future<AndroidRelease?>? _checking;
  DateTime? _retryAfter;
  bool _downloading = false;

  Future<AndroidRelease?> check(InstalledBuild build) {
    return _checking ??= _check(build).whenComplete(() => _checking = null);
  }

  Future<AndroidRelease?> _check(InstalledBuild build) async {
    final control = DownloadControl();
    final data = BytesBuilder(copy: false);
    try {
      await for (final block in read(
        Uri.parse('$updateRoot/android.json'),
        _maxDocument,
        control,
      )) {
        if (data.length + block.length > _maxDocument) {
          throw const UpdateProblem('版本信息过大。');
        }
        data.add(block);
      }
      final release = await AndroidRelease.parse(
        data.takeBytes(),
        platform.verify,
      );
      await platform.save(last: now().millisecondsSinceEpoch);
      return release.code > build.code ? release : null;
    } finally {
      control.cancel();
    }
  }

  /// Quiet failures never block the first frame or start a background task.
  Future<AndroidRelease?> automatic(InstalledBuild build) async {
    if (!build.due(now()) ||
        _downloading ||
        _checking != null ||
        (_retryAfter?.isAfter(now()) ?? false)) {
      return null;
    }
    _retryAfter = now().add(const Duration(minutes: 30));
    try {
      final release = await check(build);
      if (release == null || release.code <= build.skipped) return null;
      return release;
    } catch (_) {
      return null;
    }
  }

  File _file(InstalledBuild build, AndroidRelease release) =>
      File('${build.cache.path}/update-${release.code}.apk');

  Future<void> clean(InstalledBuild build) async {
    if (_downloading) return;
    try {
      if (!await build.cache.exists()) return;
      await for (final f in build.cache.list(followLinks: false)) {
        if (f is! File || _downloading) continue;
        final match = RegExp(
          r'^update-(\d+)\.apk(\.part)?$',
        ).firstMatch(f.uri.pathSegments.last);
        if (match == null) continue;
        if (int.parse(match[1]!) <= build.code ||
            match[2] != null ||
            now().difference(await f.lastModified()).inDays >= 7) {
          await f.delete();
        }
      }
    } on FileSystemException {
      /* Cache eviction is best effort. */
    }
  }

  Future<bool> cached(InstalledBuild build, AndroidRelease release) async {
    final file = _file(build, release);
    return await file.exists() && await file.length() == release.size;
  }

  Future<void> discard(InstalledBuild build, AndroidRelease release) async {
    try {
      await _file(build, release).delete();
    } on FileSystemException {
      /* Already evicted. */
    }
  }

  Future<void> download(
    InstalledBuild build,
    AndroidRelease release,
    DownloadControl control,
    void Function(int) progress,
  ) async {
    if (_downloading) throw const UpdateProblem('已有下载正在进行。');
    if (release.code <= build.code) throw const UpdateProblem('已是最新版本。');
    _downloading = true;
    final file = _file(build, release);
    final tmp = File('${file.path}.part');
    try {
      await build.cache.create(recursive: true);
      control.check();
      final writer = await tmp.open(mode: FileMode.write);
      int received = 0;
      try {
        await for (final chunk in read(release.uri, release.size, control)) {
          control.check();
          received += chunk.length;
          if (received > release.size) {
            throw const UpdateProblem('安装包大小不符，请重新下载。');
          }
          await writer.writeFrom(chunk);
          progress(received);
        }
      } finally {
        await writer.close();
      }
      control.check();
      if (received != release.size ||
          (await sha256.bind(tmp.openRead()).single).toString() !=
              release.digest) {
        throw const UpdateProblem('安装包不完整或已损坏，请重新下载。');
      }
      control.check();
      await tmp.rename(file.path);
    } finally {
      try {
        await tmp.delete();
      } on FileSystemException {
        /* Renamed or never opened. */
      } finally {
        _downloading = false;
      }
    }
  }
}
