import 'dart:async';
import 'dart:io';
import 'webrtc_peer.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'connect.dart';
import 'entrance.dart';
import 'device.dart';
import 'desk.dart';
import 'alerts.dart';
import 'style.dart';
import 'demo.dart';
import 'home.dart';
import 'host_preferences.dart';
import 'network_wakeup.dart';
import 'file_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final file in [
      'LICENSE',
      'AGENT_NOTICES.md',
      'TOGETHER_LICENSE',
      'WEBRTC_LICENSE',
    ]) {
      final data = await rootBundle.loadString('assets/$file');
      yield LicenseEntryWithLineBreaks([
        switch (file) {
          'LICENSE' => appName,
          'WEBRTC_LICENSE' => 'WebRTC SDK',
          _ => 'DSH Together · Agent 图标',
        },
      ], data);
    }
  });
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const TideApp());
  unawaited(maintainFileCache());
}

class TideApp extends StatelessWidget {
  const TideApp({super.key, this.start});
  final Widget? start;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: appName,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    highContrastTheme: theme(Brightness.light, highContrast: true),
    highContrastDarkTheme: theme(Brightness.dark, highContrast: true),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (ctx, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: tideBars(Theme.of(ctx).brightness),
      child: ColoredBox(
        color: Theme.of(ctx).colorScheme.surface,
        child: child!,
      ),
    ),
    home: start ?? const Gate(),
  );
}

class Vault implements r.SecretStore {
  static const store = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  @override
  Future<String?> read(String key) => store.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      store.write(key: key, value: value);
  @override
  Future<void> delete(String key) => store.delete(key: key);
}

