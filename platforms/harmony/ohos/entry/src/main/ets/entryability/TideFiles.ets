import { MethodCall, MethodResult } from '@ohos/flutter_ohos';
import { common, wantConstant } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo as fs, picker, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';

export async function choosePhotos(max: number): Promise<string[]> {
  const photos = new photoAccessHelper.PhotoViewPicker();
  const result = await photos.select({
    MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
    maxSelectNumber: max
  });
  return result.photoUris;
}

async function choose(context: common.UIAbilityContext, source: string): Promise<string[]> {
  if (source === 'images') return choosePhotos(10);
  if (source === 'camera') {
    const photo = await cameraPicker.pick(context, [cameraPicker.PickerMediaType.PHOTO], {
      cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
    });
    return photo.resultCode === 0 && photo.resultUri ? [photo.resultUri] : [];
  }
  const docs = new picker.DocumentViewPicker(context);
  return docs.select({ maxSelectNumber: 10 });
}

async function stage(root: string, uris: string[]): Promise<Map<string, string>[]> {
  const rows: Map<string, string>[] = [];
  const dirs: string[] = [];
  if (!fs.accessSync(root)) fs.mkdirSync(root, true);
  try {
    for (const uri of uris) {
      const source = await fs.open(uri, fs.OpenMode.READ_ONLY);
      try {
        const name = new fileUri.FileUri(uri).name || 'attachment';
        const dir = root + '/draft-' + util.generateRandomUUID(true);
        fs.mkdirSync(dir);
        dirs.push(dir);
        const path = dir + '/attachment';
        await fs.copyFile(source.fd, path);
        const row = new Map<string, string>();
        row.set('name', name);
        row.set('path', path);
        rows.push(row);
      } finally {
        await fs.close(source);
      }
    }
    return rows;
  } catch (error) {
    for (const dir of dirs) {
      try { await fs.rmdir(dir); } catch (_) {}
    }
    throw new Error('Cannot stage attachment');
  }
}

export async function handleFile(context: common.UIAbilityContext, call: MethodCall, result: MethodResult): Promise<void> {
  const root = context.cacheDir + '/tide-files';
  const action = call.method;
  if (action === 'pick' || action === 'camera' || action === 'images') {
    result.success(await stage(root, await choose(context, action)));
    return;
  }
  if (action !== 'save' && action !== 'open') {
    result.notImplemented();
    return;
  }
  const path = call.argument('path') as string;
  if (!path.startsWith(root + '/') || path.split('/').includes('..') || !fs.statSync(path).isFile()) {
    result.error('INVALID_FILE', '附件不存在', null);
    return;
  }
  if (action === 'save') {
    const pickerView = new picker.DocumentViewPicker(context);
    const uris = await pickerView.save({ newFileNames: [path.substring(path.lastIndexOf('/') + 1)] });
    if (uris.length === 0) {
      result.success(false);
      return;
    }
    const dest = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      await fs.copyFile(path, dest.fd);
    } finally {
      await fs.close(dest);
    }
  } else {
    await context.startAbility({
      action: 'ohos.want.action.viewData',
      uri: fileUri.getUriFromPath(path),
      flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
    });
  }
  result.success(true);
}
