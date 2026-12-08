// تفعيلُ/إيقافُ المفتاح الرئيسيّ للفوترة (ف-10 وف-5 وف-9):
// مديرُ النظام وحدَه · سببٌ مسجَّل · مرجعُ موافقة الإدارة · نوعُ المكلَّف
// إلزاميّ حيث يشترطه ملفُّ الدولة · تاريخُ بدءٍ لا يسبق التفعيل.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_gate_reader.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_master_switch.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';

void main() {
  late AppDatabase db;
  late int adminId;
  late int cashierId;
  late EInvoiceMasterSwitch sw;

  Future<int> user(String name, {required String role, required bool system}) async {
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: role, isSystemRole: Value(system)));
    // إدراجٌ مباشر: `createUser` يجزّئ Argon2 (بطيء) ويمنع تكرارَ كلمة المرور.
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

  Future<void> expectDenied(Future<Object?> f, String code) async {
    await expectLater(
        f,
        throwsA(isA<EInvoiceSwitchDenied>()
            .having((e) => e.code, 'code', code)));
  }

  Future<List<ActivityLog>> audit() => (db.select(db.activityLogs)
        ..where((a) => a.action.like('einvoice_master_%')))
      .get();

  group('من يملك التفعيل', () {
    test('🔴 غيرُ مدير النظام ⇒ مرفوض، ولا يُكتب شيء', () async {
      await db.setSetting('system_currency', 'EGP');
      await expectDenied(
          sw.enable(
              actorUserId: cashierId, reason: 'س', approvalRef: 'موافقة'),
          'not_system_admin');
      await expectDenied(
          sw.disable(
              actorUserId: cashierId, reason: 'س', approvalRef: 'موافقة'),
          'not_system_admin');
      expect(await db.getSettingValue(kEInvoiceMasterSettingKey), isNull);
      expect(await audit(), isEmpty);
    });

    test('مستخدمٌ مجهولٌ أو بلا دور ⇒ مرفوض', () async {
      await expectDenied(
          sw.enable(actorUserId: 9999, reason: 'س', approvalRef: 'م'),
          'not_system_admin');
    });

    test('دورٌ اسمُه «مدير النظام» غيرُ نظاميّ ⇒ مرفوض (كمنطق الصلاحيات)',
        () async {
      final fake = await user('fake', role: 'مدير النظام ', system: false);
      final fake2 = await user('fake2', role: 'x', system: true);
      for (final id in [fake, fake2]) {
        await expectDenied(
            sw.enable(actorUserId: id, reason: 'س', approvalRef: 'م'),
            'not_system_admin');
      }
    });
  });

  group('السببُ والموافقة إلزاميّان', () {
    test('بلا سبب / بلا مرجع موافقة ⇒ مرفوض', () async {
      await db.setSetting('system_currency', 'EGP');
      await expectDenied(
          sw.enable(actorUserId: adminId, reason: '  ', approvalRef: 'م'),
          'reason_required');
      await expectDenied(
          sw.enable(actorUserId: adminId, reason: 'س', approvalRef: ' '),
          'approval_required');
      await expectDenied(
          sw.disable(actorUserId: adminId, reason: '', approvalRef: 'م'),
          'reason_required');
      expect(await db.getSettingValue(kEInvoiceMasterSettingKey), isNull);
    });
  });

  group('شروطُ التفعيل بحسب الدولة', () {
    test('🔴 الأردن بلا نوع المكلَّف ⇒ مرفوض (ف-5)', () async {
      await db.setSetting('system_currency', 'JOD');
      await expectDenied(
          sw.enable(actorUserId: adminId, reason: 'س', approvalRef: 'م'),
          'taxpayer_kind_required');
      expect(await db.getSettingValue(kEInvoiceMasterSettingKey), isNull);

      await db.setSetting(kEInvoiceTaxpayerKindSettingKey, 'غير صالح');
      await expectDenied(
          sw.enable(actorUserId: adminId, reason: 'س', approvalRef: 'م'),
          'taxpayer_kind_required');
    });

    test('دولةٌ بلا فوترة (محايد) ⇒ مرفوض', () async {
      await db.setSetting(kCountryCodeSettingKey, 'IQ');
      await expectDenied(
          sw.enable(actorUserId: adminId, reason: 'س', approvalRef: 'م'),
          'no_provider');
    });

    test('تاريخُ البدء لا يسبق التفعيل (ف-9)', () async {
      await db.setSetting('system_currency', 'EGP');
      final now = DateTime(2026, 12, 6, 12);
      await expectDenied(
          sw.enable(
              actorUserId: adminId,
              reason: 'س',
              approvalRef: 'م',
              now: now,
              startAt: DateTime(2026, 12, 1)),
          'start_before_activation');
      expect(await db.getSettingValue(kEInvoiceStartAtSettingKey), isNull);
    });
  });

  group('التفعيل والإيقاف', () {
    test('تفعيلُ مصر: يكتب المفتاحَ وتاريخَ البدء والمرجعَ ويُدقَّق بالسبب',
        () async {
      await db.setSetting('system_currency', 'EGP');
      await db.setSetting(kEInvoiceEnabledSettingKey0, 'true');
      final now = DateTime(2026, 12, 6, 12, 30);

      final gate = await sw.enable(
          actorUserId: adminId,
          reason: 'اكتمل الربط',
          approvalRef: 'موافقة-77',
          now: now);

      expect(await db.getSettingValue(kEInvoiceMasterSettingKey), 'on');
      expect(await db.getSettingValue(kEInvoiceStartAtSettingKey),
          now.toIso8601String());
      expect(
          await db.getSettingValue(kEInvoiceApprovalRefSettingKey), 'موافقة-77');
      expect(gate.effective, isTrue);
      // تعديل (الدفعة أ ETA): كان `isTrue`. صارت علامةُ مطابقةِ خدمة مصر false
      // (التوقيعُ الحقيقيُّ غيرُ مبنيّ) فالتفعيلُ يفتح الشروطَ لا الإرسال —
      // وهو الحكمُ الصحيحُ الآن (مقيسٌ أيضاً في einvoice_country_profile_test).
      expect(gate.canTransmit, isFalse);
      expect(gate.reason, EInvoiceGateReason.serviceNotConformant);

      final rows = await audit();
      expect(rows, hasLength(1));
      expect(rows.single.action, 'einvoice_master_on');
      expect(rows.single.userId, adminId);
      expect(rows.single.oldValue, 'off');
      expect(rows.single.newValue, 'on');
      expect(rows.single.description, contains('اكتمل الربط'));
      expect(rows.single.description, contains('موافقة-77'));
    });

    test('الأردن بنوعٍ صالح: يُفعَّل (الشروط) ولا يُسمح الإرسال', () async {
      await db.setSetting('system_currency', 'JOD');
      await db.setSetting(kEInvoiceTaxpayerKindSettingKey, 'income');

      final gate = await sw.enable(
          actorUserId: adminId, reason: 'تجربة', approvalRef: 'م');

      expect(gate.effective, isTrue);
      expect(gate.canTransmit, isFalse);
      expect(gate.reason, EInvoiceGateReason.serviceNotConformant);
    });

    test('الإيقافُ: مطفأٌ ومُدقَّق، وتاريخُ البدء يبقى للتاريخ', () async {
      await db.setSetting('system_currency', 'EGP');
      await sw.enable(
          actorUserId: adminId,
          reason: 'س',
          approvalRef: 'م',
          now: DateTime(2026, 12, 6));

      final gate = await sw.disable(
          actorUserId: adminId, reason: 'عطل تقني', approvalRef: 'م2');

      expect(gate.effective, isFalse);
      expect(await db.getSettingValue(kEInvoiceMasterSettingKey), 'off');
      expect(await db.getSettingValue(kEInvoiceStartAtSettingKey), isNotNull);
      final rows = await audit();
      expect(rows.map((r) => r.action),
          containsAll(['einvoice_master_on', 'einvoice_master_off']));
      expect(rows.last.description, contains('عطل تقني'));
    });

    test('إعادةُ التفعيل تنقل بدءَ الإرسال إلى لحظتها (ما بين الإطفاءِ لا يُرسَل)',
        () async {
      await db.setSetting('system_currency', 'EGP');
      await sw.enable(
          actorUserId: adminId,
          reason: 'س',
          approvalRef: 'م',
          now: DateTime(2026, 12, 6));
      await sw.disable(actorUserId: adminId, reason: 'س', approvalRef: 'م');

      await sw.enable(
          actorUserId: adminId,
          reason: 'س',
          approvalRef: 'م',
          now: DateTime(2026, 12, 20));

      expect((await readEInvoiceGate(db.getSettingValue)).startAt,
          DateTime(2026, 12, 20));
    });
  });

  group('إعداداتٌ منفصلةٌ لكلّ شركة وتسجيلُ المفاتيح', () {
    test('تفعيلُ شركةٍ لا يفعّل أخرى (قاعدةٌ لكلّ شركة)', () async {
      final other = AppDatabase.forTesting();
      addTearDown(other.close);
      await db.setSetting('system_currency', 'EGP');
      await sw.enable(actorUserId: adminId, reason: 'س', approvalRef: 'م');

      expect((await readEInvoiceGate(db.getSettingValue)).effective, isTrue);
      expect((await readEInvoiceGate(other.getSettingValue)).effective, isFalse);
    });

    test('مفاتيحُ التحكّم «إعدادُ إصدار» لا «مملوكةٌ للمضيف» (تهبط ولا تصعد)',
        () {
      for (final k in kEInvoiceControlSettingKeys) {
        expect(isEditionConfigSettingKey(k), isTrue,
            reason: '$k يُكتب محلّياً ولا يصعد عبر POST /api/settings');
        expect(kHostOwnedSettingKeys, isNot(contains(k)),
            reason: '$k في kHostOwnedSettingKeys يحجب الهبوطَ فلا تصل الأجهزةَ');
        expect(isHostOwnedSettingKey(k), isFalse);
      }
    });
  });

  test('القراءةُ الفاشلةُ تُقفِل: لا ترمي وتُعيد مطفأً', () async {
    final g = await readEInvoiceGate((k) async => throw StateError('db down'));
    expect(g.effective, isFalse);
    expect(g.canTransmit, isFalse);
  });
}

/// المرآةُ القديمةُ `einvoice_enabled` (مفتاحٌ نصّيٌّ صرف لتجنّب استيراد نموذجٍ).
const String kEInvoiceEnabledSettingKey0 = 'einvoice_enabled';
