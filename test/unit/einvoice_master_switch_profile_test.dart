// الواجهةُ الإداريّة للفوترة: كتابةُ الدولة ونوعِ المكلَّف وقراءةُ اللقطة.
//
// `EInvoiceMasterSwitch.setProfile` الطريقُ الوحيد الذي تكتب به الواجهةُ
// `country_code` و`einvoice_taxpayer_kind`: مديرُ النظام وحدَه، والمفتاحُ
// مطفأ، وبتدقيق. و`snapshot` يجمع ما تعرضه شاشةُ التفعيل في قراءةٍ واحدة.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_master_switch.dart';

void main() {
  late AppDatabase db;
  late int adminId;
  late int cashierId;
  late EInvoiceMasterSwitch sw;

  Future<int> user(String name,
      {required String role, required bool system}) async {
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: role, isSystemRole: Value(system)));
    return db.into(db.users).insert(UsersCompanion.insert(
        username: name,
        passwordHash: 'x',
        displayName: name,
        roleId: Value(roleId)));
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    adminId = await user('adm', role: 'مدير النظام', system: true);
    cashierId = await user('cash', role: 'كاشير', system: false);
    sw = EInvoiceMasterSwitch(db);
  });

  tearDown(() => db.close());

  Future<void> expectDenied(Future<Object?> f, String code) => expectLater(
      f,
      throwsA(isA<EInvoiceSwitchDenied>()
          .having((e) => e.code, 'code', code)));

  group('setProfile', () {
    test('مديرُ النظام يكتب الدولةَ ونوعَ المكلَّف ويُدقَّق', () async {
      await sw.setProfile(
          actorUserId: adminId,
          countryCode: 'JO',
          taxpayerKind: TaxpayerKind.generalSales);
      expect(await db.getSettingValue(kCountryCodeSettingKey), 'JO');
      expect(await db.getSettingValue(kEInvoiceTaxpayerKindSettingKey),
          'general_sales');
      final logs = await (db.select(db.activityLogs)
            ..where((a) => a.action.equals('einvoice_profile_set')))
          .get();
      expect(logs, hasLength(1));
      expect(logs.single.description, contains('JO'));
    });

    test('«غير ذلك» يُخزَّن رمزاً محايداً لا يفعّل أيَّ منصّة', () async {
      await sw.setProfile(actorUserId: adminId, countryCode: 'OTHER');
      expect(
          resolveCountryProfile(
                  countryCode: await db.getSettingValue(kCountryCodeSettingKey))
              .hasProvider,
          isFalse);
    });

    test('🔴 غيرُ مدير النظام ⇒ مرفوضٌ ولا يُكتب شيء', () async {
      await expectDenied(
          sw.setProfile(actorUserId: cashierId, countryCode: 'EG'),
          'not_system_admin');
      expect(await db.getSettingValue(kCountryCodeSettingKey), isNull);
    });

    test('🔴 والمفتاحُ مفعَّلٌ ⇒ مرفوض (أوقفه أولاً بسببٍ وموافقة)', () async {
      await sw.setProfile(actorUserId: adminId, countryCode: 'EG');
      await sw.enable(
          actorUserId: adminId, reason: 'تشغيل', approvalRef: 'موافقة-1');
      await expectDenied(
          sw.setProfile(actorUserId: adminId, countryCode: 'JO'),
          'master_on');
      expect(await db.getSettingValue(kCountryCodeSettingKey), 'EG');
    });

    test('رمزُ دولةٍ فارغٌ ⇒ مرفوض', () async {
      await expectDenied(
          sw.setProfile(actorUserId: adminId, countryCode: '  '),
          'invalid_country');
    });
  });

  group('snapshot', () {
    test('افتراضيُّ التثبيت: مطفأ بلا تاريخٍ ولا تغييرٍ سابق', () async {
      final s = await sw.snapshot();
      expect(s.gate.effective, isFalse);
      expect(s.gate.reason, EInvoiceGateReason.masterOff);
      expect(s.lastChange, isNull);
      expect(s.approvalRef, isNull);
    });

    test('بعد التفعيل: تاريخُ البدء ومرجعُ الموافقة وآخرُ تغيير', () async {
      await sw.setProfile(actorUserId: adminId, countryCode: 'EG');
      await sw.enable(
          actorUserId: adminId, reason: 'تشغيل', approvalRef: 'موافقة-7');
      final s = await sw.snapshot();
      expect(s.gate.effective, isTrue);
      expect(s.gate.startAt, isNotNull);
      expect(s.approvalRef, 'موافقة-7');
      expect(s.lastChange?.action, 'einvoice_master_on');
      expect(s.lastChange?.userName, 'adm');
    });

    test('آخرُ تغييرٍ هو الأحدث (إيقافٌ بعد تفعيل)', () async {
      await sw.setProfile(actorUserId: adminId, countryCode: 'EG');
      await sw.enable(
          actorUserId: adminId, reason: 'تشغيل', approvalRef: 'م1');
      await sw.disable(
          actorUserId: adminId, reason: 'إيقاف', approvalRef: 'م2');
      final s = await sw.snapshot();
      expect(s.lastChange?.action, 'einvoice_master_off');
      expect(s.gate.effective, isFalse);
    });
  });
}
