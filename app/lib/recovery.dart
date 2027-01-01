import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'desk.dart';
import 'style.dart';

/// Short interruptions only change the title. Show progress before retry
/// controls, without treating a failed *attempt* as a terminal error.
class ConnectionNotice extends StatelessWidget {
  const ConnectionNotice(this.desk, {super.key, this.settings});
  final Desk desk;
  final VoidCallback? settings;

  @override
  Widget build(BuildContext context) {
    final stage = desk.reconnectStage;
    return motionSize(
      context,
      alignment: Alignment.topCenter,
      child: stage == ReconnectStage.quiet
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 3),
              child: Material(
                borderRadius: BorderRadius.circular(14),
                color: context.c.surfaceContainer,
                child: stage == ReconnectStage.restoring
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const ExcludeSemantics(child: TideActivity()),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                desk.hasDrafts ? '正在恢复连接，草稿已保留' : '正在恢复连接',
                                style: context.t.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _actions(context),
              ),
            ),
    );
  }

  Widget _actions(BuildContext context) {
    final code = desk.link?.failure?.code;
    final identity =
        desk.failed &&
        const {'PEER_IDENTITY_MISMATCH', 'HOST_NOT_TRUSTED'}.contains(code);
    final login =
        desk.failed &&
        const {
          'DEVICE_REVOKED',
          'ACCOUNT_AUTH_REQUIRED',
          'UNAUTHORIZED',
        }.contains(code);
    final action = identity || login;
    final message = identity
        ? '请重新核对电脑身份'
        : login
        ? '需要重新登录 Remote'
        : desk.failed && code == 'CONNECTION_REPLACED'
        ? '连接已被其他设备接管'
        : desk.failed
        ? '与电脑的连接已断开'
        : code == 'HOST_OFFLINE'
        ? '正在等待电脑上线'
        : '连接用时较长';
    final detail = action
        ? (settings == null ? '请返回首页打开连接设置' : '请在连接设置中切换电脑或账号')
        : desk.failed
        ? (desk.hasDrafts ? '本机草稿已保留' : '请检查电脑端的 Remote')
        : desk.hasDrafts
        ? '仍在重试，草稿已保留'
        : '正在自动重试';
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 9, 5, 9),
      child: Row(
        children: [
          Icon(
            desk.failed
                ? CupertinoIcons.exclamationmark_circle
                : CupertinoIcons.clock,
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
    );
  }
}
