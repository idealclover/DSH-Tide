// Starts a throwaway, loopback-only DSH. Does not open a browser, prompt a
// model, install a plugin in the user's profile or use their credentials.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:dsh_tide/together.dart';
import 'package:dsh_tide/catalog.dart';
import 'package:dsh_tide/files.dart';

Future<void> main(List<String> args) async {
  final root = Directory.systemTemp.createTempSync('tide-smoke-');
  final home = Directory('${root.path}/data')..createSync();
  final patch = File('${root.path}/tide.yml');
  final entry = File.fromUri(
    Platform.script.resolve('../../plugin/index.js'),
  ).absolute;
  patch.writeAsStringSync(
    '- insert:\n    - id: tide-smoke\n      name: ${jsonEncode(entry.path)}\n',
  );
  final together = Platform.environment['TIDE_TEST_TOGETHER'];
  if (together != null) {
    // Test-only Together preferences inside the new temporary DSH_HOME.
    final favoritesFile = File('${home.path}/federated-harness/settings.json');
    favoritesFile.parent.createSync(recursive: true);
    favoritesFile.writeAsStringSync(
      jsonEncode({
        'favoriteModels': [
          {
            'harness': 'codex',
            'id': 'tide-fixture-model',
            'name': 'Tide Fixture',
          },
          {'harness': 'codex', 'id': 'hidden-model'},
          {'harness': 'codex', 'id': 'tide-fixture-model'},
        ],
        'modelAvailability': {
          'codex': {'hidden-model': false},
        },
      }),
    );
    final codex = File('${root.path}/codex');
    codex.writeAsStringSync(r"""#!/usr/bin/env node
if(process.argv.includes('--version')) { console.log('codex-cli 0.130.0'); process.exit(0) }
if(!process.argv.includes('app-server')) process.exit(1)
setTimeout(()=>process.exit(0),12000).unref()
require('node:readline').createInterface({input:process.stdin}).on('line',line=>{
  const {id,method}=JSON.parse(line)
  if(id===undefined)return
  const result=method==='model/list'?{data:[
    {id:'test-alias',model:'tide-fixture-model',displayName:'Tide Fixture'},
    {id:'test-hidden',hidden:true},
  ]}:method==='initialize'?{userAgent:'tide-smoke'}:{}
  console.log(JSON.stringify({id,result}))
})
""");
    if ((await Process.run('chmod', ['700', codex.path])).exitCode != 0) {
      throw StateError('Model fixture unavailable');
    }
    final rootDir = Directory(together).absolute.path;
    final descriptor = File('$rootDir/cordis.patch.yml')
        .readAsStringSync()
        .replaceAll(
          'name: dsh-harness-together/permission-preset',
          'name: ${jsonEncode("$rootDir/lib/permission-preset.js")}',
        )
        .replaceAll(
          'name: dsh-harness-together\n',
          'name: ${jsonEncode("$rootDir/lib/index.js")}\n',
        )
        .replaceFirst(
          '      config:\n',
          '      config:\n        codex: { enabled: true, attachedOwner: false, binaryPath: ${jsonEncode(codex.path)}, home: ${jsonEncode(home.path)} }\n        antigravity: { enabled: true }\n',
        );
    patch.writeAsStringSync(descriptor, mode: FileMode.append);
  }
  final remote = Platform.environment['TIDE_TEST_REMOTE'];
  final remoteHome = root.createTempSync('remote-');
  if (!Platform.isWindows) {
    final perms = await Process.run('chmod', ['700', remoteHome.path]);
    if (perms.exitCode != 0) {
      throw StateError('Cannot create private smoke directory');
    }
  }
  final receipt = File('${root.path}/mobile-endpoints.json');
  final trigger = File('${root.path}/test-session');
  final resultFile = File('${root.path}/test-file.json');
  if (remote != null) {
    final probe = File('${root.path}/inspect.mjs');
    probe.writeAsStringSync("""
import { writeFileSync, readFileSync, existsSync } from 'node:fs'
export const name='tide-probe'
export function apply(ctx) {
  ctx.effect(()=>{
      let writing=false
      // Insert a self-contained attachment into the temporary session. There
      // is no prompt, inference, external destination or user-owned data.
      const injectFixture = async () => {
        const trigger=${jsonEncode(trigger.path)}
        if(writing || !existsSync(trigger))return
        const session=ctx.get('agents',false)?.get(readFileSync(trigger,'utf8'))?.session
        if(!session)return
        writing=true
        try {
          const ref=await ctx.get('attachments',false).saveFile({name:'测试资料.txt',data:Buffer.from('fixture-'.repeat(70000))})
          const event=session.append('user/message',{id:'tide-test',role:'user',source:{kind:'user'},content:[{type:'file',attachment:ref}]},{surfaceOp:'append'})
          writeFileSync(${jsonEncode(resultFile.path)},JSON.stringify({seq:event.seq,ref}))
        } catch(e){
          writeFileSync(${jsonEncode(resultFile.path)},JSON.stringify({error:e.message}))
        }
      }
      const timer=setInterval(()=>{
        void injectFixture()
        const host=ctx.get('dsHarnessRemote', false)
        const groups=host?.remoteRpcPlugins?.() || []
        const found=!!ctx.get('tideMobile',false)
        const endpoints=groups.find(g=>g.packageName==='dsh-tide')?.endpoints ?? [!!host,found,groups.length]
        writeFileSync(${jsonEncode(receipt.path)},JSON.stringify(endpoints))
      },500)
      return ()=>clearInterval(timer)
    },'test: observe Tide RPC ownership')
}
""");
    final mobile = patch.readAsStringSync().replaceFirst(
      jsonEncode(entry.path),
      'dsh-tide',
    );
    patch.writeAsStringSync("""$mobile
- insert:
    - id: ds-harness-remote
      name: ${jsonEncode('$remote/dist/index.js')}
      inject: [webServer]
      config:
        enabled: true
        role: host
        serverUrl: https://127.0.0.1:13999
        reconnect: false
    - id: tide-probe
      name: ${jsonEncode(probe.path)}
""");
  }
  // Some Desktop-generated shims set DSH_HOME unconditionally. Only run
  // our private temporary copy, never the live launcher or a user profile.
  final binary = (await Process.run('which', ['dsh'])).stdout.toString().trim();
  final shim = File(binary);
  if (!shim.existsSync() || shim.lengthSync() > 32768) {
    throw StateError('Requires the DSH Desktop shell shim');
  }
  final text = shim.readAsStringSync();
  if (!text.contains('DeepSeek Harness Desktop - dsh command shim') ||
      !text.contains('export DSH_HOME=') ||
      !text.contains('asar-native.cjs')) {
    throw StateError('Unrecognized Desktop launcher. Skipping.');
  }
  final launcher = File('${root.path}/smoke.sh');
  final patched =
      text.substring(0, text.indexOf('# Prefer a user-installed')) +
      text
          .substring(text.indexOf('export DSH_HOME='))
          .replaceFirst(
            RegExp(r'^export DSH_HOME=.*', multiLine: true),
            r'export DSH_HOME="${TIDE_TEST_HOME:?}"',
          )
          .replaceAll(
            r'$(dirname "$0")/asar-native.cjs',
            '${shim.parent.path}/asar-native.cjs',
          );
  final fixture = File.fromUri(Platform.script.resolve('peer-fixture.cjs'));
  launcher.writeAsStringSync(
    together == null && remote == null
        ? patched
        : patched.replaceFirst(
            '--use-system-ca',
            '--require "${fixture.path}" --use-system-ca',
          ),
  );
  final proc = await Process.start(
    '/bin/sh',
    [
      launcher.path,
      'web',
      if (args.contains('--plugin') || together != null) ...[
        '--patch',
        patch.path,
      ],
      '--no-open',
      '--host',
      '127.0.0.1',
      '--port',
      '0',
    ],
    workingDirectory: root.path,
    environment: {
      'DSH_HOME': home.path,
      'TIDE_TEST_HOME': home.path,
      'DSH_REMOTE_STORAGE_HOME': remoteHome.path,
      'TIDE_MOBILE_ENTRY': entry.path,
    },
  );
  final launch = Completer<String>();
  final notes = <String>[];
  void line(String s) {
    if (!launch.isCompleted && r.DshLaunchUrl.tryParse(s) != null) {
      launch.complete(s);
      return;
    }
    if (s.contains('token=') ||
        s.contains('https://') ||
        s.contains('http://')) {
      return;
    }
    if (notes.length < 7 &&
        (s.contains('failed to import') ||
            s.contains('entries did not activate') ||
            s.contains('Error:'))) {
      notes.add(s.substring(0, s.length.clamp(0, 400)));
    }
  }

  for (final stream in [proc.stdout, proc.stderr]) {
    stream.transform(utf8.decoder).transform(const LineSplitter()).listen(line);
  }
  unawaited(
    proc.exitCode.then((code) {
      if (!launch.isCompleted) {
        launch.completeError(StateError('Host exited $code'));
      }
    }),
  );
  r.DshClient? client;
  try {
    final url = await launch.future.timeout(const Duration(seconds: 28));
    final parsed = r.DshLaunchUrl.tryParse(url)!;
    if (!parsed.baseUri.host.startsWith('127.')) {
      throw StateError('Expected loopback');
    }
    if (home.listSync().isEmpty) {
      throw StateError("Uninitialized isolated DSH_HOME");
    }
    final c = client = await r.DshClient.connect(launchUrl: url);
    stdout.writeln('Connected to temporary DSH via HTTP and WebSocket.');
    stdout.writeln('Checking new Host session inventory.');
    if (together != null) {
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (remote != null) {
      for (var n = 0; n < 36; n++) {
        if (receipt.existsSync() &&
            receipt.readAsStringSync().contains("tideMobile")) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (!receipt.existsSync()) throw StateError('Remote service unavailable');
      final text = receipt.readAsStringSync();
      if (text !=
          '["tideMobile/attachment","tideMobile/models","tideMobile/page"]') {
        throw StateError('Unexpected Tide endpoints $text');
      }
      stdout.writeln('Remote confirmed ownership of all three read endpoints.');
    }
    final initial = await c.listSessions();
    if (initial.isNotEmpty || !home.existsSync() || home.listSync().isEmpty) {
      throw StateError('Expected fresh DSH_HOME');
    }
    final frames = c.mux
        .open('sessionStatus/follow', {})
        .items
        .asBroadcastStream();
    final first = await frames.first.timeout(const Duration(seconds: 6));
    if (first is! Map || first['type'] != 'baseline') {
      throw StateError('no baseline');
    }
    stdout.writeln('Received read baseline. Creating session.');
    final workspace = (await c.createWorkspace(
      root.path,
    )).workspace.workspaceId;
    final session = await c.createSession(workspaceId: workspace);
    final id = session.sessionId;
    if (id.isEmpty || !(await c.listSessions()).any((s) => s.sessionId == id)) {
      throw StateError('session list');
    }
    Future<CatalogPage> page({String tab = 'all', String? scope}) =>
        CatalogPage.read((method, args) => c.rpc.call(method, args), (
          query: 'tide smoke',
          engine: '',
          tab: tab,
          workspace: scope ?? workspace,
          extra: false,
        ), fresh: true);
    if (args.contains('--plugin') || together != null) {
      await c.renameSession(id, 'Tide smoke');
      final firstPage = await page();
      if (together != null) {
        if (!(firstPage.providers ?? []).contains('codex') ||
            firstPage.favorites.length != 1 ||
            firstPage.favorites.single.id != 'tide-fixture-model') {
          throw StateError('Unexpected detected agents or favorites');
        }
        stdout.writeln(
          'Detected picker agents: ${firstPage.providers}. Favorite filter OK',
        );
      }
      if (!(await c.pinSession(id)).contains(id)) {
        throw StateError('pin did not stick');
      }
      if ((await c.unpinSession(id)).contains(id)) {
        throw StateError('unpin failed');
      }
      stdout.writeln('Workspace pin and unpin confirmed');
      if ((await page(scope: 'unrelated-workspace')).rows.isNotEmpty) {
        throw StateError('workspace mismatch');
      }
      if (firstPage.rows.length != 1 ||
          firstPage.rows.single.sessionId != id ||
          firstPage.rows.single.title != 'Tide smoke' ||
          firstPage.next != null ||
          firstPage.rows.single.projections.values.containsKey(
            'federatedHarness',
          )) {
        throw StateError('unexpected catalog');
      }
      stdout.writeln('Tide mobile page, workspace filter and title search OK');
    }
    final topic = await c
        .watch(id)
        .firstWhere((e) => e is r.SessionSnapshotEvent)
        .timeout(const Duration(seconds: 8));
    if (topic is! r.SessionSnapshotEvent) throw StateError('no snapshot');
    stdout.writeln('session/create, session/list and session/follow OK');
    for (final flag in [true, false]) {
      final ack = frames
          .firstWhere(
            (v) =>
                v is Map &&
                v['type'] == 'changed' &&
                v['state']['sessionId'] == id &&
                v['state']['manualUnread'] == flag,
          )
          .timeout(const Duration(seconds: 7));
      await c.rpc.call('sessionStatus/mark', {
        'sessionId': id,
        'action': flag
            ? {'type': 'unread'}
            : {'type': 'read', 'throughTurn': 0},
      });
      await ack;
      if (args.contains('--plugin') || together != null) {
        final unreadPage = await page(tab: 'unread');
        if (unreadPage.unread != (flag ? 1 : 0) ||
            unreadPage.rows.isNotEmpty != flag) {
          throw StateError('incorrect unread page');
        }
      }
    }
    stdout.writeln('sessionStatus/follow and sessionStatus/mark OK');
    if (together != null) {
      final route = Together(
        (method, args) => c.rpc.call(method, args, const Duration(seconds: 8)),
      );
      final check = await c.projections(id);
      if (check?.values['tideLinks'] is! List) {
        throw StateError('No tideLinks projection');
      }
      stdout.writeln('Tide session tags present in full projection.');
      final list = (await c.listSessions()).firstWhere(
        (s) => s.sessionId == id,
      );
      stdout.writeln(
        'Link tags in summary: ${list.projections.values.containsKey("tideLinks")}',
      );
      final available = (await route.read(id))?.available;
      stdout.writeln('Together providers: $available');
      for (final name in ['codex', 'antigravity', 'dsh']) {
        final result = await route.select(id, name);
        if (result.agent != name) throw StateError('unexpected agent');
        stdout.writeln('DSH-Tide selected and confirmed $name');
      }
      final catalog = LaunchModel.external(
        'codex',
        await c.rpc.call('tideMobile/models', {
          'request': {'engine': 'codex', 'refresh': true},
        }, const Duration(seconds: 20)),
      );
      if (catalog.length != 1 ||
          catalog.single.id != 'tide-fixture-model' ||
          catalog.single.name != 'Tide Fixture') {
        throw StateError('unexpected Together metadata');
      }
      stdout.writeln(
        'Together catalog and visibility with isolated fixture CLI OK',
      );
      final chosen = await route.select(id, 'codex', model: catalog.single.id);
      if (chosen.model != 'tide-fixture-model' ||
          (await page()).rows.single.raw['engine'] != 'codex') {
        throw StateError('wrong Together model or stale engine');
      }
      final reset = await route.select(id, 'codex', reset: true);
      if (reset.model != null || reset.agent != 'codex') {
        throw StateError('Default not restored');
      }
      stdout.writeln('Existing Together session model reset OK');
      await route.select(id, 'dsh');
      stdout.writeln(
        'Together model selection and page engine read-back OK. No prompt sent.',
      );
      // Synthetic binding in the session we just created inside systemTemp.
      // No model invocation and no reference to any personal session.
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
        throw StateError('unexpected session id');
      }
      final fixtureFile = File(
        '${home.path}/federated-harness/sessions/$id/state.v1.json',
      );
      final doc =
          jsonDecode(await fixtureFile.readAsString()) as Map<String, dynamic>;
      if (doc['dshSessionId'] != id) throw StateError('unexpected owner');
      doc['bindings'] = {
        'codex': {
          'nativeSessionId': 'test-only-thread',
          'cursor': 0,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      };
      await fixtureFile.writeAsString(jsonEncode(doc), flush: true);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      final links = readTags((await c.projections(id))?.values['tideLinks']);
      if (links == null ||
          links.length != 1 ||
          links.single != bindingTag('codex', 'test-only-thread')) {
        throw StateError('binding mismatch');
      }
      final updatedList = (await c.listSessions()).firstWhere(
        (row) => row.sessionId == id,
      );
      final summary = readTags(updatedList.projections.values['tideLinks']);
      if (summary == null || !summary.contains(links.single)) {
        throw StateError('stale list');
      }
      stdout.writeln(
        'Native binding matched in list and detail; no raw identifiers published.',
      );
    }
    if (remote != null) {
      final target = (await c.createSession(workspaceId: workspace)).sessionId;
      trigger.writeAsStringSync(target);
      for (var i = 0; i < 40 && !resultFile.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (!resultFile.existsSync()) throw StateError('Test session not loaded');
      final event = jsonDecode(resultFile.readAsStringSync()) as Map;
      if (event['error'] != null) {
        throw StateError('Fixture: ${event['error']}');
      }
      final history = await c.history(
        target,
        throughSeq: event['seq'] as int,
        maxMessages: 1,
      );
      final input = history.events.whereType<r.UserMessageEvent>().single;
      final ref = input.message.parts.whereType<r.FilePart>().single.attachment;
      final live = await c
          .watch(target)
          .firstWhere((e) => e is r.SessionSnapshotEvent)
          .timeout(const Duration(seconds: 8));
      final view = r.ChatTranscript()..apply(live);
      if (view.items
              .whereType<r.UserChatItem>()
              .single
              .files
              .single
              .attachmentId !=
          ref.attachmentId) {
        throw StateError('File did not reach the chat');
      }
      if (ref.name != '测试资料.txt' || !input.isHumanPrompt) {
        throw StateError('upload metadata');
      }
      stdout.writeln('SDK parsed the uploaded file from DSH event history');
      final file = SessionFile.uploaded(event['seq'] as int, 0, ref);
      var chunks = 0;
      final saved = await FileTransfer(
        c,
        target,
        file,
      ).fetch(root, (_, _) => chunks++);
      if (chunks < 3 || await saved.readAsString() != 'fixture-' * 70000) {
        throw StateError('Incorrect download');
      }
      stdout.writeln(
        'Session upload verified, $chunks chunks, ${ref.bytes} bytes',
      );
      final original = await File(
        '${root.path}/tide-sample.txt',
      ).writeAsString('test workspace read');
      final copy = await FileTransfer(
        c,
        target,
        SessionFile.workspace('tide-sample.txt'),
      ).fetch(root, (_, _) {});
      if (await copy.readAsString() != await original.readAsString()) {
        throw StateError('Workspace delivery corrupted');
      }
      stdout.writeln('Real workspace download verified');
    }
    if (args.contains('--plugin')) {
      final http = HttpClient();
      try {
        final req = await http.openUrl(
          'HEAD',
          parsed.baseUri.resolve('/tide/download/android'),
        );
        req.headers.set(
          'Cookie',
          (c.carrier as r.DshHttpCarrier).connection.cookie!.header,
        );
        final res = await req.close();
        await res.drain<void>();
        stdout.writeln(
          'Authenticated plugin download HEAD ${res.statusCode} ${res.contentLength}',
        );
        if (res.statusCode != 200 || res.contentLength < 1000000) {
          throw StateError('download unavailable');
        }
      } finally {
        http.close(force: true);
      }
    }
  } catch (e) {
    if (e is Issue) stderr.writeln(e.message);
    if (e is r.DshRemoteException) stderr.writeln(e.message);
    stderr.writeln(
      'Failed: ${e.runtimeType} ${e is r.DshRemoteException
          ? e.code
          : e is StateError
          ? e.message
          : ""}',
    );
    exitCode = 1;
  } finally {
    await client?.close();
    proc.kill(ProcessSignal.sigterm);
    await proc.exitCode.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        proc.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    if (notes.isNotEmpty) stderr.writeln(notes.join('\n'));
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}
