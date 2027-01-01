import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;

bool get harmony => Platform.operatingSystem == 'ohos';
const tideDevice = MethodChannel('cn.idealclover.tide/device');

Future<bool> openExternal(Uri uri) async => harmony
    ? await tideDevice.invokeMethod<bool>('visit', uri.toString()) ?? false
    : launchUrl(uri, mode: LaunchMode.externalApplication);

Future<Directory> temporaryDirectory() async => harmony
    ? Directory((await tideDevice.invokeMethod<String>('cache'))!)
    : getTemporaryDirectory();

/// Asset Store holds a device-bound key. Remote tokens and pin sets can be
/// larger than an asset, so use authenticated envelopes in the app sandbox.
/// Bind each record to its name, and publish it only after the full write.
class HarmonyVault implements r.SecretStore {
  final _cipher = AesGcm.with256bits();
  Future<SecretKey>? _loading;

  Future<SecretKey> _key() async {
    try {
      return await (_loading ??= _readKey());
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<SecretKey> _readKey() async {
    final value = await tideDevice.invokeMethod<Uint8List>('vaultKey');
    if (value == null || value.length != 32) {
      throw const FileSystemException('无法使用设备安全存储');
    }
    return SecretKey(value);
  }

  Future<File> _record(String key) async {
    final dir = await tideDevice.invokeMethod<String>('vaultDirectory');
    if (dir == null || !dir.startsWith('/')) throw const FileSystemException();
    return File('$dir/tide-${sha256.convert(utf8.encode(key))}');
  }

  @override
  Future<String?> read(String key) async {
    final file = await _record(key);
    if (!await file.exists()) return null;
    final box = SecretBox.fromConcatenation(
      await file.readAsBytes(),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    return utf8.decode(
      await _cipher.decrypt(
        box,
        secretKey: await _key(),
        aad: utf8.encode(key),
      ),
    );
  }

  @override
  Future<void> write(String key, String value) async {
    final file = await _record(key);
    final box = await _cipher.encrypt(
      utf8.encode(value),
      secretKey: await _key(),
      aad: utf8.encode(key),
    );
    final temp = await file.parent.createTemp('pending-');
    try {
      final pending = await File(
        '${temp.path}/record',
      ).writeAsBytes(box.concatenation(), flush: true);
      await pending.rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  @override
  Future<void> delete(String key) async {
    final file = await _record(key);
    if (await file.exists()) await file.delete();
  }
}
