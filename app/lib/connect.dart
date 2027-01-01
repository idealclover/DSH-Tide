import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'about.dart';
import 'style.dart';
import 'desk.dart';
import 'device.dart';

enum ImportMethod { scan, gallery, paste }

Future<String?> readCode(BuildContext ctx, ImportMethod method) async {
  if (harmony && method != ImportMethod.paste) {
    final value = await tideDevice.invokeMethod<String>(
      method == ImportMethod.scan ? 'scan' : 'decode',
    );
    if (value == '') throw const Issue('没有识别到配对码，请换一张图片。');
    return value;
  }
  switch (method) {
    case ImportMethod.scan:
      return ctx.push<String>(const Scanner());
    case ImportMethod.paste:
      return sheet<String>(ctx, const PasteLink());
    case ImportMethod.gallery:
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (photo == null) return null;
      return inspectImage(photo.path);
  }
}

Future<String> inspectImage(String path) async {
  final camera = MobileScannerController(autoStart: false);
  try {
    final frame = await camera.analyzeImage(
      path,
      formats: const [BarcodeFormat.qrCode],
    );
    for (final code in frame?.barcodes ?? <Barcode>[]) {
      if (code.rawValue == null) continue;
      try {
        r.parsePairingScan(code.rawValue!);
        return code.rawValue!;
      } on r.PairingException {
        continue;
      }
    }
    throw const Issue('没找到 Remote 配对码，请选择包含完整二维码的截图。');
  } on UnsupportedError {
    throw const Issue('当前设备不支持从图片识别二维码，请粘贴配对链接。');
  } on MobileScannerBarcodeException {
    throw const Issue('图片中未找到二维码，请换一张清晰截图。');
  } on MobileScannerException {
    throw const Issue('无法识别这张图片，请换一张清晰的截图，或粘贴配对链接。');
  } finally {
    await camera.dispose();
  }
}

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  bool done = false;
  final controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  String? warning;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void capture(BarcodeCapture cap) {
    if (!mounted || done) return;
    for (final item in cap.barcodes) {
      final value = item.rawValue;
      if (value == null) continue;
      try {
        r.parsePairingScan(value);
      } on r.PairingException {
        continue;
      }
      done = true;
      HapticFeedback.selectionClick();
      Navigator.pop(context, value);
      return;
    }
    setState(() => warning = '这不是 Remote 配对码，请换一个二维码。');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('扫描配对码')),
    body: SafeArea(
      child: centered(
        Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: MobileScanner(
                    controller: controller,
                    onDetect: capture,
                    errorBuilder: (ctx, _) => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(25),
                        child: Text('无法使用相机。请在系统设置中允许相机权限，或返回后选择从相册导入。'),
                      ),
                    ),
                    overlayBuilder: (ctx, box) => Center(
                      child: FractionallySizedBox(
                        widthFactor: .76,
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white, width: 2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 15),
              child: Hint(
                warning ?? '请对准电脑上 DSH Remote 生成的二维码。',
                error: warning != null,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PasteLink extends StatefulWidget {
  const PasteLink({super.key});
  @override
  State<PasteLink> createState() => _PasteLinkState();
}

class _PasteLinkState extends State<PasteLink> {
  final text = TextEditingController();
  String? error;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void submit() {
    try {
      r.parsePairingScan(text.text.trim());
      Navigator.pop(context, text.text.trim());
    } on r.PairingException catch (e) {
      setState(() => error = explain(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Section('导入配对链接'),
      const Hint('使用 Remote 生成的完整配对链接或配对信息。请勿粘贴密码。'),
      TextField(
        controller: text,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: true,
        onChanged: (_) {
          if (error != null) setState(() => error = null);
        },
        onSubmitted: (_) => submit(),
        decoration: InputDecoration(
          hintText: '粘贴配对链接',
          suffixIcon: IconButton(
            tooltip: '从剪贴板粘贴',
            icon: const Icon(CupertinoIcons.doc_on_clipboard),
            onPressed: () async {
              final data = await Clipboard.getData(Clipboard.kTextPlain);
              if (mounted) {
                setState(() {
                  text.text = data?.text ?? '';
                  error = text.text.isEmpty ? '剪贴板没有文字。' : null;
                });
              }
            },
          ),
        ),
      ),
      if (error != null) Hint(error!, error: true),
      const SizedBox(height: 15),
      FilledButton(onPressed: submit, child: const Text('核对服务器')),
    ],
  );
}

Future<bool> confirmDestination(
  BuildContext context, {
  required String address,
  String? name,
  String? fingerprint,
}) async =>
    await sheet<bool>(
      context,
      Builder(
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              name == null
                  ? CupertinoIcons.globe
                  : CupertinoIcons.desktopcomputer,
              size: 42,
              color: ctx.c.primary,
            ),
            const SizedBox(height: 14),
            Text(
              name == null ? '确认服务器' : '确认电脑身份',
              style: ctx.t.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            if (name != null)
              Text(
                name,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: ctx.t.titleMedium,
                textAlign: TextAlign.center,
              ),
            Text(address, textAlign: TextAlign.center, style: ctx.t.bodyLarge),
            if (fingerprint != null) ...[
              const SizedBox(height: 16),
              Text('设备指纹', style: ctx.t.bodySmall),
              const SizedBox(height: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: ctx.c.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: SelectableText(
                    fingerprint.replaceAllMapped(
                      RegExp(r'[a-fA-F0-9]{8}(?=[a-fA-F0-9])'),
                      (m) => '${m.group(0)} ',
                    ),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            ],
            Hint(
              name == null
                  ? '请与电脑上的 Remote 服务器地址核对。确认后才会将配对请求发到这里。'
                  : '请在电脑上核对名称和指纹，确认属于你的设备后再继续。',
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(name == null ? '继续' : '确认并连接'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    ) ??
    false;

class Welcome extends StatelessWidget {
  const Welcome({
    super.key,
    required this.choose,
    required this.demo,
    required this.login,
    this.error,
  });
  final ValueChanged<ImportMethod> choose;
  final VoidCallback demo, login;
  final String? error;
  @override
  Widget build(BuildContext context) {
    final ctx = context;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InkWell(
              onTap: () => ctx.push(const AboutTide()),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    const TideMark(size: 34),
                    const SizedBox(width: 9),
                    Text('潮信', style: ctx.t.titleLarge),
                  ],
                ),
              ),
            ),
            const Spacer(),
            TextButton(onPressed: demo, child: const Text('离线体验')),
          ],
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: const AspectRatio(aspectRatio: 1.70, child: Coast()),
        ),
        const SizedBox(height: 25),
        Text(
          '连接你的电脑',
          style: ctx.t.headlineMedium!.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 26,
          ),
        ),
        const SizedBox(height: 9),
        Text(
          '在电脑的 DSH Remote 插件中，打开「DSH Go」配对页并生成二维码。',
          style: ctx.t.bodyMedium!.copyWith(color: ctx.c.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          icon: const Icon(CupertinoIcons.qrcode_viewfinder, size: 21),
          onPressed: () => choose(ImportMethod.scan),
          label: const Text('扫描配对码'),
        ),
        const SizedBox(height: 11),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: () => choose(ImportMethod.gallery),
                icon: const Icon(CupertinoIcons.photo, size: 18),
                label: const Text('从相册导入'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: () => choose(ImportMethod.paste),
                icon: const Icon(CupertinoIcons.link, size: 19),
                label: const Text('粘贴链接'),
              ),
            ),
          ],
        ),
        if (error != null) Hint(error!, error: true),
        const SizedBox(height: 16),
        TextButton(onPressed: login, child: const Text('使用 Remote 账号登录')),
        Text(
          '电脑已登录或使用自建服务器时，推荐此方式。',
          style: ctx.t.bodySmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class AccountForm extends StatefulWidget {
  const AccountForm({
    super.key,
    required this.server,
    required this.email,
    required this.password,
    required this.submit,
    required this.back,
    this.error,
  });
  final TextEditingController server, email, password;
  final ValueChanged<bool> submit;
  final VoidCallback back;
  final String? error;
  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  bool browser = true, visible = false;
  @override
  void initState() {
    super.initState();
    browser = widget.email.text.isEmpty && widget.password.text.isEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: widget.back,
                tooltip: '返回',
                icon: const Icon(CupertinoIcons.back),
              ),
              const Spacer(),
              const TideMark(size: 33),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            '登录 Remote',
            style: ctx.t.headlineSmall!.copyWith(fontWeight: FontWeight.bold),
          ),
          const Hint('与电脑使用相同的服务器和账号。成功登录后，选择要连接的电脑。'),
          const SizedBox(height: 13),
          TextField(
            controller: widget.server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: '服务器地址',
              prefixIcon: const Icon(CupertinoIcons.globe, size: 21),
              suffixIcon: IconButton(
                onPressed: () =>
                    widget.server.text = r.defaultRemoteServer.origin,
                tooltip: '恢复默认地址',
                icon: const Icon(CupertinoIcons.refresh, size: 18),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('浏览器登录')),
              ButtonSegment(value: false, label: Text('密码登录')),
            ],
            showSelectedIcon: false,
            selected: {browser},
            onSelectionChanged: (value) =>
                setState(() => browser = value.first),
          ),
          const SizedBox(height: 18),
          motionSize(
            ctx,
            alignment: Alignment.topCenter,
            child: browser
                ? const Hint('在浏览器中授权后，返回潮信即可继续。')
                : Column(
                    children: [
                      TextField(
                        controller: widget.email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '邮箱',
                          prefixIcon: Icon(CupertinoIcons.mail, size: 20),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: widget.password,
                        obscureText: !visible,
                        enableSuggestions: false,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => widget.submit(false),
                        decoration: InputDecoration(
                          labelText: '密码',
                          prefixIcon: const Icon(CupertinoIcons.lock, size: 20),
                          suffixIcon: IconButton(
                            tooltip: visible ? '隐藏密码' : '显示密码',
                            icon: Icon(
                              visible
                                  ? CupertinoIcons.eye_slash
                                  : CupertinoIcons.eye,
                              size: 20,
                            ),
                            onPressed: () => setState(() => visible = !visible),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (widget.error != null) Hint(widget.error!, error: true),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => widget.submit(browser),
            child: Text(browser ? '选择登录方式' : '登录并查找电脑'),
          ),
        ],
      ),
    );
  }
}

class ProgressPage extends StatefulWidget {
  const ProgressPage(this.message, {super.key, this.pairing, this.cancel});
  final String message;
  final r.RemotePairing? pairing;
  final VoidCallback? cancel;
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    if (widget.pairing != null) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctx = context, p = widget.pairing;
    final seconds =
        p?.codeExpiresAt.difference(DateTime.now()).inSeconds.clamp(0, 86400) ??
        0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 56),
        const Center(child: TideActivity(markSize: 68)),
        const SizedBox(height: 22),
        Text(
          p == null ? widget.message : '在电脑上输入验证码',
          textAlign: TextAlign.center,
          style: ctx.t.titleLarge,
        ),
        if (p != null) ...[
          const SizedBox(height: 24),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${p.verificationCode.substring(0, 4)}  ${p.verificationCode.substring(4)}',
              textAlign: TextAlign.center,
              style: ctx.t.displaySmall!.copyWith(
                color: ctx.c.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
                letterSpacing: 3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '仅限本人使用 · 剩余 $seconds 秒',
            textAlign: TextAlign.center,
            style: ctx.t.bodySmall,
          ),
        ],
        const SizedBox(height: 25),
        if (widget.cancel != null)
          TextButton(onPressed: widget.cancel, child: const Text('取消')),
      ],
    );
  }
}
