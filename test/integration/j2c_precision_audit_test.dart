// ج2-ج: خمسة بنودِ دقّةٍ وتدقيق (م-ح-54 / 58 / 56 ب / 59 أ / 60 و) على SQLite
// في الذاكرة ببنية الإنتاج (`AppDatabase.forTesting()`).
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/account_purposes/account_mapping_change_guard.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/party_credit_limit_audit.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/database/vat_reconciliation_difference.dart';
import 'package:picpos_erp/data/repositories/default_tax_rate_audit.dart';
import 'package:picpos_erp/domain/models/party_balance_mismatch.dart'
    as domain;
import 'package:picpos_erp/domain/models/return_approval_threshold.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/domain/usecases/treasury/close_safe_usecase.dart';

import '../helpers/shift_drawer_fixture.dart';

class _SafeOnlyRepo implements ITreasuryRepository {
  _SafeOnlyRepo(this.safe);
  final SafeData safe;

  @override
  Future<SafeData?> getSafeById(int id) async => safe;

  @override
  Future<void> closeSafe(int safeId,
      {double? cashAmount, double? bankAmount, String? notes}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  setUp(() {
    db = AppDatabase.forTesting();
    SyncInterceptor.currentUserId = null;
  });
  tearDown(() async {
    SyncInterceptor.currentUserId = null;
    AppConstants.setCurrency('JOD');
    await db.close();
  });

  Future<int> mkUser(String name, {bool manage = false}) async {
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'r_$name'));
    if (manage) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(PermissionCodes.accountingManage)))
          .getSingle();
      await db.addPermissionToRole(role, p.id);
    }
    return db.into(db.users).insert(UsersCompanion.insert(
        username: 'u_$name',
        passwordHash: 'x',
        displayName: name,
        roleId: Value(role)));
  }

  Future<List<ActivityLog>> logs(String action) => (db.select(db.activityLogs)
        ..where((l) => l.action.equals(action)))
      .get();

  group('م-ح-54 المقارنة بالوحدات الصغرى', () {
    for (final (cur, fiveMinor, zero) in [
      ('JOD', 0.005, 0.0), // الدينار 3 خانات: 5 فلوس
      ('EGP', 0.05, 0.0), // الجنيه 2: 5 قروش
    ]) {
      test('$cur: فرق 5 وحدات صغرى = يوجد فرق، والصفر = مُتسوٍّ', () {
        AppConstants.setCurrency(cur);
        final r = ArReconciliation(
          totalCardBalance: 100 + fiveMinor,
          totalGlBalance: 100,
          difference: fiveMinor,
          customerCount: 1,
          receivablesAccountCode: '1',
          receivablesAccountName: 'x',
        );
        expect(r.isBalanced, isFalse);
        expect(
            ArReconciliation(
              totalCardBalance: 100,
              totalGlBalance: 100,
              difference: zero,
              customerCount: 1,
              receivablesAccountCode: '1',
              receivablesAccountName: 'x',
            ).isBalanced,
            isTrue);
        final m = PartyBalanceMismatch(
            partyId: 1, partyName: 'p', isCustomer: true, isSupplier: false,
            cardBalance: 100 + fiveMinor, glBalance: 100, delta: fiveMinor);
        expect(m.isBalanced, isFalse);
        expect(
            domain.PartyBalanceMismatch(
                    partyId: 1, partyName: 'p', isCustomer: true,
                    isSupplier: false, cardBalance: 1, glBalance: 1, delta: fiveMinor)
                .isBalanced,
            isFalse);
        expect(FinancialUtils.hasMinorUnitDifference(fiveMinor), isTrue);
        expect(FinancialUtils.hasMinorUnitDifference(1e-13), isFalse);
        final vat = VatReconciliationResult(
            invoiceOutputVat: 10 + fiveMinor, glOutputVat: 10,
            invoiceInputVat: 5, glInputVat: 5,
            outputVatAccCode: 'o', inputVatAccCode: 'i');
        expect(vat.hasDifference, isTrue);
        expect(vat.inputHasDifference, isFalse);
      });
    }

    for (final (cur, five) in [('JOD', 0.005), ('EGP', 0.05)]) {
      test('$cur: إقفال الخزنة — فرق 5 وحدات صغرى غير متوازن، والصفر متوازن',
          () async {
        AppConstants.setCurrency(cur);
        const safe = SafeData(
            id: 1, name: 's', safeType: 'cash', balance: 100,
            isDefault: true, isActive: true);
        final uc = CloseSafeUseCase(_SafeOnlyRepo(safe));
        final off = await uc.execute(
            safeId: safe.id, actualBalance: safe.balance + five);
        expect(off.isBalanced, isFalse);
        final exact =
            await uc.execute(safeId: safe.id, actualBalance: safe.balance);
        expect(exact.isBalanced, isTrue);
      });

      test('$cur: فرق الوردية 5 وحدات صغرى يُرحَّل قيدَ تسوية، والصفر لا قيد',
          () async {
        AppConstants.setCurrency(cur);
        final role = await db.into(db.roles).insert(
            RolesCompanion.insert(name: 'cashier_$cur'));
        final cashier = await db.createUser(
            username: 'cash_$cur',
            password: 'test123',
            displayName: 'كاشير',
            roleId: role);
        Future<List<JournalEntryData>> je(int shiftId) =>
            (db.select(db.journalEntries)
                  ..where((j) =>
                      j.referenceType.equals('shift_close') &
                      j.referenceId.equals(shiftId)))
                .get();
        await giveTill(db, cashier);
        final s1 = await db.openShift(cashier, 1000.0);
        await db.closeShiftWithAudit(s1, 1000.0 - five);
        expect(await je(s1), isNotEmpty, reason: 'فرق $five يُرحَّل');
        await giveTill(db, cashier);
        final s2 = await db.openShift(cashier, 1000.0);
        await db.closeShiftWithAudit(s2, 1000.0);
        expect(await je(s2), isEmpty, reason: 'فرق صفر لا قيد');
      });
    }

    test('غبار الفاصلة العائمة دون نصف وحدة = متطابق', () {
      for (final cur in ['JOD', 'EGP']) {
        AppConstants.setCurrency(cur);
        expect(FinancialUtils.hasMinorUnitDifference(0.1 + 0.2 - 0.3), isFalse);
        expect(FinancialUtils.hasMinorUnitDifference(-1e-12), isFalse);
      }
    });

    test('getPartyBalanceMismatches يُظهر فرق 5 فلوس ولا يُظهر الصفر', () async {
      AppConstants.setCurrency('JOD');
      final account = await (db.select(db.accounts)
            ..where((a) => a.accountNature.equals('detail'))
            ..limit(1))
          .getSingle();
      await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'مطابق', accountId: Value(account.id), balance: const Value(0)));
      expect(await db.getPartyBalanceMismatches(), isEmpty);
      await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'فرق5', accountId: Value(account.id), balance: const Value(0.005)));
      final mm = await db.getPartyBalanceMismatches();
      expect(mm.map((m) => m.partyName), ['فرق5']);
      expect(mm.single.isBalanced, isFalse);
    });

    test('الطفرة: مصدر المقارنات لا يحوي تسامحاً ثابتاً 0.01', () {
      // `.abs() < 0.01` / `.abs() > 0.01` / `tolerance = 0.01` خارج التعليقات؛
      // (مرشِّحات «رصيد غير تافه» في تقادم الذمم ليست مطابقة فتبقى).
      final fixed = RegExp(r'^(?!\s*//).*(abs\(\)\s*(<=?|>=?)\s*0\.01|tolerance\s*=\s*0\.01)',
          multiLine: true);
      for (final f in [
        'lib/data/database/daos/party_models.dart',
        'lib/domain/models/party_balance_mismatch.dart',
        'lib/domain/usecases/treasury/close_safe_usecase.dart',
        'lib/data/database/daos/treasury_shift_dao.dart',
        'lib/data/database/daos/party_reconciliation_dao.dart',
      ]) {
        expect(fixed.hasMatch(File(f).readAsStringSync()), isFalse, reason: f);
      }
    });
  });

  group('م-ح-58 الربط المحاسبي', () {
    Future<int> anyAccount() async =>
        (await (db.select(db.accounts)
                  ..where((a) => a.accountNature.equals('detail'))
                  ..limit(1))
                .getSingle())
            .id;

    test('بلا الصلاحية: مرفوض ولا يُكتب شيء ولا سجل', () async {
      final u = await mkUser('nop');
      final acc = await anyAccount();
      await expectLater(
          db.setAccountMapping('zz_purpose', acc, actorUserId: u),
          throwsA(isA<PermissionDeniedException>()));
      expect(await db.currentAccountMappingAccountId('zz_purpose', null), isNull);
      await expectLater(db.deleteAccountMappingFor('zz_purpose', actorUserId: u),
          throwsA(isA<PermissionDeniedException>()));
      await expectLater(db.resetToDefaultMappings(actorUserId: u),
          throwsA(isA<PermissionDeniedException>()));
      expect(await logs(kAccountMappingChangeAction), isEmpty);
    });

    test('بالصلاحية: يُحفظ ويُدقَّق بالقيمتين، ثم يُحذف ويُدقَّق', () async {
      final u = await mkUser('mgr', manage: true);
      final accs = await (db.select(db.accounts)
            ..where((a) => a.accountNature.equals('detail'))
            ..limit(2))
          .get();
      await db.setAccountMapping('zz_purpose', accs[0].id, actorUserId: u);
      await db.setAccountMapping('zz_purpose', accs[1].id, actorUserId: u);
      final l = await logs(kAccountMappingChangeAction);
      expect(l, hasLength(2));
      l.sort((a, b) => a.id.compareTo(b.id));
      expect(l[0].oldValue, 'غير مربوط');
      expect(l[1].oldValue, contains(accs[0].code));
      expect(l[1].newValue, contains(accs[1].code));
      expect(l[1].userId, u);
      await db.deleteAccountMappingFor('zz_purpose', actorUserId: u);
      final d = await logs(kAccountMappingDeleteAction);
      expect(d.single.oldValue, contains(accs[1].code));
      expect(d.single.newValue, 'غير مربوط');
    });

    test('التهيئة/النظام (بلا مستخدم) لا تُرفض ولا تُدقَّق', () async {
      final acc = await anyAccount();
      await db.setAccountMapping('zz_purpose', acc);
      await db.resetToDefaultMappings();
      expect(await logs(kAccountMappingChangeAction), isEmpty);
      expect(await logs(kAccountMappingResetAction), isEmpty);
    });

    test('المستخدم المسجَّل (ambient) بلا الصلاحية يُرفض', () async {
      final u = await mkUser('amb');
      SyncInterceptor.currentUserId = u;
      await expectLater(db.setAccountMapping('zz_purpose', await anyAccount()),
          throwsA(isA<PermissionDeniedException>()));
    });

    test('فشل كتابة السجل يُلغي التغيير', () async {
      final u = await mkUser('mgr2', manage: true);
      final acc = await anyAccount();
      await db.customStatement('DROP TABLE activity_logs');
      await expectLater(
          db.setAccountMapping('zz_purpose', acc, actorUserId: u), throwsA(anything));
      expect(await db.currentAccountMappingAccountId('zz_purpose', null), isNull);
    });
  });

  group('م-ح-56 (ب) النسبة الافتراضية للضريبة', () {
    test('تغيير النسبة يُسجَّل بالقيمتين؛ ثبات القيمة أو أول كتابة لا يُسجَّل', () async {
      final u = await mkUser('tax');
      SyncInterceptor.currentUserId = u;
      await setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.14');
      expect(await logs('settings_change'), isEmpty, reason: 'أول كتابة');
      await setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.14');
      await setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.140');
      expect(await logs('settings_change'), isEmpty);
      await setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.16');
      final l = await logs('settings_change');
      expect(l.single.oldValue, '0.140');
      expect(l.single.newValue, '0.16');
      expect(l.single.userId, u);
      expect(l.single.description, contains('pos_default_tax_rate'));
      expect(await db.getSettingValue('pos_default_tax_rate'), '0.16');
    });

    test('مفتاح آخر لا يُدقَّق، وفشل السجل يلغي الحفظ', () async {
      final u = await mkUser('tax2');
      SyncInterceptor.currentUserId = u;
      await setSettingWithTaxRateAudit(db, 'zz_other', '1');
      await setSettingWithTaxRateAudit(db, 'zz_other', '2');
      expect(await logs('settings_change'), isEmpty);
      await setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.14');
      await db.customStatement('DROP TABLE activity_logs');
      await expectLater(
          setSettingWithTaxRateAudit(db, 'pos_default_tax_rate', '0.16'),
          throwsA(anything));
      expect(await db.getSettingValue('pos_default_tax_rate'), '0.14');
    });
  });

  group('م-ح-59 (أ) حد الائتمان', () {
    Future<Party> mkParty(double limit) async {
      final id = await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'عميل حد', creditLimit: Value(limit)));
      return (await db.getPartyById(id))!;
    }

    test('تعديل الحد يُسجَّل بالقديم والجديد والمستخدم', () async {
      final u = await mkUser('cl');
      final p = await mkParty(100);
      await db.updateParty(p.copyWith(creditLimit: 250), actorUserId: u);
      final l = await logs(kCreditLimitChangeAction);
      expect(l.single.oldValue, startsWith('100'));
      expect(l.single.newValue, startsWith('250'));
      expect(l.single.userId, u);
      expect(l.single.entityId, p.id);
    });

    test('تعديل بلا تغيير الحد لا يسجّل', () async {
      final p = await mkParty(100);
      await db.updateParty(p.copyWith(name: 'اسم جديد'));
      expect(await logs(kCreditLimitChangeAction), isEmpty);
    });

    test('فشل كتابة السجل يوقف الحفظ (لا يُبتلع)', () async {
      final p = await mkParty(100);
      await db.customStatement('DROP TABLE activity_logs');
      await expectLater(
          db.updateParty(p.copyWith(creditLimit: 999)), throwsA(anything));
      expect((await db.getPartyById(p.id))!.creditLimit, 100);
    });
  });

  group('م-ح-60 (و) حد اعتماد المرتجع', () {
    test('قراءة فاشلة أو قيمة غير مقروءة ⇒ استثناء (رفض الترحيل)', () async {
      await expectLater(
          loadReturnApprovalThreshold(() async => throw StateError('db')),
          throwsA(isA<ReturnThresholdUnavailableException>()));
      for (final bad in ['abc', '-5', 'NaN', 'Infinity']) {
        await expectLater(loadReturnApprovalThreshold(() async => bad),
            throwsA(isA<ReturnThresholdUnavailableException>()),
            reason: bad);
      }
      expect(const ReturnThresholdUnavailableException().message, contains('تعذّرت'));
    });

    test('غياب الإعداد/الفراغ/الصفر = لا حد؛ والرقم يُقرأ', () async {
      expect(await loadReturnApprovalThreshold(() async => null), 0);
      expect(await loadReturnApprovalThreshold(() async => ' '), 0);
      expect(await loadReturnApprovalThreshold(() async => '0'), 0);
      expect(await loadReturnApprovalThreshold(() async => '500.5'), 500.5);
      await db.setSetting(kReturnApprovalThresholdKey, '300');
      expect(
          await loadReturnApprovalThreshold(
              () => db.getSettingValue(kReturnApprovalThresholdKey)),
          300);
    });

    test('الشاشتان تستعملان المحمِّل ولا تبتلعان', () {
      for (final f in [
        'lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart',
        'lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart',
      ]) {
        final s = File(f).readAsStringSync();
        expect(s, contains('loadReturnApprovalThreshold'), reason: f);
        expect(s, isNot(contains('proceed without threshold check')), reason: f);
      }
    });
  });
}
