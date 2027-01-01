import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'desk.dart';
import 'coast.dart';
export 'coast.dart';

const appName = '潮信 · DSH-Tide';

SystemUiOverlayStyle tideBars(Brightness brightness) {
  final icons = brightness == Brightness.light
      ? Brightness.dark
      : Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness,
    statusBarIconBrightness: icons,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}

ThemeData theme(Brightness b, {bool highContrast = false}) {
  final dark = b == Brightness.dark;
  final base = ColorScheme.fromSeed(
    seedColor: ocean,
    brightness: b,
    contrastLevel: highContrast ? 1 : 0,
  );
  final cs = base.copyWith(
    primary: dark ? seaFoam : ocean,
    onPrimary: dark ? const Color(0xff003b3c) : Colors.white,
    primaryContainer: dark ? const Color(0xff143f40) : mintSky,
    onPrimaryContainer: dark
        ? const Color(0xffd2f3f1)
        : const Color(0xff063f42),
    surface: dark ? const Color(0xff0d1b22) : const Color(0xfffcfdfd),
    onSurface: dark ? const Color(0xffe9f4f4) : const Color(0xff102b33),
    surfaceContainer: dark ? const Color(0xff192e34) : const Color(0xffedf6f5),
    onSurfaceVariant: highContrast
        ? base.onSurface
        : dark
        ? const Color(0xffa4bcc4)
        : const Color(0xff526b74),
    outlineVariant: dark ? const Color(0xff2a414b) : const Color(0xffdceae8),
  );
  final t = ThemeData(useMaterial3: true, colorScheme: cs);
  final type = t.textTheme.copyWith(
    titleLarge: t.textTheme.titleLarge!.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w700,
    ),
    titleMedium: t.textTheme.titleMedium!.copyWith(
      fontSize: 15.5,
      fontWeight: FontWeight.w600,
      height: 1.35,
      letterSpacing: 0,
    ),
    bodyLarge: t.textTheme.bodyLarge!.copyWith(
      fontSize: 15.5,
      height: 1.52,
      letterSpacing: .05,
    ),
    bodyMedium: t.textTheme.bodyMedium!.copyWith(
      fontSize: 14,
      height: 1.48,
      letterSpacing: 0,
    ),
    bodySmall: t.textTheme.bodySmall!.copyWith(
      fontSize: 12.5,
      height: 1.38,
      color: cs.onSurfaceVariant,
      letterSpacing: 0,
    ),
  );
  return t.copyWith(
    textTheme: type,
    scaffoldBackgroundColor: cs.surface,
    dividerTheme: DividerThemeData(
      color: cs.outlineVariant,
      space: 1,
      thickness: .6,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      foregroundColor: cs.onSurface,
      centerTitle: false,
      titleSpacing: 16,
      systemOverlayStyle: tideBars(b),
      scrolledUnderElevation: 0,
      toolbarHeight: 54,
      titleTextStyle: type.titleMedium!.copyWith(
        color: cs.onSurface,
        fontSize: 16,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surface,
      showDragHandle: true,
      dragHandleColor: cs.outlineVariant,
      constraints: const BoxConstraints(maxWidth: 580),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        textStyle: type.titleMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: BorderSide(color: cs.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainer,
      hintStyle: TextStyle(color: cs.onSurfaceVariant),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      minTileHeight: 52,
      horizontalTitleGap: 12,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: dark ? const Color(0xffddf2ef) : const Color(0xff16383e),
      actionTextColor: dark ? ocean : seaFoam,
      contentTextStyle: type.bodyMedium!.copyWith(
        color: dark ? const Color(0xff102b33) : Colors.white,
      ),
    ),
  );
}

extension ColorsOf on BuildContext {
  ColorScheme get c => Theme.of(this).colorScheme;
  TextTheme get t => Theme.of(this).textTheme;
  bool get dark => c.brightness == Brightness.dark;
  Color get amber => dark ? const Color(0xffffbb7b) : const Color(0xff954611);
  Color get honey => dark ? const Color(0xff392c23) : const Color(0xfffff1e0);
  Color get good => dark ? const Color(0xff76ddbf) : const Color(0xff08715d);
  Duration motion([int ms = 210]) => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero
      : Duration(milliseconds: ms);
  void tell(String msg) {
    final messenger = ScaffoldMessenger.of(this);
    // No backlog: acknowledging the latest hint frees the composer immediately.
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          padding: const EdgeInsets.only(left: 16, right: 2, top: 3, bottom: 3),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(msg),
          ),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(label: '知道了', onPressed: () {}),
        ),
      );
  }

  Future<T?> push<T>(Widget page) =>
      Navigator.of(this).push(MaterialPageRoute<T>(builder: (_) => page));
}

/// A zero-duration AnimatedSize can complete during its own layout pass.
/// Skip the render object entirely when the system requests reduced motion.
Widget motionSize(
  BuildContext context, {
  required Widget child,
  required Alignment alignment,
  Curve curve = Curves.linear,
  int milliseconds = 210,
}) => MediaQuery.disableAnimationsOf(context)
    ? child
    : AnimatedSize(
        duration: Duration(milliseconds: milliseconds),
        alignment: alignment,
        curve: curve,
        child: child,
      );

