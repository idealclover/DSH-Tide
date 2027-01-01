import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;

/// A reconnect or host rename keeps these settings. A different account,
/// server or computer gets its own namespace, even with the same display name.
class HostPreferences {
  HostPreferences(this.store, r.RemoteUser user, r.RemoteHost host)
    : scope = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                user.serverUrl.origin,
                user.provider,
                user.account,
                host.id,
                host.fingerprint,
              ]),
            ),
          )
          .toString();

  final r.SecretStore store;
  final String scope;

  Future<String?> readWorkspace() => store.read('tide.workspace.$scope');
  Future<void> saveWorkspace(String id) =>
      store.write('tide.workspace.$scope', id);
}