class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  static const _network = MethodChannel('cn.idealclover.tide/network');
  late final _networkWakeup = NetworkWakeup(({required changed}) {
    if (!mounted) return;
    final current = desk;
    if (current != null) {
      unawaited(current.resume(networkChanged: changed));
    } else if (changed) {
      // Initial connection has no Desk until the first ready event.
      account?.networkChanged();
    }
  });
  bool foreground = true;
  final r.SecretStore vault = harmony ? HarmonyVault() : Vault();
  final server = TextEditingController(text: r.defaultRemoteServer.origin);
  final email = TextEditingController(), password = TextEditingController();
  r.RemoteAccount? account;
  r.RemotePairing? pairing;
  r.RemoteLogin? login;
  List<r.RemoteHost>? hosts;
  Desk? desk;
  String? step, error;
  bool manual = false;
  bool _linking = false;
  bool _firstPage = false;
  bool get loading => step != null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _network.setMethodCallHandler((call) async {
      if (mounted && call.method == 'changed') _networkWakeup.changed();
    });
    if (const bool.fromEnvironment('TIDE_PREVIEW')) {
      desk = SampleDesk(signOut: leave);
    } else {
      _linking = true;
      run('正在连接', () async {
        final location = await vault.read('kite.origin');
        if (location == null) return;
        server.text = location;
        final a = await open(location);
        if (await a.currentUser() == null) {
          manual = true;
          return;
        }
        await choose(a, preferred: await vault.read('kite.last'));
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _networkWakeup.dispose();
    _network.setMethodCallHandler(null);
    desk?.dispose();
    login?.cancel();
    pairing?.cancel();
    account?.close();
    server.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (pairing != null) pairing!.paused = state != AppLifecycleState.resumed;
    foreground = state == AppLifecycleState.resumed;
    desk?.setForeground(foreground);
    _networkWakeup.visibility(foreground);
  }

  void update() {
    if (mounted) setState(() {});
  }

  Future<void> run(String name, Future<void> Function() fn) async {
    if (loading) return;
    step = name;
    error = null;
    update();
    try {
      await fn();
    } catch (e) {
      error = explain(e);
    } finally {
      _linking = false;
      step = null;
      pairing = null;
      login = null;
      update();
    }
  }

  Future<r.RemoteAccount> open(String url) async {
    final origin = r.normalizeServerUrl(url);
    if (account?.serverUrl.origin == origin.origin) return account!;
    await account?.close();
    return account = r.RemoteAccount(
      secrets: vault,
      serverUrl: origin,
      deviceName:
          '潮信 · ${harmony
              ? "HarmonyOS"
              : Platform.isIOS
              ? "iPhone"
              : "Android"}',
      platform: harmony
          ? 'dsh-app-ohos'
          : Platform.isIOS
          ? 'dsh-app-ios'
          : 'dsh-app-android',
      compactHistory: true,
      allowLanRetry: () => mounted && foreground && !harmony,
      directTimeout: const Duration(seconds: 4),
      iceServersTimeout: const Duration(seconds: 5),
      peerConnector: harmony ? null : flutterPeerConnector,
    );
  }

  Future<void> leave(bool revoke) async {
    final old = desk;
    if (old == null) return;
    if (!old.demo) {
      if (revoke) {
        await account!.logout();
        await vault.delete('kite.origin');
        unawaited(maintainFileCache(clear: true));
      } else {
        await account!.disconnectHost(old.host!.id);
      }
      await vault.delete('kite.last');
      await old.alerts?.clearDelivered();
    }
    if (!mounted) return;
    old.removeListener(_loaded);
    _firstPage = false;
    desk = null;
    error = null;
    if (revoke) hosts = null;
    update();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old.dispose();
    });
    if (!old.demo && !revoke) await run('正在查找电脑', () => choose(account!));
  }

  Future<void> choose(r.RemoteAccount a, {String? preferred}) async {
    _linking = true;
    step = '正在查找电脑';
    manual = false;
    password.clear();
    hosts = [];
    update();
    await vault.write('kite.origin', a.serverUrl.origin);
    hosts = await a.listHosts();
    final last = hosts!.where((h) => h.id == preferred).firstOrNull;
    if (last != null && last.online && last.trust == r.RemoteHostTrust.pinned) {
      await connect(last);
    }
  }

  Future<void> connect(r.RemoteHost h) async {
    final a = account!;
    _linking = true;
    step = '正在连接';
    update();
    final c = await a.connectHost(
      h,
      healthInterval: const Duration(seconds: 12),
      healthTimeout: const Duration(seconds: 4),
      muxOptions: const r.MuxOptions(
        readyTimeout: Duration(seconds: 9),
        retryCaps: [
          Duration(milliseconds: 350),
          Duration(milliseconds: 900),
          Duration(seconds: 2),
          Duration(seconds: 4),
          Duration(seconds: 6),
        ],
      ),
      confirmNewHost: (host) async {
        if (!mounted || host.fingerprint == null) return false;
        return confirmDestination(
          context,
          address: a.serverUrl.origin,
          name: host.name,
          fingerprint: host.fingerprint,
        );
      },
    );
    if (!mounted) {
      await c.close();
      return;
    }
    try {
      await vault.write('kite.last', h.id);
    } catch (_) {
      await c.close();
      rethrow;
    }
    // Retain existing host pins and device identities when upgrading.
    final key =
        'tide.copies.${Uri.encodeComponent(a.serverUrl.origin)}.${h.id}';
    var extras = false, split = true;
    TideAlerts? alerts;
    HostPreferences? preferences;
    String? lastWorkspace;
    try {
      final user = await a.currentUser();
      if (user != null) preferences = HostPreferences(vault, user, h);
    } catch (_) {}
    if (preferences != null) {
      try {
        lastWorkspace = await preferences.readWorkspace();
      } catch (_) {}
      try {
        alerts = await TideAlerts.connect(preferences);
      } catch (_) {}
    }
    try {
      extras = await vault.read(key) == 'true';
      split = await vault.read('tide.layout') != 'full';
    } catch (_) {}
    if (!mounted) {
      await c.close();
      return;
    }
    _firstPage = true;
    desk = Desk(
      h.name,
      client: c,
      alerts: alerts,
      host: h,
      attachmentScope: preferences?.scope,
      account: a,
      signOut: leave,
      showExtra: extras,
      saveExtra: (v) => vault.write(key, v.toString()),
      splitPreferred: split,
      saveSplit: (v) => vault.write('tide.layout', v ? 'split' : 'full'),
      lastWorkspace: lastWorkspace,
      saveWorkspace: preferences?.saveWorkspace,
    );
    unawaited(alerts?.attach());
    desk!
      ..setForeground(foreground)
      ..addListener(_loaded)
      ..start();
  }

  void _loaded() {
    final current = desk;
    if (current == null ||
        (current.loading && current.online && current.problem == null)) {
      return;
    }
    current.removeListener(_loaded);
    _firstPage = false;
    update();
  }

  Future<void> pair(String text) => run('正在核对配对信息', () async {
    final scan = r.parsePairingScan(text.trim());
    if (hosts != null && account?.serverUrl.origin != scan.origin.origin) {
      throw const Issue('这不是当前服务器上的配对码。请核对电脑的 Remote 地址。');
    }
    if (!await confirmDestination(context, address: scan.origin.origin)) return;
    final a = await open(scan.origin.origin);
    final offer = await a.resolvePairing(scan);
    if (!mounted) return;
    if (!await confirmDestination(
      context,
      address: scan.origin.origin,
      name: offer.host.name,
      fingerprint: offer.host.fingerprint,
    )) {
      return;
    }
    final claim = await a.claimPairing(offer);
    pairing = claim;
    step = '等待电脑确认';
    update();
    final result = await claim.result;
    pairing = null;
    await choose(a, preferred: result.host.deviceId);
  });
  Future<void> signIn(bool browser) => run('正在登录 Remote', () async {
    final a = await open(server.text.trim());
    if (await a.currentUser() == null) {
      if (browser) {
        final providers = (await a.loginProviders())
            .where((p) => p.supportsQrLogin)
            .toList();
        if (providers.isEmpty) throw const Issue('服务器没有提供网页登录，请用账号和密码。');
        if (!mounted) return;
        final provider = providers.length == 1
            ? providers.first
            : await sheet<r.OAuthProvider>(
                context,
                Builder(
                  builder: (ctx) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Section('登录方式'),
                      for (final p in providers)
                        ListTile(
                          title: Text(p.displayName),
                          onTap: () => Navigator.pop(ctx, p),
                        ),
                    ],
                  ),
                ),
              );
        if (provider == null) return;
        final pending = await a.startLogin(providerId: provider.id);
        login = pending;
        step = '请在浏览器里完成登录';
        update();
        final result = pending.result;
        unawaited(result.then<void>((_) {}, onError: (Object _) {}));
        if (pending.loginUrl.scheme != 'https' ||
            !await openExternal(pending.loginUrl)) {
          pending.cancel();
          throw const Issue('无法打开安全登录页面，请检查服务器。');
        }
        await result;
        login = null;
      } else {
        if (email.text.trim().isEmpty || password.text.isEmpty) {
          throw const Issue('请输入 Remote 账号和密码。');
        }
        if (a.serverUrl.scheme != 'https') {
          throw const Issue('密码登录需要 HTTPS 地址。');
        }
        await a.loginWithPassword(email.text.trim(), password.text);
      }
    }
    await choose(a);
  });
  bool importing = false;
  Future<void> scan(ImportMethod method) async {
    if (importing || loading) return;
    importing = true;
    try {
      final result = await readCode(context, method);
      if (result != null && mounted) await pair(result);
    } on PlatformException {
      error = '无法访问照片，请检查系统权限，或选择粘贴链接。';
    } catch (e) {
      error = explain(e);
    } finally {
      importing = false;
      update();
    }
  }

  void back() {
    FocusManager.instance.primaryFocus?.unfocus();
    password.clear();
    setState(() {
      manual = false;
      error = null;
    });
  }

  Future<void> logout() async {
    if (!await ask(
      context,
      '退出 Remote？',
      '将注销本机设备。下次连接需要重新登录或配对。',
      '退出',
      danger: true,
    )) {
      return;
    }
    await run('正在退出', () async {
      await account!.logout();
      await vault.delete('kite.origin');
      await vault.delete('kite.last');
      hosts = null;
    });
  }

  Widget machines(BuildContext ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 18),
      const Align(alignment: Alignment.centerLeft, child: TideMark(size: 46)),
      const SizedBox(height: 20),
      Section(
        '选择电脑',
        end: IconButton(
          tooltip: '刷新设备',
          icon: const Icon(CupertinoIcons.refresh),
          onPressed: () => run('正在查找电脑', () => choose(account!)),
        ),
      ),
      Text(account!.serverUrl.origin, style: ctx.t.bodySmall),
      const SizedBox(height: 18),
      if (error != null) Hint(error!, error: true),
      if (hosts!.isEmpty && error == null)
        const Hint('没有找到电脑。请确认账号相同，并在 DSH Remote 中打开主机模式。'),
      for (final h in hosts!) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            CupertinoIcons.desktopcomputer,
            color: h.online ? ctx.c.primary : ctx.c.onSurfaceVariant,
          ),
          title: Text(h.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            !h.online
                ? '离线'
                : h.trust == r.RemoteHostTrust.keyChanged
                ? '身份已改变，请核对并重新配对'
                : '在线 · ${h.platform}',
          ),
          enabled: h.online && h.trust != r.RemoteHostTrust.keyChanged,
          onTap: () => run('正在连接', () => connect(h)),
          trailing: const Icon(CupertinoIcons.chevron_right, size: 16),
        ),
        const Divider(),
      ],
      const SizedBox(height: 16),
      if (hosts!.isEmpty ||
          hosts!.any((e) => e.trust == r.RemoteHostTrust.keyChanged))
        FilledButton.icon(
          icon: const Icon(CupertinoIcons.qrcode_viewfinder),
          label: const Text('重新配对电脑'),
          onPressed: () async {
            final choice = await sheet<ImportMethod>(
              ctx,
              Builder(
                builder: (sheetCtx) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Section('重新配对'),
                    const Hint('请从电脑上的 Remote 生成新码，再次核对电脑名称和指纹。'),
                    for (final item in ImportMethod.values)
                      ListTile(
                        title: Text(switch (item) {
                          ImportMethod.scan => '扫描配对码',
                          ImportMethod.gallery => '从相册导入',
                          ImportMethod.paste => '粘贴链接',
                        }),
                        onTap: () => Navigator.pop(sheetCtx, item),
                      ),
                  ],
                ),
              ),
            );
            if (choice != null && mounted) await scan(choice);
          },
        ),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: logout, child: const Text('退出账号')),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final current = desk;
    final status = _firstPage
        ? '正在同步会话'
        : _linking
        ? '正在连接'
        : null;
    return TideEntrance(
      status: status,
      child: current != null
          ? Home(key: ObjectKey(current), desk: current)
          : _linking
          ? const PopScope(canPop: false, child: SizedBox.expand())
          : _accountPage(context),
    );
  }

  Widget _accountPage(BuildContext context) {
    final Widget page;
    if (loading) {
      page = ProgressPage(
        step!,
        key: ValueKey(pairing == null ? 'loading' : 'pair'),
        pairing: pairing,
        cancel: (login != null || pairing != null)
            ? () {
                login?.cancel();
                pairing?.cancel();
              }
            : null,
      );
    } else if (hosts != null) {
      page = KeyedSubtree(
        key: const ValueKey('hosts'),
        child: machines(context),
      );
    } else if (manual) {
      page = AccountForm(
        server: server,
        email: email,
        password: password,
        submit: signIn,
        back: back,
        error: error,
      );
    } else {
      page = Welcome(
        choose: scan,
        demo: () => setState(() {
          error = null;
          desk = SampleDesk(signOut: leave);
        }),
        login: () => setState(() {
          manual = true;
          error = null;
        }),
        error: error,
      );
    }
    return PopScope(
      canPop: !manual && !loading,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && manual && !loading) back();
      },
      child: Scaffold(
        body: SafeArea(
          child: centered(
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
              child: WaveSwitch(child: page),
            ),
            width: 500,
          ),
        ),
      ),
    );
  }
}
