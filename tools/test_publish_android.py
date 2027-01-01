"""Exercise publication ordering without an account, signing key, or network."""
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import TestCase, main
from unittest.mock import Mock, patch

import publish_android as feed


class MissingObject(Exception):
    def get_status_code(self):
        return 404


class Publication(TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.apk = Path(temp.name, 'release.apk')
        self.objects = {}
        self.writes = []
        self.cfg = dict(COS_BUCKET='test', COS_REGION='test',
                        TENCENTCLOUD_SECRET_ID='', TENCENTCLOUD_SECRET_KEY='')
        sdk = SimpleNamespace(CosConfig=Mock(), CosS3Client=Mock(return_value=self),
                              CosServiceError=MissingObject)
        self.cdn = Mock(side_effect=self.readback)
        for guard in (patch.dict('sys.modules', qcloud_cos=sdk),
                      patch.object(feed, 'print', create=True),
                      patch.object(feed, 'verify_cdn', self.cdn),
                      patch.object(feed, 'purge')):
            guard.start()
            self.addCleanup(guard.stop)
        self.doc = self.release(2019)

    def release(self, code):
        data = f'fixture-{code}'.encode()
        self.apk.write_bytes(data)
        digest = sha256(data).hexdigest()
        link = f'{feed.ORIGIN}{feed.PREFIX}tide-{code}-{digest[:12]}.apk'
        return dict(release=dict(applicationId=feed.PACKAGE, versionCode=code, version=f'1.0.{code}',
                                 size=len(data), sha256=digest, url=link), signature='test')

    def readback(self, key, digest, **kwargs):
        return sha256(self.objects[key]).hexdigest() == digest

    def head_object(self, Bucket, Key):
        if Key not in self.objects:
            raise MissingObject()
        data = self.objects[Key]
        return {'Content-Length': len(data), 'ETag': sha256(data).hexdigest()}

    def get_object(self, Bucket, Key):
        return {'Body': SimpleNamespace(get_raw_stream=lambda: BytesIO(self.objects[Key]))}

    def put_object(self, Bucket, Key, Body, **options):
        self.assertEqual(Bucket, 'test')
        self.assertTrue(Key.startswith('projects/dsh-tide/production/'))
        if Key in self.objects:
            self.assertEqual(Key, feed.INDEX)
            self.assertEqual(options['IfMatch'], sha256(self.objects[Key]).hexdigest())
        else:
            self.assertEqual(options['ForbidOverwrite'], 'true')
        self.objects[Key] = Body
        self.writes.append(Key)

    def publish(self):
        feed.publish(self.cfg, self.doc, self.apk)

    def test_failed_cdn_readback_preserves_previous_manifest(self):
        self.publish()
        previous = self.objects[feed.INDEX]
        self.doc = self.release(2020)
        self.cdn.side_effect = lambda *args: False
        with self.assertRaisesRegex(RuntimeError, 'manifest not modified'):
            self.publish()
        self.assertEqual(previous, self.objects[feed.INDEX])

    def test_retry_does_not_rewrite_either_object(self):
        self.publish()
        self.publish()
        self.assertEqual(len(self.writes), 2)
        self.assertEqual(self.writes[-1], feed.INDEX)

    def test_no_downgrade_or_edited_release_at_same_version(self):
        self.publish()
        for code in (2018, 2019):
            self.doc = dict(self.release(code), signature='modified')
            with self.assertRaisesRegex(ValueError, 'rollback'):
                self.publish()
        self.assertEqual(len(self.writes), 2)

    def test_modified_apk_never_uploaded(self):
        self.apk.write_bytes(b'changed after signing')
        with self.assertRaisesRegex(ValueError, 'changed since signing'):
            self.publish()
        self.assertEqual(self.writes, [])

    def test_concurrent_release_is_not_replaced(self):
        # A valid intervening version passes the monotonic version check.
        other = feed.compact(self.doc)
        self.doc = self.release(2020)

        def competing_upload(key, digest):
            self.objects[feed.INDEX] = other
            return self.readback(key, digest)

        self.cdn.side_effect = competing_upload
        with self.assertRaisesRegex(RuntimeError, 'Another publish'):
            self.publish()
        self.assertEqual(self.objects[feed.INDEX], other)

    def test_upgrade_writes_apk_then_manifest_and_reads_both_back(self):
        self.publish()
        self.doc = self.release(2020)
        self.publish()
        self.assertEqual([c.args[0] for c in self.cdn.call_args_list], self.writes)
        self.assertEqual(self.writes[1::2], [feed.INDEX, feed.INDEX])
        self.assertEqual(self.objects[feed.INDEX], feed.compact(self.doc))


if __name__ == '__main__':
    main()
