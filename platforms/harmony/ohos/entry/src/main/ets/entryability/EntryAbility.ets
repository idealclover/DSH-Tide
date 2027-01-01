import { FlutterAbility, FlutterEngine, FlutterShellArgs, MethodChannel, MethodCall, MethodResult } from '@ohos/flutter_ohos';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { asset } from '@kit.AssetStoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { AbilityConstant, Want, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { connection } from '@kit.NetworkKit';
import { scanCore, scanBarcode, detectBarcode } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { choosePhotos, handleFile } from './TideFiles';

const PREFIX = 'cn.idealclover.tide/';

async function storageKey(): Promise<Uint8Array> {
  const alias = new Uint8Array([84, 105, 100, 101, 45, 118, 49]);
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, alias);
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const matches = await asset.query(query);
    return matches[0].get(asset.Tag.SECRET) as Uint8Array;
  } catch (error) {
    if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new Error('Vault unavailable');
  }
  const secret = cryptoFramework.createRandom().generateRandomSync(32).data;
  const attributes: asset.AssetMap = new Map();
  attributes.set(asset.Tag.ALIAS, alias);
  attributes.set(asset.Tag.SECRET, secret);
  attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
  attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.THROW_ERROR);
  await asset.add(attributes);
  return secret;
}

export default class EntryAbility extends FlutterAbility {
  private monitor?: connection.NetConnection;
  private alerts?: MethodChannel;
  private target?: string;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.receiveTap(want);
    super.onCreate(want, launchParam);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    this.receiveTap(want);
  }

  private receiveTap(want: Want): void {
    const target = want.parameters?.['tideNotice'];
    if (typeof target === 'string' && /^[a-f0-9]{64}$/.test(target)) {
      this.target = target;
      this.alerts?.invokeMethod('tap', null);
    }
  }

  private async alert(call: MethodCall, result: MethodResult): Promise<void> {
    switch (call.method) {
      case 'take':
        result.success(this.target ?? null);
        this.target = undefined;
        return;
      case 'allowed':
        result.success(await notificationManager.isNotificationEnabled());
        return;
      case 'request':
        if (!await notificationManager.isNotificationEnabled()) {
          try {
            await notificationManager.requestEnableNotification(this.context);
          } catch (_) {
            result.success(false);
            return;
          }
        }
        result.success(await notificationManager.isNotificationEnabled());
        return;
      case 'show': {
        const data = call.args as Map<string, string>;
        const tag = data.get('tag') ?? '';
        const title = data.get('title') ?? '';
        if (!/^[a-f0-9]{64}$/.test(tag) || !title) throw new Error('Invalid notice');
        const id = parseInt(tag.slice(0, 7), 16);
        const agent = await wantAgent.getWantAgent({
          wants: [{
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name,
            parameters: { tideNotice: tag }
          }],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: id,
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        });
        const request: notificationManager.NotificationRequest = {
          id: id,
          label: tag,
          wantAgent: agent,
          isAlertOnce: true,
          notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
          content: {
            notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
            normal: { title: title, text: '打开潮信查看会话' }
          }
        };
        await notificationManager.publish(request);
        result.success(null);
        return;
      }
      case 'cancel': {
        const tag = call.args as string;
        await notificationManager.cancel(parseInt(tag.slice(0, 7), 16), tag);
        result.success(null);
        return;
      }
      case 'clear':
        this.target = undefined;
        await notificationManager.cancelAll();
        result.success(null);
        return;
      default:
        result.notImplemented();
    }
  }
  private network?: MethodChannel;
  private services: MethodChannel[] = [];

  // The merged platform thread in the 3.35 OHOS engine can exhaust its
  // native stack during the initial MaterialApp build on HarmonyOS 6.
  getFlutterShellArgs(): FlutterShellArgs {
    const args = super.getFlutterShellArgs();
    args.add('--no-enable-merged-platform-ui-thread');
    return args;
  }

  configureFlutterEngine(engine: FlutterEngine): void {
    super.configureFlutterEngine(engine);
    GeneratedPluginRegistrant.registerWith(engine);
    const messenger = engine.dartExecutor.getBinaryMessenger();
    for (const name of ['device', 'files', 'notifications']) {
      const channel = new MethodChannel(messenger, PREFIX + name);
      if (name === 'notifications') this.alerts = channel;
      this.services.push(channel);
      channel.setMethodCallHandler({
        onMethodCall: (call: MethodCall, result: MethodResult): void => {
          this.handle(name, call, result).catch((e: BusinessError) => {
            // Cancellation must not be presented as an authorization failure.
            if (e.code === 1000500001 || e.code === 13900012) {
              result.success(null);
            } else {
              result.error('TIDE_DEVICE', '系统操作未完成', null);
            }
          });
        }
      });
    }
    this.network = new MethodChannel(messenger, PREFIX + 'network');
    const monitor = connection.createNetConnection();
    this.monitor = monitor;
    monitor.on('netAvailable', () => this.network?.invokeMethod('changed', null));
    monitor.on('netLost', () => this.network?.invokeMethod('changed', null));
    monitor.register(() => {});
  }

  onDestroy(): void {
    this.monitor?.unregister(() => {});
    this.network = undefined;
    this.alerts = undefined;
    this.services.forEach((channel: MethodChannel) => channel.setMethodCallHandler(null));
    super.onDestroy();
  }

  private async handle(name: string, call: MethodCall, result: MethodResult): Promise<void> {
    if (name === 'notifications') {
      await this.alert(call, result);
      return;
    }
    if (name === 'files') {
      await handleFile(this.context, call, result);
      return;
    }
    const options: scanBarcode.ScanOptions = { scanTypes: [scanCore.ScanType.QR_CODE], enableAlbum: true };
    switch (call.method) {
      case 'cache':
        result.success(this.context.cacheDir);
        return;
      case 'vaultDirectory':
        result.success(this.context.filesDir);
        return;
      case 'vaultKey':
        result.success(await storageKey());
        return;
      case 'visit': {
        const url = call.args as string;
        if (!url.startsWith('https://') && !url.startsWith('http://') && !url.startsWith('mailto:')) {
          result.success(false);
          return;
        }
        await this.context.startAbility({ action: 'ohos.want.action.viewData', uri: url });
        result.success(true);
        return;
      }
      case 'scan': {
        const code = await scanBarcode.startScanForResult(this.context, options);
        result.success(code.originalValue);
        return;
      }
      case 'decode': {
        const uris = await choosePhotos(1);
        if (uris.length === 0) {
          result.success(null);
          return;
        }
        const codes = await detectBarcode.decode({ uri: uris[0] }, options);
        result.success(codes.length ? codes[0].originalValue : '');
        return;
      }
      default:
        result.notImplemented();
    }
  }
}
