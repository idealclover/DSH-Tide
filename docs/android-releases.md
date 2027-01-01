# Android 直装版发布

## 手机如何更新

从 0.10.1 开始，直装版会在已连接的空闲首页检查新版本。手动入口在「关于潮信 → 检查更新」，无须登录。自动检查每天最多提示一次，可以关闭。跳过一版只影响自动提醒，用户仍能手动安装。网络不可用时不会打断启动、审批和对话。

用户点「下载并安装」后，潮信将 APK 流式写入私有缓存，下载过程可以取消。文件校验通过且应用仍在前台，才会启动 Android 系统安装页。离开应用后完成的下载会等用户回来确认。若需要来源授权，只在用户点击「前往系统设置」时打开当前应用的授权页。取消系统安装后，可以重新打开检查更新面板继续安装。升级后旧文件、失败的临时文件和超过七天的安装包会在后续清理中移除。

通过外部浏览器、聊天软件或文件管理器首次下载时，需要用户点开 APK。旧版无法自动获得新版才有的安装能力。

## 发布顺序

1. 调整 `app/pubspec.yaml` 里的 Android 版本，递增构建号。同步应用关于页的备用版本。维护 [android-release.json](../tools/android-release.json) 的版本名与 1 到 6 条简短说明，每条最多 100 个 UTF-16 单元。用正式签名按[构建指南](guide.md#android-和完整插件包)生成 ARM64 直装 APK。只发手机端时，用 `python3 tools/package.py --app-only` 将 APK 和源码保存到 `dist/app-版本号-构建号/`，保留现有插件下载文件。发布完整插件时还需同步 `plugin/package.json` 和管理页显示版本，再执行不带参数的打包命令。
2. 先运行[离线测试](../tools/test_publish_android.py)，再用 Android SDK 的 `aapt`、`apksigner` 和 JDK 17 或更高版本的 `java` 生成并检查 `dist/android.json`。可以传入 `--apk` 和 `--out` 选择文件。

```sh
python3 tools/test_publish_android.py
python3 tools/publish_android.py
```

3. 仅发布机需要腾讯云 Python SDK。在独立虚拟环境安装 `cos-python-sdk-v5` 和 `tencentcloud-sdk-python-teo`。使用环境变量或仓库外权限为 0600 的配置文件传入 `COS_BUCKET`、`COS_REGION`、`EDGEONE_ZONE_ID`、`TENCENTCLOUD_SECRET_ID`、`TENCENTCLOUD_SECRET_KEY`，临时凭据另配 `TENCENTCLOUD_TOKEN`。只授权潮信的对象前缀和必要的 CDN 缓存刷新权限。发布脚本固定使用小写路径 `projects/dsh-tide/production/`，不采用其他应用的路径变量。
4. 核对 APK 与说明无误后，运行正式发布命令。仅上传签名 APK 与清单，不上传源码、签名文件或云端凭据。

```sh
python3 tools/publish_android.py --publish --credentials "$TIDE_CLOUD_PROFILE"
```

[发布脚本](../tools/publish_android.py)使用 `aapt` 读取 **APK 实际 versionCode**。按 ABI 拆分后，构建号 19 对应 ARM64 的 2019。脚本验证发布签名，拒绝错误包名、非 ARM64 包、测试包和不具备更新权限的商店包。以版本号和摘要前缀生成独立对象名，先上传 APK，再从 CDN 完整下载并核对 SHA-256，最后才更新[正式清单](https://cdn.idealclover.cn/projects/dsh-tide/production/android.json)。APK 缓存一年，JSON 缓存一分钟。脚本仅刷新清单 URL，并回读核对。不要并发发布。相同构建号不能替换内容；需要回退时用更高构建号重发已验证的代码。

## 校验与渠道隔离

- [签名工具](../tools/TideReleaseSignature.java)用已有 Android 发布证书签名，清单内容采用 UTF-8、固定顺序的紧凑 JSON 和独立用途前缀。客户端用当前安装应用的证书验签。修改线上文案或散列后必须重新签名，不能直接手改生产 JSON。
- [客户端](../app/lib/updates.dart)只接受指定 HTTPS 域名、目录、包名和 ABI，拒绝重定向、异常体积以及不受支持的版本字段。下载完毕校验 SHA-256。[Android 桥接](../app/android/app/src/main/kotlin/cn/idealclover/kite/TideUpdates.kt)在启动系统安装前复核清单签名、文件摘要、包名、版本号及 APK 签名。更新入口只读取自己缓存里的固定文件名，普通聊天消息不能提供安装路径。
- [Android 系统安装来源授权](https://developer.android.com/reference/android/content/pm/PackageManager#canRequestPackageInstalls())由用户管理。权限仅在直装发行版合入。以后如要提交 Google Play，应以 `TIDE_STORE_BUILD=1` 构建并检查最终清单中没有 `REQUEST_INSTALL_PACKAGES`，改用商店的更新机制。参见 [Google Play 自更新权限规则](https://support.google.com/googleplay/android-developer/answer/12085295)。
- 版本检查不发送账号、会话正文、设备唯一标识或 Remote 登录令牌。下载站能看到普通 HTTPS 请求信息。通知渠道和版本检查相互独立，关闭任何一项都不影响另一项。
