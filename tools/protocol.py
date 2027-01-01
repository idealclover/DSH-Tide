"""Vendor only the reachable Dart protocol libraries at the pinned dsh-Go revision."""
from pathlib import Path
import os, re, shutil, subprocess, sys
src=Path(sys.argv[1]).resolve()
rev='9a2c6fe1f1323c2e1cf013cd44e453a0ef8190f2'
assert subprocess.check_output(['git','-C',src,'rev-parse','HEAD'],text=True).strip()==rev
out=Path(__file__).resolve().parents[1]/'packages'
out.mkdir(exist_ok=True)
for name in ['LICENSE','THIRD_PARTY_NOTICES.md']:
    shutil.copy(src/name,out/name)
for name,modules,deps in [
 ('dsh_client','agents_api carrier connection errors gateway_api models mux rpc session_api transcript workspaces_api files_api workspace_upload dsbot_api agent_backends_api runtime_capabilities plugins_api session_activation','  characters: ^1.4.0\n  crypto: ^3.0.6'),
 ('dsh_remote','', '  dsh_client:\n    path: ../dsh_client\n  cryptography: ^2.9.0\n  crypto: ^3.0.6')]:
    base=src/'packages'/name/'lib'
    dest=out/name
    dest.mkdir(parents=True,exist_ok=True)
    (dest/'pubspec.yaml').write_text(f'''name: {name}
description: DSH-Tide protocol subset of dsh-Go, AGPL-3.0. See ../NOTICE.md.
publish_to: none
version: 0.1.0
environment:
  sdk: ^3.9.0
dependencies:
{deps}
''')
    queue=[base/(name+'.dart')]
    seen=set()
    while queue:
        f=queue.pop().resolve()
        if f in seen: continue
        seen.add(f)
        t=f.read_text()
        if modules and f.name==name+'.dart':
            t='library;\n'+''.join(f"export 'src/{m}.dart';\n" for m in modules.split())
        for p in re.findall(r"""^(?:import|export|part) ['"]([^'"]+\.dart)['"]""",t,re.M):
            if not ':' in p: queue.append(f.parent/p)
        d=dest/'lib'/f.relative_to(base)
        d.parent.mkdir(parents=True,exist_ok=True)
        d.write_text(t)
    print(name,len(seen))
# Session status and DSH 0.4's read-only search stream (Remote 0.6.13).
f=out/'dsh_remote/lib/src/carrier/remote_endpoints.dart'
s=f.read_text().replace("  'session/control',","  'sessionStatus/follow',\n  'session/searchStream',\n  'session/control',").replace("  ..._streamEndpoints,","""  ..._streamEndpoints,
  'sessionStatus/mark',
  'tideMobile/page',
  'tideMobile/models',
  'tideMobile/attachment',""")
f.write_text(s)
shutil.copy(out/'LICENSE', out/'dsh_client/LICENSE')
mit=src/'packages/dsh_remote/LICENSE-ds-harness-remote'
shutil.copy(mit,out/'dsh_remote'/mit.name)
(out/'dsh_remote/LICENSE').write_bytes((out/'LICENSE').read_bytes()+mit.read_bytes())

# Bring a waiting link back immediately on a connectivity hint without
# interrupting a handshake which is already progressing.
f=out/'dsh_client/lib/src/mux.dart'
marker='  /// Drops the current socket'
source=f.read_text()
assert marker in source
f.write_text(source.replace(marker,"  /// A foreground or network-change hint may shorten a scheduled backoff,\n  /// but must not tear down an established link or an in-flight handshake.\n  void retryWaitingConnection() {\n    if (_closed || _link != null || _connecting != null || _state != DshConnectionState.reconnecting) return;\n    if (_retryTimer?.isActive != true) return;\n    _retryTimer?.cancel();\n    _attempt = 0;\n    _ensureConnecting();\n  }\n\n"+marker,1))
# Reuse the current stat from the app's workspace cache check, while keeping
# the SDK's version checks on byte windows and after the binary transfer.
f=out/'dsh_client/lib/src/files_api.dart'
source=f.read_text()
pos=source.index('  Future<int> readFile(')
start=source.index('    required FutureOr<void> Function(Uint8List chunk) onChunk,',pos)
source=source[:start]+"""    // A fresh stat from the same session/path used to check a local copy.
    DshFileStat? initialStat,
"""+source[start:]
original='    final stat = await statFile(sessionId, path);'
assert source.count(original)==1
f.write_text(source.replace(original,'    final stat = initialStat ?? await statFile(sessionId, path);'))

# Use the same negotiated workspace upload for in-memory and file-backed
# payloads. A phone can read only the chunk acknowledged by the receiver.
f=out/'dsh_remote/lib/src/carrier/tunnel_carrier.dart'
source=f.read_text()
start=source.index('  Future<WorkspaceUploadedFile> uploadWorkspaceFile(')
end=source.index('    final session = _session;',start)
source=source[:start]+"""  Future<WorkspaceUploadedFile> uploadWorkspaceFile(String sessionId, List<int> bytes, {required String name}) =>
      uploadWorkspaceChunks(sessionId, name: name, totalBytes: bytes.length, read: (offset, length) {
        if (bytes is Uint8List) return Uint8List.sublistView(bytes, offset, offset + length);
        final slice = bytes.sublist(offset, offset + length);
        if (slice.any((byte) => byte < 0 || byte > 255)) {
          throw const DshRemoteException('INVALID_MESSAGE', 'Invalid workspace upload bytes.');
        }
        return Uint8List.fromList(slice);
      });

  Future<WorkspaceUploadedFile> uploadWorkspaceChunks(
    String sessionId, {
    required String name,
    required int totalBytes,
    required FutureOr<Uint8List> Function(int offset, int length) read,
    void Function(int received)? onProgress,
  }) async {
"""+source[end:]
source=source[:start]+source[start:].replace('    final totalBytes = bytes.length;\n    if (totalBytes > maxWorkspaceUploadBytes)', '    if (totalBytes < 0 || totalBytes > maxWorkspaceUploadBytes)',1)
i=source.index('        final List<int> chunk;',start)
j=source.index('        final ack = asMap(',i)
source=source[:i]+"""        final chunk = await read(offset, end - offset);
        if (chunk.length != end - offset) {
          throw const DshRemoteException('INVALID_MESSAGE', 'Local file size changed during upload.');
        }
"""+source[j:]
source=source[:i]+source[i:].replace('        offset = end;', '        offset = end;\n        onProgress?.call(end);',1)
f.write_text(source)

# Only the hooks in vendored sources are a patch. DirectUpgrade and the
# channel handoff are maintained in packages/dsh_remote alongside those files.
# Do not accidentally apply a patch to an enclosing checkout on nested runs.
root = out.parent
for name in ('direct-recovery.patch', 'detail-follow.patch', 'dsh-040.patch'):
    patch = root / 'tools' / name
    subprocess.run(['git', 'apply', '--whitespace=error', str(patch)], cwd=root,
                   env={**os.environ, 'GIT_CEILING_DIRECTORIES': str(root.parent)}, check=True)
assert 'activateOnOpen' in (out/'dsh_client/lib/src/session_api.dart').read_text()
assert 'DirectUpgrade.capability' in (out/'dsh_remote/lib/src/account/remote_account.dart').read_text()
