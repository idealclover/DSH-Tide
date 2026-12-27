import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'style.dart';

const acknowledgementLinks = {
  'DeepSeek Harness': 'https://github.com/deepseek-ai/deepseek-harness',
  'DSH Remote': 'https://github.com/liguobao/ds-harness-remote',
  'DSH Together': 'https://github.com/shkzhang/dsh-together',
  'DSH Go': 'https://github.com/ccch1mneyyy/dsh-go',
};
const authorLinks = {
  '个人主页': 'https://idealclover.cn/',
  '博客': 'https://idealclover.top/',
  'GitHub': 'https://github.com/idealclover',
  '邮箱': 'mailto:idealclover@163.com',
};
const supportPage = 'https://donate.idealclover.cn/';

class AboutTide extends StatefulWidget {
  const AboutTide({super.key, this.openLink});
  final Future<bool> Function(Uri)? openLink;
  @override
  State<AboutTide> createState() => _AboutTideState();
}

class _AboutTideState extends State<AboutTide> {
  bool? night;
  String version = '0.6.0';
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => version = info.version);
      }
    } on Object {
      /* Preview. */
    }
  }

  Future<void> visit(String url) async {
    final uri = Uri.parse(url);
    try {
      if (await (widget.openLink?.call(uri) ??
          launchUrl(uri, mode: LaunchMode.externalApplication))) {
        return;
      }
    } on Object {
      /* Show the link without rewriting the clipboard. */
    }
    if (!mounted) return;
    final value = uri.scheme == 'mailto' ? uri.path : url;
    await sheet(
      context,
      Builder(
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Section(uri.scheme == 'mailto' ? '邮箱地址' : '未能打开链接'),
            const SizedBox(height: 12),
            SelectableText(value),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: value));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(CupertinoIcons.doc_on_doc, size: 16),
              label: const Text('复制地址'),
            ),
          ],
        ),
      ),
    );
  }

  Widget introduction(BuildContext ctx) {
    final dusk = night ?? ctx.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: dusk ? '切换到白天' : '切换到夜晚',
          child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => night = !dusk);
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: AspectRatio(
                aspectRatio: 2.48,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedSwitcher(
                      duration: ctx.motion(480),
                      child: Coast(key: ValueKey(dusk), night: dusk),
                    ),
                    Positioned(
                      top: 9,
                      right: 10,
                      child: CircleAvatar(
                        backgroundColor: Colors.black26,
                        radius: 14,
                        child: Icon(
                          dusk
                              ? CupertinoIcons.sun_max
                              : CupertinoIcons.moon_stars,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const TideMark(size: 44),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('潮信', style: ctx.t.titleLarge),
                  Text('DSH-Tide  ·  v$version', style: ctx.t.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        Text(
          '把正在做的事留在电脑上，',
          style: ctx.t.bodyMedium!.copyWith(
            height: 1.45,
            fontSize: 13.5,
            color: ctx.c.onSurfaceVariant,
          ),
        ),
        Text(
          '把需要你的一刻带在身边。',
          style: ctx.t.bodyMedium!.copyWith(
            height: 1.48,
            fontSize: 13.5,
            color: ctx.c.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        Material(
          color: ctx.c.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 11, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const CircleAvatar(
                      radius: 19,
                      backgroundImage: AssetImage('assets/author.png'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('翠翠', style: ctx.t.titleMedium),
                          Text('@idealclover', style: ctx.t.bodySmall),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(CupertinoIcons.heart_fill, size: 16),
                      onPressed: () => visit(supportPage),
                      style: FilledButton.styleFrom(
                        backgroundColor: ctx.honey,
                        foregroundColor: ctx.amber,
                        minimumSize: const Size(66, 39),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      label: const Text(
                        '打赏',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                const Divider(),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    for (final e in authorLinks.entries)
                      TextButton(
                        onPressed: () => visit(e.value),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          minimumSize: const Size(44, 44),
                        ),
                        child: Text(
                          e.key,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget resources(BuildContext ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('特别鸣谢', style: ctx.t.titleMedium),
      const SizedBox(height: 3),
      for (final e in acknowledgementLinks.entries)
        InkWell(
          onTap: () => visit(e.value),
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Icon(Icons.circle, size: 6, color: ctx.c.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    e.key,
                    style: ctx.t.bodyMedium!.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(
                  CupertinoIcons.arrow_up_right,
                  size: 16,
                  color: ctx.c.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      const Divider(height: 16),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          TextButton.icon(
            onPressed: () => sheet(
              ctx,
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Section('连接与隐私'),
                  Hint(
                    '潮信通过 DSH Remote 与选中的电脑加密通信。可用时使用局域网或 P2P 直连，也可经 TURN 或 Relay 中继。首页显示实际连接方式。',
                  ),
                  Hint('设备凭据和指纹保存在系统安全存储中。草稿仅在当前连接的内存里保留。相机和相册仅用于识别你提供的配对码。'),
                  Hint('阅读记录由电脑维护。打赏和致谢链接在外部应用打开。'),
                ],
              ),
            ),
            icon: const Icon(CupertinoIcons.lock_shield, size: 17),
            label: const Text('连接与隐私'),
          ),
          TextButton.icon(
            onPressed: () => showLicensePage(
              context: ctx,
              applicationName: appName,
              applicationVersion: version,
              applicationIcon: const TideMark(size: 52),
              applicationLegalese: 'GNU AGPL v3',
            ),
            icon: const Icon(CupertinoIcons.doc_text, size: 17),
            label: const Text('开源许可'),
          ),
        ],
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('关于潮信')),
    body: SafeArea(
      child: centered(
        LayoutBuilder(
          builder: (ctx, box) {
            final wide = box.maxWidth >= 690;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                wide ? 26 : 18,
                6,
                wide ? 26 : 18,
                18,
              ),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 11, child: introduction(ctx)),
                        const SizedBox(width: 35),
                        Expanded(flex: 9, child: resources(ctx)),
                      ],
                    )
                  : Column(
                      children: [
                        introduction(ctx),
                        const SizedBox(height: 18),
                        resources(ctx),
                      ],
                    ),
            );
          },
        ),
        width: 930,
      ),
    ),
  );
}
