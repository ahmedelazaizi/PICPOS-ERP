// د6: مخزن بيانات الربط الأردني: لا يظهر السر ولا Client ID في toString/JSON،
// الحفظ يضع الزوج في التخزين الآمن ويترك القاعدة بالنائب، الرفض فوق التخزين
// النصّي، القراءة والمسح. التخزين الآمن وهميّ في الذاكرة.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_e_invoice_repository.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_credentials_store.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

const _id = 'CID-Real-12345';
const _secret = 'SECRET-Real-67890';

class _Mem extends SecureStorageService {
  final Map<String, String> data = {};
  int writes = 0;
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    writes++;
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// طفرة: صنف يكشف قيمه في toString/toJson (إزالة الإخفاء).
class _Leaky {
  const _Leaky(this.clientId, this.secret);
  final String clientId;
  final String secret;
  @override
  String toString() => 'JoCredentials($clientId, $secret)';
  Map<String, Object?> toJson() => {'clientId': clientId, 'secret': secret};
}

bool _leaks(Object o) {
  final shown = [o.toString(), '$o', jsonEncode(o), jsonEncode([o]), jsonEncode({'c': o})];
  return shown.any((s) => s.contains(_id) || s.contains(_secret));
}

SecureJoCredentialsStore _store(_Mem m, {bool plaintext = false, bool lab = false}) =>
    SecureJoCredentialsStore(m,
        probe: JoStorageProbe(isPlaintext: () => plaintext, isLab: () => lab));

const _creds = JoCredentials(clientId: _id, clientSecret: _secret, incomeSourceSeq: '4455');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('JoCredentials لا تكشف قيمها', () {
    test('toString وjsonEncode (مباشراً ومتداخلاً) لا تُظهر السر ولا المعرّف', () {
      expect(_creds.toString(), 'JoCredentials(***)');
      expect(_leaks(_creds), isFalse);
      expect(jsonEncode(_creds), '{"redacted":true}');
    });

    test('طفرة: إزالة الإخفاء ⇒ المُحكِّم يلتقطها', () {
      expect(_leaks(const _Leaky(_id, _secret)), isTrue);
    });

    test('نص toString مثبَّت بـSHA-256 في المصدر', () {
      final src = File('lib/services/e_invoicing/jofotara/jo_credentials_store.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      final m = RegExp(r"String toString\(\) => 'JoCredentials\(\*\*\*\)';").firstMatch(src);
      expect(m, isNotNull, reason: 'إخفاء toString غير موجود');
      expect(sha256.convert(utf8.encode(m!.group(0)!)).toString(),
          '349963970219756769d10b6bbef4b53633d5213435bd4a6c75f5a62f0f99f140');
    });
  });

  group('SecureJoCredentialsStore', () {
    test('الحفظ ثم القراءة يعيد الزوج والتسلسل من المخزن، بمفاتيح متفق عليها', () async {
      final mem = _Mem();
      final s = _store(mem);
      expect(await s.read(), isNull);
      await s.save(_creds);
      expect(mem.data['e_invoice_secret_jofotara'], _secret);
      expect(mem.data['e_invoice_client_id_jofotara'], _id);
      final back = await s.read();
      expect(back!.clientId, _id);
      expect(back.clientSecret, _secret);
      expect(back.incomeSourceSeq, '4455');
    });

    test('clear() يمسحها فتعود القراءة null', () async {
      final mem = _Mem();
      final s = _store(mem);
      await s.save(_creds);
      await s.clear();
      expect(mem.data, isEmpty);
      expect(await s.read(), isNull);
    });

    test('الرفض فوق التخزين النصّي برمز محدد ولا يُكتب شيء', () async {
      final mem = _Mem();
      await expectLater(
        _store(mem, plaintext: true).save(_creds),
        throwsA(isA<JoCredentialsException>().having(
            (e) => e.code, 'code', JoCredentialsErrors.plaintextStorage)),
      );
      expect(mem.writes, 0);
      expect(mem.data, isEmpty);
    });

    test('البناء المعملي يسمح فوق النصّي', () async {
      final mem = _Mem();
      await _store(mem, plaintext: true, lab: true).save(_creds);
      expect(mem.data['e_invoice_client_id_jofotara'], _id);
    });

    test('معرّف فارغ أو نائب ⇒ incomplete', () async {
      final s = _store(_Mem());
      for (final bad in [
        const JoCredentials(clientId: '', clientSecret: _secret),
        const JoCredentials(clientId: _id, clientSecret: '********'),
      ]) {
        await expectLater(
            s.save(bad),
            throwsA(isA<JoCredentialsException>()
                .having((e) => e.code, 'code', JoCredentialsErrors.incomplete)));
      }
    });
  });

  group('المستودع: القاعدة بالنائب والقيم في المخزن', () {
    late AppDatabase db;
    late _Mem mem;
    late DriftEInvoiceRepository repo;

    DriftEInvoiceRepository build({bool plaintext = false}) =>
        DriftEInvoiceRepository(db, mem, joStore: _store(mem, plaintext: plaintext));

    setUp(() {
      db = AppDatabase.forTesting();
      mem = _Mem();
      repo = build();
    });
    tearDown(() => db.close());

    Future<void> saveJo(DriftEInvoiceRepository r,
            {String id = _id, String secret = _secret, bool enabled = true}) =>
        r.saveEInvoiceConfig(
            platform: 'jofotara',
            clientId: id,
            clientSecret: secret,
            registrationNumber: '123456',
            activityCode: '4455',
            isEnabled: enabled);

    test('حفظ الأردن يترك العمودين بالنائب ويضع القيم في المخزن', () async {
      await saveJo(repo);
      final row = (await db.getEInvoiceConfig('jofotara'))!;
      expect(row.clientId, '********');
      expect(row.clientSecret, '********');
      expect(mem.data['e_invoice_client_id_jofotara'], _id);
      expect(mem.data['e_invoice_secret_jofotara'], _secret);
      expect(mem.data['e_invoice_income_seq_jofotara'], '4455');
    });

    test('القراءة عبر المستودع تعيد القيم الحقيقية من المخزن', () async {
      await saveJo(repo);
      final c = (await repo.getActiveEInvoiceConfig('jofotara'))!;
      expect(c.clientId, _id);
      expect(c.clientSecret, _secret);
    });

    test('إعادة الحفظ بالنائب تعني «بلا تغيير»', () async {
      await saveJo(repo);
      await saveJo(repo, id: '********', secret: '********', enabled: false);
      expect(mem.data['e_invoice_client_id_jofotara'], _id);
      expect(mem.data['e_invoice_secret_jofotara'], _secret);
      expect((await db.getEInvoiceConfig('jofotara'))!.isEnabled, isFalse);
    });

    test('الرفض فوق التخزين النصّي: لا صف في القاعدة ولا قيمة في المخزن', () async {
      final r = build(plaintext: true);
      await expectLater(saveJo(r), throwsA(isA<JoCredentialsException>()));
      expect(await db.getEInvoiceConfig('jofotara'), isNull);
      expect(mem.data, isEmpty);
    });

    test('ترحيل قديم: قيم حقيقية في القاعدة تنتقل إلى المخزن ويبقى النائب', () async {
      await db.saveEInvoiceConfig(
          platform: 'jofotara',
          clientId: _id,
          clientSecret: _secret,
          registrationNumber: '123456',
          activityCode: '4455',
          isEnabled: true);
      final c = (await repo.getEInvoiceConfig('jofotara'))!;
      expect(c.clientId, _id);
      expect(c.clientSecret, _secret);
      final row = (await db.getEInvoiceConfig('jofotara'))!;
      expect(row.clientId, '********');
      expect(row.clientSecret, '********');
      expect(mem.data['e_invoice_client_id_jofotara'], _id);
    });

    test('الترحيل لا يجري فوق تخزين نصّي: القاعدة كما هي ولا تُكتب القيم', () async {
      await db.saveEInvoiceConfig(
          platform: 'jofotara',
          clientId: _id,
          clientSecret: _secret,
          registrationNumber: '123456');
      final c = (await build(plaintext: true).getEInvoiceConfig('jofotara'))!;
      expect(c.clientId, _id);
      expect(mem.data, isEmpty);
    });

    test('مصر لا يتغير: المعرّف في القاعدة والسر في المخزن، ولا مفتاح معرّف أردني', () async {
      await repo.saveEInvoiceConfig(
          platform: 'eta',
          clientId: 'eta-cid',
          clientSecret: 'eta-secret',
          registrationNumber: '100-200-300');
      final row = (await db.getEInvoiceConfig('eta'))!;
      expect(row.clientId, 'eta-cid');
      expect(row.clientSecret, '********');
      expect(mem.data['e_invoice_secret_eta'], 'eta-secret');
      expect(mem.data.keys.any((k) => k.contains('client_id')), isFalse);
    });
  });
}
