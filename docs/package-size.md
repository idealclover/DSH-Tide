# 潮信 0.9.0 包体积实测

构建 16，Android ARM64、iOS 和 HarmonyOS。下表按十进制 MB 计算，1 MB 等于 1,000,000 字节。对照构建保留 WebRTC、离线扫码、图片、附件、动画和离线体验。没有改用在线模型下载或移除业务功能。

## Android

| 方案 | APK 文件 | 外层 ZIP | 安装后 APK 和独立原生库之和 |
| --- | ---: | ---: | ---: |
| 当前发行版 | 40.02 MB | 19.18 MB | 40.02 MB |
| 单独保存 Dart 符号 | 38.84 MB | 18.56 MB | 38.84 MB |
| 压缩 APK 内的原生库 | 19.73 MB | 19.12 MB | 56.67 MB |

外层 ZIP 均用相同级别的 DEFLATE 压缩，需先解压才能安装。表中使用本地实测值，应用商店的分发结果可能不同。

**最保守的做法是压缩下载过程。** 原版 ZIP 解压后与原签名 APK 逐字节一致。下载站也可协商 HTTP gzip。实测以 gzip 级别 6 压缩原始 APK 得到 19.22 MB，解压后内容一致。此为本地压缩实验，未调整线上服务。

原包的七个原生库合计 36.94 MB。其中 WebRTC 为 12.27 MB，Flutter 引擎 11.04 MB，应用 AOT 代码 8.52 MB，离线扫码原生库 4.95 MB。自带的 Flutter 项目资源在 APK 中仅占约 0.14 MB。

**独立保存调试符号**可以同时减少 APK 和安装占用。保留原签名，不混淆代码。可在项目根目录按以下方式构建，存档时按 APK 摘要保留每次构建对应的符号文件。

```sh
mkdir -p dist
symbols="$(mktemp -d "$PWD/dist/private-symbols.XXXXXX")"
(cd app && TIDE_ARM64_ONLY=1 flutter build apk --release --target-platform android-arm64 --split-per-abi --split-debug-info="$symbols" -t lib/main.dart)
```

还原崩溃堆栈时使用配套的 `.symbols` 文件和 `flutter symbolize`。符号文件单独保留在开发端。分离版已比对签名证书、安装清单、资源和符号构建 ID，在 Android 14 ARM64 模拟器完成覆盖安装、冷启动、进入示例会话和更改思考强度。未重复验证所有真实网络、扫码和后台场景。

**不建议默认压缩原生库。** 原版与该对照版的 410 个文件中，409 个文件解压后完全一致，安装清单仅改变 `extractNativeLibs`。对照版安装后系统另存了 36.94 MB 原生库。[Android 官方说明](https://developer.android.com/guide/practices/page-sizes)也提示这种打包方式会增加安装占用。表内安装数据仅包含模拟器中可核对的 APK 和独立原生库，不包括系统编译缓存、应用数据或用户下载目录。

## iOS

Xcode 同一份归档的 App Store 发行 IPA 为 40.87 MB。导出时去掉 11 个独立符号文件，得到 14.66 MB 的发行 IPA。两次导出的权限一致，10 个可执行文件除签名区域外一致，294 个具名区段一致。

Xcode 的四组设备变体估算均为下载 14.6 MB、安装 33.4 MB。通用包估算为 14.7 MB 和 33.5 MB。去掉符号只减少提交文件大小，建议日常发版保留符号，便于诊断崩溃。商店实际大小以 [App Store Connect 的分设备数据](https://developer.apple.com/documentation/xcode/reducing-your-app-s-size)为准。

## HarmonyOS

| 文件 | 原版 | 修正后 | 减少 |
| --- | ---: | ---: | ---: |
| APP | 12.63 MB | 11.91 MB | 5.65% |
| HAP | 27.48 MB | 25.59 MB | 6.89% |

[构建脚本](../tools/build_harmony.py)现在在最终 `assembleApp` 阶段显式传入 `TREE_SHAKE_ICONS=true`，避免第二次生成 Flutter 资源时把完整字体放回包内。两套字体从 1,902,812 字节减至 13,360 字节。已验证独立 HAP 和 APP 内嵌 HAP 中的字体与 Flutter 首次裁剪结果一致。

从鸿蒙编译产物中读取 58 个 Cupertino 图标和 25 个 Material 图标。使用 FreeType 在 12 到 144 像素之间的 16 个尺寸检查每个实际引用字形，1,328 组对照的像素、位置和步进均相同。APP 和 HAP 均通过 DevEco 签名验证。未在鸿蒙真机复测。