Widget centered(Widget child, {double width = 680}) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: BoxConstraints(maxWidth: width),
    child: child,
  ),
);
Future<T?> sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => AnimatedPadding(
        duration: ctx.motion(160),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: child,
          ),
        ),
      ),
    );
Future<bool> ask(
  BuildContext context,
  String title,
  String body,
  String button, {
  bool danger = false,
}) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              button,
              style: TextStyle(color: danger ? ctx.c.error : ctx.c.primary),
            ),
          ),
        ],
      ),
    ) ??
    false;
String timeLabel(DateTime time) {
  final now = DateTime.now(), d = time.toLocal();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days == 0) {
    return '${d.hour.toString().padLeft(2, "0")}:${d.minute.toString().padLeft(2, "0")}';
  }
  return days == 1 ? '昨天' : '${d.month}月${d.day}日';
}

class AgentMark extends StatelessWidget {
  const AgentMark(this.id, {super.key, this.size = 24});
  final String? id;
  final double size;
  @override
  Widget build(BuildContext context) {
    final key = id;
    if (key == unresolved) {
      return Icon(
        CupertinoIcons.ellipsis_circle,
        size: size,
        color: context.c.onSurfaceVariant,
      );
    }
    if (key == null) {
      return Icon(
        CupertinoIcons.desktopcomputer,
        size: size,
        color: context.c.primary,
      );
    }
    if (!agents.containsKey(key)) {
      return Icon(
        CupertinoIcons.bolt_circle,
        size: size,
        color: context.c.primary,
      );
    }
    return Image.asset(
      'assets/agents/${key == "claude" ? "claude-color" : key}.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
  }
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.end});
  final String title;
  final Widget? end;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: context.t.titleLarge)),
      ?end,
    ],
  );
}

class Hint extends StatelessWidget {
  const Hint(
    this.text, {
    super.key,
    this.error = false,
    this.action,
    this.onTap,
  });
  final String text;
  final bool error;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: context.t.bodyMedium!.copyWith(
                color: error ? context.c.error : context.c.onSurfaceVariant,
              ),
            ),
          ),
          if (action != null)
            TextButton(onPressed: onTap, child: Text(action!)),
        ],
      ),
    ),
  );
}

enum ProjectPicker { filter, compose, send }

Future<String?> pickProject(
  BuildContext context,
  Desk desk,
  String? current, {
  required ProjectPicker mode,
}) => sheet<String>(
  context,
  ListenableBuilder(
    listenable: desk,
    builder: (ctx, _) {
      final filter = mode == ProjectPicker.filter;
      final send = mode == ProjectPicker.send;
      final title = switch (mode) {
        ProjectPicker.filter => '筛选工作区',
        ProjectPicker.compose => '新会话工作区',
        ProjectPicker.send => '选择工作区并发送',
      };
      void choose(String id) {
        if (ModalRoute.isCurrentOf(ctx) == true) Navigator.pop(ctx, id);
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Section(title),
          const SizedBox(height: 8),
          if (filter)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(CupertinoIcons.square_grid_2x2),
              title: const Text('全部工作区'),
              trailing: current == null ? const Icon(Icons.check) : null,
              onTap: () => choose(''),
            ),
          if (!desk.online)
            const Hint('重新连接后会在这里显示工作区。')
          else if (!desk.workspacesReady)
            Hint(
              desk.workspaceProblem ?? '正在同步工作区…',
              action: desk.workspaceProblem == null ? null : '重试',
              onTap: () => desk.resume(force: true),
            )
          else if (desk.spaces.isEmpty)
            const Hint('还没有工作区。请在电脑端 DSH 点「添加工作区」，选择一个文件夹。')
          else ...[
            if (!filter && desk.projectMissing) const Hint('原工作区已不可用，请重新选择。'),
            for (final w in desk.spaces)
              ListTile(
                key: ValueKey(('workspace', w.workspaceId)),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  CupertinoIcons.folder,
                  size: 20,
                  color: ctx.c.primary,
                ),
                title: Text(
                  w.title.isEmpty ? shortPath(w.path) : w.title,
                  style: ctx.t.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: w.path.isEmpty
                    ? null
                    : Text(
                        w.path,
                        style: ctx.t.bodySmall?.copyWith(
                          color: ctx.c.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: send
                    ? Icon(
                        CupertinoIcons.arrow_up_circle_fill,
                        color: ctx.c.primary,
                        semanticLabel: '发送到此工作区',
                      )
                    : w.workspaceId == current
                    ? Icon(Icons.check, color: ctx.c.primary)
                    : null,
                onTap: () => choose(w.workspaceId),
              ),
          ],
        ],
      );
    },
  ),
);

class WaveSwitch extends StatelessWidget {
  const WaveSwitch({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: context.motion(245),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (w, a) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .035),
          end: Offset.zero,
        ).animate(a),
        child: w,
      ),
    ),
    child: child,
  );
}
