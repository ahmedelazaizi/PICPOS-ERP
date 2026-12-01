// ت-2 (قرار المحاسب 30-11-2026 س-4): الإقفال بالتسلسل الزمني وإعادة الفتح
// بالتسلسل العكسي، في كل مسار يغيّر حالة الفترة:
// `closeAccountingPeriod` · `reopenAccountingPeriod` ·
// `reopenAccountingPeriodWithAudit` · `closeFiscalYear`.
// لا مسار HTTP/مضيف يكتب `accounting_periods.is_closed` (بحث lib/services/api:
// القراءة فقط)، فالمسارات الأربعة هي كل ما يلزم اختباره.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/fiscal_permission_codes.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;

  setUp(() async {
    w = await ScenarioWorld.create();
    await w.grant(FiscalPermissionCodes.fiscalPeriodClose);
    await w.grant(FiscalPermissionCodes.fiscalYearClose);
    await w.grant(PermissionCodes.modifyClosedPeriod);
  });
  tearDown(() => w.dispose());

  Future<int> year(int y) async {
    final id = await w.db.createFiscalYear(
        name: 'FY $y', startDate: DateTime(y), endDate: DateTime(y, 12, 31));
    await w.db.generatePeriodsForYear(id, DateTime(y), DateTime(y, 12, 31));
    return id;
  }

  Future<AccountingPeriodData> per(int y, int m) => (w.db
          .select(w.db.accountingPeriods)
        ..where((p) => p.year.equals(y) & p.month.equals(m)))
      .getSingle();

  Future<void> je(int y, int m) async {
    final cash = (await w.db.getAccountByCode('1111'))!;
    final rev = (await w.db.getAccountByCode('4121'))!;
    await w.db.createJournalEntry(
        description: 'seq $y/$m',
        date: DateTime(y, m, 10),
        referenceType: 'opening_balance',
        lines: [
          JournalLine(accountId: cash.id, debit: 10),
          JournalLine(accountId: rev.id, credit: 10),
        ]);
  }

  Future<bool> isClosed(int y, int m) async => (await per(y, m)).isClosed;

  Future<void> close(int y, int m) async =>
      w.db.closeAccountingPeriod((await per(y, m)).id, w.userId);
  Future<void> reopen(int y, int m) async =>
      w.db.reopenAccountingPeriod((await per(y, m)).id, w.userId);
  Future<void> reopenAudit(int y, int m) async =>
      w.db.reopenAccountingPeriodWithAudit(
          periodId: (await per(y, m)).id, userId: w.userId, reason: 'تصحيح');

  Matcher blockedWith(String s) =>
      throwsA(predicate((e) => e.toString().contains(s)));

  Future<List<ActivityLog>> logs(String action) => (w.db.select(w.db.activityLogs)
        ..where((a) => a.action.equals(action))
        ..orderBy([(a) => OrderingTerm.asc(a.id)]))
      .get();

  group('أ. إقفال بالتسلسل وإعادة فتح بالعكس', () {
    setUp(() async {
      await year(2031);
      await je(2031, 2);
      await je(2031, 3);
      await je(2031, 5);
    });

    test('إقفال آذار وشباط مفتوح ⇒ مرفوض برسالة تسمّي شباط', () async {
      final feb = await per(2031, 2);
      await expectLater(close(2031, 3), blockedWith('أقفل أولاً: ${feb.name}'));
      expect(await isClosed(2031, 3), isFalse);
    });

    test('إقفال شباط ثم آذار ⇒ ينجح', () async {
      await close(2031, 2);
      await close(2031, 3);
      expect(await isClosed(2031, 2), isTrue);
      expect(await isClosed(2031, 3), isTrue);
    });

    test('إعادة فتح شباط وآذار مقفل ⇒ مرفوض برسالة تسمّي آذار', () async {
      await close(2031, 2);
      await close(2031, 3);
      final mar = await per(2031, 3);
      await expectLater(reopen(2031, 2), blockedWith('أعد فتح ${mar.name} أولاً'));
      expect(await isClosed(2031, 2), isTrue);
      await reopen(2031, 3);
      await reopen(2031, 2);
      expect(await isClosed(2031, 2), isFalse);
    });

    test('الرسالة تسمّي أحدث فترة مقفلة (أول ما يُعاد فتحه)', () async {
      await close(2031, 2);
      await close(2031, 3);
      await close(2031, 4);
      await close(2031, 5);
      final may = await per(2031, 5);
      await expectLater(reopen(2031, 2), blockedWith('أعد فتح ${may.name} أولاً'));
    });
  });

  group('ب. الفترات الافتتاحية الفارغة', () {
    test('فترة النشاط الأولى تُقفل والفترات الفارغة قبلها مفتوحة (الاستثناء)',
        () async {
      await year(2031);
      await je(2031, 3);
      await close(2031, 3);
      expect(await isClosed(2031, 3), isTrue);
      expect(await isClosed(2031, 1), isFalse);
    });

    test('بلا أي نشاط في الشركة يُقفل أي شهر', () async {
      await year(2031);
      await close(2031, 6);
      expect(await isClosed(2031, 6), isTrue);
    });

    test('فترة فارغة بين فترتين فيهما نشاط تمنع الإقفال اللاحق', () async {
      await year(2031);
      await je(2031, 2);
      await je(2031, 5);
      await close(2031, 2);
      final mar = await per(2031, 3);
      await expectLater(close(2031, 5), blockedWith('أقفل أولاً: ${mar.name}'));
      await close(2031, 3);
      final apr = await per(2031, 4);
      await expectLater(close(2031, 5), blockedWith('أقفل أولاً: ${apr.name}'));
      await close(2031, 4);
      await close(2031, 5);
      expect(await isClosed(2031, 5), isTrue);
    });

    test('سند قبض/صرف يُحسب نشاطاً (يمنع استثناء الفترات قبله)', () async {
      await year(2031);
      await w.db.into(w.db.payments).insert(PaymentsCompanion.insert(
          paymentNumber: 'PAY-SEQ-1',
          paymentDate: DateTime(2031, 2, 5),
          amount: 5,
          safeId: w.cashSafeId,
          paymentType: 'receipt'));
      await je(2031, 4);
      final feb = await per(2031, 2);
      await expectLater(close(2031, 4), blockedWith('أقفل أولاً: ${feb.name}'));
    });
  });

  group('ج. عبر سنتين ماليتين', () {
    late int y1;
    late int y2;
    setUp(() async {
      y1 = await year(2031);
      y2 = await year(2032);
      await je(2031, 12);
      await je(2032, 1);
    });

    test('إقفال كانون الثاني 2032 وكانون الأول 2031 مفتوح ⇒ مرفوض', () async {
      final dec = await per(2031, 12);
      await expectLater(close(2032, 1), blockedWith('أقفل أولاً: ${dec.name}'));
      await close(2031, 12);
      await close(2032, 1);
      expect(await isClosed(2032, 1), isTrue);
    });

    test('إعادة فتح كانون الأول 2031 وكانون الثاني 2032 مقفل ⇒ مرفوض', () async {
      await close(2031, 12);
      await close(2032, 1);
      final jan = await per(2032, 1);
      await expectLater(
          reopen(2031, 12), blockedWith('أعد فتح ${jan.name} أولاً'));
      await expectLater(
          reopenAudit(2031, 12), blockedWith('أعد فتح ${jan.name} أولاً'));
      await reopen(2032, 1);
      await reopen(2031, 12);
      expect(await isClosed(2031, 12), isFalse);
    });

    test('إقفال السنة 2032 والسنة 2031 مفتوحة ⇒ مرفوض؛ 2031 ثم 2032 ⇒ ينجح',
        () async {
      await (w.db.update(w.db.accountingPeriods)
            ..where((p) => p.fiscalYearId.isIn([y1, y2])))
          .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
      await expectLater(
          w.db.closeFiscalYear(y2, w.userId), blockedWith('أقفل أولاً: FY 2031'));
      expect((await logs('period_close_blocked')).single.entityType,
          'fiscal_year');
      await w.db.closeFiscalYear(y1, w.userId);
      await w.db.closeFiscalYear(y2, w.userId);
      final fy2 = await (w.db.select(w.db.fiscalYears)
            ..where((f) => f.id.equals(y2)))
          .getSingle();
      expect(fy2.isClosed, isTrue);
    });
  });

  group('د. كل مسار إعادة فتح يرفض القاعدة نفسها', () {
    setUp(() async {
      await year(2031);
      await je(2031, 2);
      await je(2031, 3);
      await close(2031, 2);
      await close(2031, 3);
    });

    test('reopenAccountingPeriodWithAudit يرفض ثم ينجح بالعكس', () async {
      final mar = await per(2031, 3);
      await expectLater(
          reopenAudit(2031, 2), blockedWith('أعد فتح ${mar.name} أولاً'));
      expect(await isClosed(2031, 2), isTrue);
      await reopenAudit(2031, 3);
      await reopenAudit(2031, 2);
      expect(await isClosed(2031, 2), isFalse);
    });

    test('reopenAccountingPeriod يرفض الفترة نفسها', () async {
      final mar = await per(2031, 3);
      await expectLater(
          reopen(2031, 2), blockedWith('أعد فتح ${mar.name} أولاً'));
    });

    test('reopenAccountingPeriodWithAudit يرفض فترة في سنة مقفلة كالأخرى',
        () async {
      final fy = (await w.db.getFiscalYearByDate(DateTime(2031, 3, 1)))!;
      await (w.db.update(w.db.fiscalYears)..where((f) => f.id.equals(fy.id)))
          .write(const FiscalYearsCompanion(isClosed: Value(true)));
      await expectLater(reopenAudit(2031, 3), blockedWith('سنة مالية مقفلة'));
      await expectLater(reopen(2031, 3), blockedWith('سنة مالية مقفلة'));
    });
  });

  group('هـ. سجل النشاط', () {
    setUp(() async {
      await year(2031);
      await je(2031, 2);
      await je(2031, 3);
    });

    test('رفض الإقفال يُسجَّل period_close_blocked بالسبب (بعد التراجع)',
        () async {
      final mar = await per(2031, 3);
      final feb = await per(2031, 2);
      await expectLater(close(2031, 3), throwsA(isA<Exception>()));
      final l = await logs('period_close_blocked');
      expect(l, hasLength(1));
      expect(l.single.entityType, 'accounting_period');
      expect(l.single.entityId, mar.id);
      expect(l.single.userId, w.userId);
      expect(l.single.description, contains('أقفل أولاً: ${feb.name}'));
      expect(await logs('close'), isEmpty);
    });

    test('رفض إعادة الفتح يُسجَّل period_reopen_blocked بالسبب', () async {
      await close(2031, 2);
      await close(2031, 3);
      final mar = await per(2031, 3);
      final feb = await per(2031, 2);
      await expectLater(reopenAudit(2031, 2), throwsA(isA<Exception>()));
      await expectLater(reopen(2031, 2), throwsA(isA<Exception>()));
      final l = await logs('period_reopen_blocked');
      expect(l, hasLength(2));
      expect(l.first.entityId, feb.id);
      expect(l.first.description, contains('أعد فتح ${mar.name} أولاً'));
    });

    test('الإقفال الناجح يكتب close وإعادة الفتح الناجحة reopen', () async {
      await close(2031, 2);
      await close(2031, 3);
      await reopen(2031, 3);
      expect(await logs('close'), hasLength(2));
      expect(await logs('reopen'), hasLength(1));
      expect(await logs('period_close_blocked'), isEmpty);
    });
  });
}
