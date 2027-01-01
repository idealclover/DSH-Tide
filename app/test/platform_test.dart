import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dsh_tide/device.dart';
import 'package:dsh_tide/quota.dart';
import 'package:dsh_tide/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Harmony private storage survives reopening, binds records to keys and deletes them',
    () async {
      final base = await Directory.systemTemp.createTemp('tide-vault-');
      addTearDown(() => base.delete(recursive: true));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(tideDevice, (call) async {
        switch (call.method) {
          case 'vaultKey':
            return Uint8List.fromList(List.generate(32, (i) => i));
          case 'vaultDirectory':
            return base.path;
          default:
            throw StateError(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(tideDevice, null));
      final first = HarmonyVault();
      expect(await first.read('a'), isNull);
      final text = '潮信 private sample' * 800;
      await first.write('a', text);
      final a = base.listSync().whereType<File>().single;
      final encrypted = await a.readAsBytes();
      expect(
        String.fromCharCodes(encrypted),
        isNot(contains('private sample')),
      );
      final second = HarmonyVault();
      expect(await second.read('a'), text);
      await second.write('a', text);
      expect(await a.readAsBytes(), isNot(orderedEquals(encrypted)));
      await second.write('b', 'something else');
      final b = base.listSync().whereType<File>().firstWhere(
        (f) => f.path != a.path,
      );
      await b.writeAsBytes(encrypted);
      await expectLater(
        second.read('b'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      await second.delete('a');
      expect(await first.read('a'), isNull);
    },
  );

  test(
    'percentages use the primary bucket and ignore missing or expired windows',
    () {
      final now = DateTime.fromMillisecondsSinceEpoch(1000);
      final rows = Allowance.parse({
        'windows': [
          {'remaining': 72.5, 'minutes': 300},
          {'remaining': 26, 'minutes': 10080, 'resetsAt': 1001},
          {'remaining': 2, 'secondary': true},
          {'remaining': 0, 'resetsAt': 1000},
          {'remaining': -1},
          {'remaining': double.nan},
          {'remaining': '3'},
          {'remaining': 101},
        ],
      }, now: now);
      expect(rows.map((w) => w.title), ['5 小时', '7 天']);
      expect(rows.map((w) => w.percent), ['72.5%', '26%']);
      expect(
        Allowance.parse({
          'windows': [
            {'remaining': 0, 'secondary': true},
          ],
        }).single.percent,
        '0%',
      );
      expect(Allowance.parse({'windows': []}), isEmpty);
      expect(Allowance.parse(null), isEmpty);
    },
  );

  test(
    'mixed suggestion references resolve once without extending the list',
    () async {
      final row = {'sessionId': 'a', 'updatedAt': 2000, 'cwd': '/example'};
      final other = {...row, 'sessionId': 'b'};
      final result = await CatalogPage.read(
        (name, args) async => {
          'items': [row],
          'next': null,
          'unreadCount': 1,
          'engines': ['codex'],
          'suggestions': ['a', other, 'a', 'missing'],
        },
        allTopics,
      );
      expect(result.rows.single.sessionId, 'a');
      expect(result.suggestions.map((s) => s.sessionId), ['a', 'b']);
      expect(result.suggestions.first, same(result.rows.single));
    },
  );
}
