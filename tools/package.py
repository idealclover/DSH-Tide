#!/usr/bin/env python3
"""Package only project files, not credentials, generated host state or caches."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib
import json
import shutil

root = Path(__file__).resolve().parents[1]
dist = root / 'dist'
download = root / 'plugin/downloads'
for directory in (dist, download):
    directory.mkdir(exist_ok=True)

apk = root / 'app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
if not apk.is_file() or apk.stat().st_size < 1_000_000:
    raise SystemExit('Build the release APK first.')
with ZipFile(apk) as archive:
    files = set(archive.namelist())
    assert 'lib/arm64-v8a/libapp.so' in files
    assert {name.split('/')[1] for name in files if name.startswith('lib/')} == {'arm64-v8a'}
    assert not any('kernel_blob.bin' in name for name in files)
    brand_paths={f'assets/flutter_assets/assets/agents/{file.name}' for file in (root/'app/assets/agents').glob('*.png')}
    if len(brand_paths)!=10 or not brand_paths.issubset(files):
        raise ValueError('The APK does not contain all expected agent badges')
    assert archive.testzip() is None

sources = [
    'README.md','LICENSE','PRODUCT.md','DESIGN.md','.gitignore',
    'app/README.md','app/.metadata','app/.gitignore','app/pubspec.yaml',
    'app/pubspec.lock','app/analysis_options.yaml','app/android/.gitignore',
    'app/android/settings.gradle.kts','app/android/gradle.properties','app/android/build.gradle.kts',
    'app/android/app/build.gradle.kts','app/android/gradlew','app/android/gradlew.bat',
    'app/ios/Podfile','app/ios/Podfile.lock','app/ios/.gitignore',
    'app/ios/Flutter/Debug.xcconfig','app/ios/Flutter/Release.xcconfig',
    'app/ios/Flutter/AppFrameworkInfo.plist',
]
if (root / '.impeccable/design.json').is_file():
    sources.append('.impeccable/design.json')
trees = [
    '.impeccable/surfaces','tools','docs','packages','app/assets','app/lib','app/test','app/tool',
    'app/android/app/src','app/android/gradle/wrapper','app/ios/Runner',
    'app/ios/Runner.xcodeproj','app/ios/Runner.xcworkspace','app/ios/RunnerTests'
]
manifest = json.loads((root/'plugin/package.json').read_text())
release=next(line.split(': ',1)[1].split('+')[0] for line in (root/'app/pubspec.yaml').read_text().splitlines() if line.startswith('version: '))
if manifest['name']!='dsh-tide' or manifest['version']!=release:
    raise ValueError('Release and plugin versions do not match')
plugin_files = ['plugin/package.json']
for spec in manifest['files']:
    if spec == 'downloads':
        continue
    matches = list((root/'plugin').glob(spec))
    if not matches:
        raise ValueError('Missing plugin file: '+spec)
    plugin_files.extend(p.relative_to(root).as_posix() for p in matches)
sources.extend(plugin_files)
for tree in trees:
    for item in (root/tree).rglob('*'):
        relative = item.relative_to(root)
        if not item.is_file() or item.is_symlink():
            continue
        if any(part in {'xcuserdata','.dart_tool','__pycache__','.git','build','.gradle'} for part in relative.parts):
            continue
        if item.name.startswith(('GeneratedPluginRegistrant','.DS_Store')) or item.suffix in {'.log','.tmp'}:
            continue
        sources.append(relative.as_posix())
def validate(name):
    blocked={'.signing','.env','local.properties','key.properties','.scratch','.credentials.yaml'}
    if blocked.intersection(Path(name).parts) or Path(name).suffix in {'.p12','.jks','.pem','.keystore','.mobileprovision','.key'}:
        raise ValueError(name)
    src=root/name
    if not src.is_file() or src.is_symlink() or not src.resolve().is_relative_to(root):
        raise ValueError(name)
    if src.suffix not in {'.jar','.png'}:
        data=src.read_bytes()
        if (b'/' + b'Users/') in data or (b'BEGIN ' + b'PRIVATE KEY') in data:
            raise ValueError('Review private path or key: '+name)
    return src
source=dist/'DSH-Tide-source.zip'
with ZipFile(source,'w',ZIP_DEFLATED,compresslevel=7) as archive:
    for name in sorted(set(sources)):
        archive.write(validate(name),'DSH-Tide/'+name)
shutil.copyfile(apk,dist/'DSH-Tide-arm64.apk')
shutil.copyfile(apk,download/'DSH-Tide-arm64.apk')
shutil.copyfile(source,download/source.name)
bundle=dist/'dsh-tide-plugin.zip'
with ZipFile(bundle,'w',ZIP_DEFLATED,compresslevel=6) as archive:
    for name in sorted(set(plugin_files)):
        archive.write(validate(name),'dsh-tide/'+name.removeprefix('plugin/'))
    for file in ['DSH-Tide-arm64.apk',source.name]:
        archive.write(download/file,'dsh-tide/downloads/'+file)
for path in [source,bundle]:
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        print(path.name,len(archive.namelist()),'files')
checksums=[]
for artifact in sorted(dist.iterdir()):
    if artifact.is_file() and artifact.name.lower().startswith('dsh-tide') and artifact.suffix in {'.apk','.zip','.mp4'}:
        digest=hashlib.sha256(artifact.read_bytes()).hexdigest()
        checksums.append(digest+'  '+artifact.name)
(dist/'SHA256SUMS.txt').write_text('\n'.join(checksums)+'\n')
print('\n'.join(checksums))
