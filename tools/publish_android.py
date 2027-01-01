#!/usr/bin/env python3
"""Create Tide's signed Android feed, then optionally publish it to COS and EdgeOne."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
PREFIX = 'projects/dsh-tide/production/'
ORIGIN = 'https://cdn.idealclover.cn/'
INDEX = PREFIX + 'android.json'
PACKAGE = 'cn.idealclover.kite'
SIGNER = ROOT / '.signing'


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode()


def command(*args, body=None):
    return subprocess.run(args, input=body, check=True, capture_output=True, timeout=90).stdout.decode()


def create(apk, notes_file):
    if not 1000000 <= apk.stat().st_size <= 200 * 1024 * 1024:
        raise ValueError('APK size out of bounds')
    certs = command('apksigner', 'verify', '--print-certs', apk)
    fingerprints = re.findall(r'certificate SHA-256 digest: ([\da-f]{64})', certs)
    if len(fingerprints) != 1:
        raise ValueError('Expected one APK signer')
    info = command('aapt', 'dump', 'badging', apk)
    meta = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", info)
    if not meta or meta[1] != PACKAGE or not re.fullmatch(r'\d{1,4}\.\d{1,4}\.\d{1,4}', meta[3]):
        raise ValueError('Expected a stable Tide Android build')
    if not re.search(r"^native-code: 'arm64-v8a'\s*$", info, re.M) or 'application-debuggable' in info:
        raise ValueError('Expected an ARM64 release APK')
    if 'android.permission.REQUEST_INSTALL_PACKAGES' not in command('aapt','dump','permissions',apk):
        raise ValueError('The store build cannot be published to the direct update feed')
    code = int(meta[2])
    version = meta[3]
    note_data = json.loads(notes_file.read_text())
    notes = note_data.get('notes')
    if (note_data.get('version') != version or not isinstance(notes, list) or not 1 <= len(notes) <= 6
            or any(not isinstance(n, str) or not n.strip() or len(n.encode('utf-16le')) > 200
                   or re.search(r'[\x00-\x1f]', n) for n in notes)):
        raise ValueError('Review the release notes and version before publishing')
    digest = hashlib.sha256(apk.read_bytes()).hexdigest()
    url = f'{ORIGIN}{PREFIX}tide-{code}-{digest[:12]}.apk'
    data = dict(schema=1, applicationId=PACKAGE, abi='arm64-v8a', versionCode=code, version=version,
                size=apk.stat().st_size, sha256=digest, url=url, notes=notes)
    signature = command('java', ROOT / 'tools/TideReleaseSignature.java', SIGNER, fingerprints[0],
                        body=compact(data))
    return {'release': data, 'signature': signature}


def settings(file):
    keys = {'COS_BUCKET', 'COS_REGION', 'TENCENTCLOUD_SECRET_ID', 'TENCENTCLOUD_SECRET_KEY',
            'TENCENTCLOUD_TOKEN', 'EDGEONE_ZONE_ID'}
    cfg = {}
    if file:
        for line in file.read_text().splitlines():
            pair = re.fullmatch(r'(?:export )?([A-Z_]+)=(.*)', line.strip())
            if pair and pair[1] in keys:
                cfg[pair[1]] = (shlex.split(pair[2]) or [''])[0]
    for key in keys:
        if os.environ.get(key):
            cfg[key] = os.environ[key]
    if any(not cfg.get(k) for k in keys - {'TENCENTCLOUD_TOKEN'}):
        raise ValueError('Missing COS or EdgeOne configuration')
    return cfg


def purge(cfg):
    from tencentcloud.common.credential import Credential
    from tencentcloud.teo.v20220901 import models, teo_client
    edge = teo_client.TeoClient(Credential(cfg['TENCENTCLOUD_SECRET_ID'], cfg['TENCENTCLOUD_SECRET_KEY'],
                                         cfg.get('TENCENTCLOUD_TOKEN') or None), '')
    req = models.CreatePurgeTaskRequest()
    req.from_json_string(json.dumps(dict(ZoneId=cfg['EDGEONE_ZONE_ID'], Type='purge_url',
                                         Targets=[ORIGIN + INDEX])))
    result = edge.CreatePurgeTask(req)
    if not result.JobId or result.FailedList:
        raise RuntimeError('EdgeOne purge not accepted')


def verify_cdn(key, expected, attempts=3):
    import requests
    for i in range(attempts):
        try:
            with requests.get(ORIGIN + key, stream=True, timeout=(8, 45), allow_redirects=False,
                              headers={'Accept-Encoding':'identity'}) as resp:
                digest = hashlib.sha256()
                if resp.status_code == 200:
                    for chunk in resp.iter_content(256 * 1024):
                        digest.update(chunk)
                    if digest.hexdigest() == expected:
                        return True
        except requests.RequestException:
            pass
        if i+1 < attempts:
            time.sleep(min(2 ** (i+1), 8))
    return False


def publish(cfg, document, apk):
    from qcloud_cos import CosConfig, CosS3Client, CosServiceError
    cos = CosS3Client(CosConfig(Region=cfg['COS_REGION'], SecretId=cfg['TENCENTCLOUD_SECRET_ID'],
                              SecretKey=cfg['TENCENTCLOUD_SECRET_KEY'], Token=cfg.get('TENCENTCLOUD_TOKEN') or None,
                              Scheme='https', Timeout=90))
    bucket = cfg['COS_BUCKET']
    release = document['release']
    key = release['url'].removeprefix(ORIGIN)
    raw = compact(document)
    if not key.startswith(PREFIX) or key.count('/') != PREFIX.count('/') or not key.endswith('.apk'):
        raise ValueError('Invalid upload key')

    def head(name):
        try:
            return cos.head_object(Bucket=bucket, Key=name)
        except CosServiceError as error:
            if error.get_status_code() == 404:
                return None
            raise

    def current():
        meta = head(INDEX)
        if meta is None:
            return None
        if int(meta['Content-Length']) > 16384:
            raise ValueError('Unexpected previous update file')
        body = cos.get_object(Bucket=bucket, Key=INDEX)['Body'].get_raw_stream().read()
        old = json.loads(body)['release']
        if old['applicationId'] != PACKAGE or old['versionCode'] > release['versionCode'] or (
                old['versionCode'] == release['versionCode'] and body != raw):
            raise ValueError('Refusing rollback or changed contents at an existing build number')
        return meta, body

    before = current()
    found = head(key)
    if found is None:
        data = apk.read_bytes()
        if hashlib.sha256(data).hexdigest() != release['sha256']:
            raise ValueError('APK changed since signing')
        cos.put_object(Bucket=bucket, Key=key, Body=data, EnableMD5=True, ForbidOverwrite='true',
                       ContentDisposition=f'attachment; filename="DSH-Tide-{release["version"]}-arm64.apk"',
                       ContentType='application/vnd.android.package-archive',
                       CacheControl='public, max-age=31536000, immutable')
    elif int(found['Content-Length']) != release['size']:
        raise ValueError('Unexpected existing object')
    if not verify_cdn(key, release['sha256']):
        raise RuntimeError('APK CDN verification failed, manifest not modified')
    print('APK verified via CDN', release['url'], flush=True)
    final = current()
    if (before and final and before[1] != final[1]) or (before is None) != (final is None):
        raise RuntimeError('Another publish changed the manifest')
    if not final or final[1] != raw:
        lock = {'IfMatch':final[0]['ETag']} if final else {'ForbidOverwrite':'true'}
        cos.put_object(Bucket=bucket, Key=INDEX, Body=raw, EnableMD5=True,
                       ContentType='application/json; charset=utf-8',
                       CacheControl='public, max-age=60, must-revalidate', **lock)
    if current()[1] != raw:
        raise RuntimeError('Manifest origin mismatch')
    try:
        purge(cfg)
    except Exception as e:
        print('Purge unavailable, checking actual CDN response', type(e).__name__, flush=True)
    if not verify_cdn(INDEX, hashlib.sha256(raw).hexdigest(), attempts=12):
        raise RuntimeError('Manifest uploaded but CDN verification failed')
    print('Manifest verified via CDN', ORIGIN + INDEX)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--apk', type=Path, default=ROOT/'app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk')
    cli.add_argument('--notes', type=Path, default=ROOT/'tools/android-release.json')
    cli.add_argument('--out', type=Path, default=ROOT/'dist/android.json')
    cli.add_argument('--credentials', type=Path, help='External Tencent environment file (never packaged)')
    cli.add_argument('--publish', action='store_true', help='Upload to the fixed Tide prefix and verify over HTTPS')
    args = cli.parse_args()
    doc = create(args.apk, args.notes)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(compact(doc))
    print(f"Prepared {args.out} for {doc['release']['version']} ({doc['release']['versionCode']})",flush=True)
    if args.publish:
        publish(settings(args.credentials),doc,args.apk)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, RuntimeError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
    except Exception as error:
        # Never print authorization headers, SDK request bodies or credentials.
        code = getattr(error,'get_error_code',lambda:None)() or getattr(error,'code','')
        print('Release step failed:',type(error).__name__,code,file=sys.stderr)
        sys.exit(1)
