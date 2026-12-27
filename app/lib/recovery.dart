import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'desk.dart';
import 'style.dart';

/// Short interruptions are already visible in the title. Keep the inbox clear
/// until there's useful information to show or a decision the owner can make.
class ConnectionNotice extends StatelessWidget {
  const ConnectionNotice(this.desk, {super.key, this.settings});
  final Desk desk;
  final VoidCallback? settings;

  @override
  Widget build(BuildContext context) {
    if (desk.online || !desk.prolonged && !desk.failed) {
      return const SizedBox.shrink();
    }
    final code = desk.link?.failure?.code;
    final identity = const {
      'PEER_IDENTITY_MISMATCH',
      'HOST_NOT_TRUSTED',
    }.contains(code);
    final login = const {
      'DEVICE_REVOKED',
      'ACCOUNT_AUTH_REQUIRED',
      'UNAUTHORIZED',
    }.contains(code);
    final action = identity || login;
    final message = identity
        ? '请重新核对电脑身份'
        : login
        ? '需要重新登录 Remote'
        : code == 'HOST_OFFLINE'
        ? '电脑已离线'
        : code == 'CONNECTION_REPLACED'
        ? '连接已被其他设备接管'
        : desk.failed
        ? '与电脑的连接已断开'
        : '暂时连不上电脑';
    final detail = action
        ? (settings == null ? '请返回首页打开连接设置' : '请在连接设置中切换电脑或账号')
        : desk.failed
        ? '本机草稿已保留'
        : desk.hasDrafts
        ? '正在自动重试，草稿已保留'
        : '正在自动重试';
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 3),
      child: Material(
        borderRadius: BorderRadius.circular(14),
        color: context.c.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 9, 5, 9),
          child: Row(
            children: [
              Icon(
                desk.failed
                    ? CupertinoIcons.exclamationmark_circle
                    : CupertinoIcons.wifi_slash,
                color: context.c.onSurfaceVariant,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        message,
                        style: context.t.titleMedium!.copyWith(fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(detail, style: context.t.bodySmall),
                    ],
                  ),
                ),
              ),
              if (!action || settings != null)
                TextButton(
                  onPressed: action ? settings : () => desk.resume(force: true),
                  child: Text(action ? '设置' : '重试'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
