// D01: the cloud-link form is judged BEFORE anything is stored. A wrong
// address, link id or key is refused with a simple Arabic message, nothing is
// written, and no secret ever reaches a message, an exception text or a log.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/technical_input.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_validation.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

const _id = '3f2a9c1e-7b4d-4e0a-9d51-2c8f6a0b1e34';
final _key = 'A1b2C3d4' * 5 + 'Efg'; // 43 base64url characters
const _url = 'https://cloud.example.com:8443';

class _Accounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Secure implements SecureStorageService {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CloudLinkFormErrors _judge({
  bool enabled = true,
  String url = _url,
  String linkId = _id,
  String? secret,
  bool hasStoredSecret = false,
}) => validateCloudLinkForm(
  enabled: enabled,
  url: url,
  linkId: linkId,
  secret: secret ?? _key,
  hasStoredSecret: hasStoredSecret,
);

void main() {
  test('the sample key really is 43 base64url characters', () {
    expect(_key.length, cloudLinkSecretLength);
  });

  group('cleaning', () {
    test('spaces, new lines and invisible direction marks are removed', () {
      expect(
        sanitizeTechnicalInput('\u200E https://a.b:8443 \r\n\u202B'),
        'https://a.b:8443',
      );
      expect(sanitizeTechnicalInput('3f2a 9c1e\t-\u200F7b4d'), '3f2a9c1e-7b4d');
    });

    test('a pasted address with spaces and marks is judged after cleaning', () {
      expect(_judge(url: ' \u200Ehttps://cloud.example.com:8443 \n').url, isNull);
    });
  });

  group('address', () {
    test('https with a host and a port passes', () {
      expect(_judge().url, isNull);
      expect(_judge(url: 'https://cloud.example.com').url, isNull);
      expect(_judge(url: 'https://10.0.0.4:8443').url, isNull);
    });

    test('http:// is refused with the https message', () {
      expect(_judge(url: 'http://cloud.example.com').url, 'يجب أن يبدأ العنوان بـ https://');
    });

    test('a reversed or schemeless address is refused', () {
      expect(_judge(url: '8443:moc.elpmaxe.duolc//:sptth').url, isNotNull);
      expect(_judge(url: 'cloud.example.com').url, 'يجب أن يبدأ العنوان بـ https://');
    });

    test('bad host or port is refused', () {
      for (final bad in [
        'https://',
        'https://-bad-.com',
        'https://exa_mple.com',
        'https://999.1.1.1',
        'https://cloud.example.com:99999',
        'https://cloud.example.com:abc',
        'https://user:pw@cloud.example.com',
      ]) {
        expect(_judge(url: bad).url, isNotNull, reason: bad);
      }
    });
  });

  group('link id', () {
    test('a UUID passes', () => expect(_judge().linkId, isNull));

    test('8080 is not a link id', () {
      expect(_judge(linkId: '8080').linkId, 'هذا ليس معرّف ربط. المعرّف يشبه: 3f2a…-…');
    });

    test('a UUID with a wrong shape is refused', () {
      expect(_judge(linkId: '3f2a9c1e-7b4d-4e0a-9d51').linkId, isNotNull);
      expect(_judge(linkId: 'zzzzzzzz-7b4d-4e0a-9d51-2c8f6a0b1e34').linkId, isNotNull);
    });
  });

  group('key', () {
    test('43 base64url characters pass', () => expect(_judge().secret, isNull));

    test('31 characters: the message says how many are missing', () {
      expect(
        _judge(secret: 'a' * 31).secret,
        'المفتاح ناقص: 31 حرفاً من 43. الصقه بدل كتابته',
      );
    });

    test('too long, or with characters base64url does not have, is refused', () {
      expect(_judge(secret: 'a' * 44).secret, isNotNull);
      expect(_judge(secret: '${'a' * 42}+').secret, isNotNull);
    });

    test('empty keeps the stored key, but only when there is one', () {
      expect(_judge(secret: '', hasStoredSecret: true).secret, isNull);
      expect(_judge(secret: '', hasStoredSecret: false).secret, isNotNull);
    });
  });

  test('a switched-off, empty form passes: it just clears the link', () {
    expect(
      validateCloudLinkForm(
        enabled: false, url: '', linkId: '', secret: '', hasStoredSecret: false,
      ).isEmpty,
      isTrue,
    );
  });

  group('the controller refuses and stores nothing', () {
    late AppDatabase db;
    late _Secure secure;
    late CloudLinkController controller;

    setUp(() {
      db = AppDatabase.forTesting();
      secure = _Secure();
      controller = CloudLinkController(db, _Accounting(), secure);
    });
    tearDown(() => db.close());

    Future<void> save({String url = _url, String linkId = _id, String? secret}) =>
        controller.save(
          enabled: true,
          url: url,
          linkId: linkId,
          secret: secret ?? _key,
          intervalMinutes: 5,
          postingUserId: 1,
        );

    final refused = <String, Future<void> Function()>{
      'http:// address': () => save(url: 'http://cloud.example.com'),
      '8080 as the link id': () => save(linkId: '8080'),
      'a 31-character key': () => save(secret: 'k' * 31),
    };
    for (final bad in refused.entries) {
      test('${bad.key}: nothing is stored, no secret is written', () async {
        await expectLater(
          bad.value(),
          throwsA(isA<CloudLinkValidationException>()),
        );
        expect(await cloudLinkSettings(db), isEmpty, reason: 'no setting written');
        expect(secure.values, isEmpty, reason: 'no secret written');
      });
    }

    test('a good form is stored, cleaned of spaces and marks', () async {
      await save(url: ' $_url\n', linkId: '\u200E$_id ', secret: ' $_key\r\n');
      final stored = await cloudLinkSettings(db);
      expect(stored[CloudLinkKeys.url], _url);
      expect(stored[CloudLinkKeys.linkId], _id);
      expect(secure.values[CloudLinkConfigStore.secretKey], _key);
    });

    test('an empty key keeps the stored one', () async {
      await save();
      await save(secret: '');
      expect(secure.values[CloudLinkConfigStore.secretKey], _key);
    });

    test('no secret reaches an error message, an exception text or a log', () async {
      final logs = <String>[];
      final saved = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => logs.add('$message');
      addTearDown(() => debugPrint = saved);

      const typed = 'TOPSECRETkeyThatIsTooShort';
      Object? thrown;
      try {
        await save(secret: typed);
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isA<CloudLinkValidationException>());
      final e = (thrown as CloudLinkValidationException).errors;
      final all = [thrown.toString(), e.url, e.linkId, e.secret, ...logs].join('\n');
      expect(all, isNot(contains(typed)));
      expect(all, isNot(contains('TOPSECRET')));

      await save(); // a good save must not log the key either
      expect(logs.join('\n'), isNot(contains(_key)));
    });
  });
}
