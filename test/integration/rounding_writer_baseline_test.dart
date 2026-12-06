// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب — خط أساس الكاتب `writer_tolerance_baseline`، مقلوباً عند
// ح-5 الخطوة (ج): «قلب الحد إلى صفر».
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/final_alignment_part1.md §1-د و.agents/qa/rounding_inventory_report.md
// و.agents/qa/rounding_fix_c_report.md.
//
// كانت هذه الاختبارات تصف السلوك القديم لكاتب القيد (باقٍ ≤ 0.010 يُحجز على
// `rounding_difference`؛ وضع العميل يمتص الباقي في أكبر طرف). بعد الخطوة (ج):
//   (أ) أي باقٍ ≠ 0 (ولو وحدة صغرى واحدة) ⇒ رفض ولا سطر على الغرض.
//   (ب) رفض بنص ثابت يصنّفه عامل المزامنة رسالة ميتة (محفوظ حرفياً).
//   (ج) وضع العميل لا يمتص الباقي: رفض كذلك.
//   (د) الحراس الأربعة تتفق عند الوحدة الصغرى الواحدة (تسامح = 0).
// التوقعات المسمّاة `writer_tolerance_baseline` قُلبت ولم تُحذف.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/journal_balance.dart';
import 'package:picpos_erp/services/journal_entry_diagnostics.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/library_source.dart';

const _tag = 'writer_tolerance_baseline';

void main() {
  late AppDatabase db;
  late int cashId;
  late int salesId;
  late int roundingId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    cashId = (await db.getLeafAccountByPurpose('cash'))!.id;
    salesId = (await db.getLeafAccountByPurpose('sales'))!.id;
    roundingId = (await db.getLeafAccountByPurpose('rounding_difference'))!.id;
    JournalEntryDiagnostics.lastRoundingAdjustment = 0;
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Future<int> post(List<JournalLine> lines) => db.createJournalEntry(
        description: 'قيد $_tag',
        date: DateTime.now(),
        lines: lines,
        referenceType: 'test_je', // غير آلي ⇒ لا حارس تكرار
      );

  Future<List<JournalEntryLine>> linesOf(int id) => (db
          .select(db.journalEntryLines)
        ..where((l) => l.entryId.equals(id)))
      .get();

  int minor(double v) => FinancialUtils.toMinorUnits(v);

  Future<void> expectRejected(List<JournalLine> lines) async {
    final before = (await db.select(db.journalEntries).get()).length;
    Object? err;
    try {
      await post(lines);
    } catch (e) {
      err = e;
    }
    expect(err, isNotNull, reason: '$_tag: الباقي ≠ 0 يُرفض');
    expect(err.toString(), contains('خطأ في قيد اليومية'));
    expect(err.toString(), contains('لا يساوي الدائن'));
    expect((await db.select(db.journalEntries).get()).length, before);
    final onRounding = (await db.select(db.journalEntryLines).get())
        .where((l) => l.accountId == roundingId);
    expect(onRounding, isEmpty, reason: '$_tag: لا حجز على فروق التقريب');
  }

  group('$_tag (أ): أي باقٍ ≠ 0 ⇒ رفض ولا سطر rounding_difference', () {
    test('تسامحُ القيد صفر؛ والتسامح العائم لأغراض المطابقة فقط', () {
      expect(FinancialUtils.balanceTolerance, 0.01);
      expect(FinancialUtils.balanceToleranceMinorUnits, 0);
    });

    test('باقٍ +1 وحدة صغرى ⇒ رفض', () async {
      await expectRejected([
        JournalLine(accountId: cashId, debit: 100.001),
        JournalLine(accountId: salesId, credit: 100.000),
      ]);
      expect(JournalEntryDiagnostics.lastRoundingAdjustment, 0);
    });

    test('الكاتب يقرّب كل سطر على حدة: ثلاثة أسطر 0.3334 ⇒ باقٍ −1 ⇒ رفض',
        () async {
      // كل سطر يصير 0.333 فمجموع المدين 0.999 مقابل دائن 1.000.
      await expectRejected([
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: salesId, credit: 1.0),
      ]);
    });

    test('باقٍ 10 وحدات (الحد القديم) ⇒ يُرفض الآن', () async {
      await expectRejected([
        JournalLine(accountId: cashId, debit: 100.010),
        JournalLine(accountId: salesId, credit: 100.000),
      ]);
    });

    test('قيد متوازن بالوحدات الصغرى ⇒ يُرحَّل بلا سطر فرق تقريب', () async {
      final id = await post([
        JournalLine(accountId: cashId, debit: 114.000),
        JournalLine(accountId: salesId, credit: 100.000),
        JournalLine(accountId: salesId, credit: 14.000),
      ]);
      final lines = await linesOf(id);
      expect(lines.where((l) => l.accountId == roundingId), isEmpty);
      final d = lines.fold<int>(0, (s, l) => s + minor(l.debit));
      final c = lines.fold<int>(0, (s, l) => s + minor(l.credit));
      expect(d, c);
    });
  });

  group('$_tag (ب): نص الرفض الميت محفوظ', () {
    test('11 وحدة صغرى ⇒ يرفض بالجزأين العربيين ولا يكتب شيئاً', () async {
      await expectRejected([
        JournalLine(accountId: cashId, debit: 100.011),
        JournalLine(accountId: salesId, credit: 100.000),
      ]);
    });
  });

  group('$_tag (ج): وضع العميل بلا حساب الغرض ⇒ لا امتصاص', () {
    test('الباقي يُرفض ولا يُدمج في أكبر ساق', () async {
      await (db.delete(db.accountMappings)
            ..where((m) => m.purpose.equals('rounding_difference')))
          .go();
      await (db.delete(db.accounts)..where((a) => a.id.equals(roundingId)))
          .go();
      expect(await db.getLeafAccountByPurpose('rounding_difference'), isNull,
          reason: 'شرط الاختبار: الحساب غير متاح محلياً');
      final prev = SyncInterceptor.instance;
      SyncInterceptor.instance = _ClientModeInterceptor();
      try {
        final before = (await db.select(db.journalEntries).get()).length;
        Object? err;
        try {
          await post([
            JournalLine(accountId: cashId, debit: 100.001),
            JournalLine(accountId: salesId, credit: 100.000),
          ]);
        } catch (e) {
          err = e;
        }
        expect(err, isNotNull, reason: '$_tag: لا امتصاص في أكبر طرف');
        expect(err.toString(), contains('لا يساوي الدائن'));
        expect((await db.select(db.journalEntries).get()).length, before);
      } finally {
        SyncInterceptor.instance = prev;
      }
    });
  });

  group('$_tag (د): الحراس الأخرى تتفق عند الوحدة الصغرى الواحدة', () {
    test('FinancialUtils.assertBalanced: 0.001 يُرفض وصفر يمرّ', () {
      FinancialUtils.assertBalanced(100.000, 100.000);
      expect(() => FinancialUtils.assertBalanced(100.001, 100.000),
          throwsA(isA<UnbalancedJournalException>()));
      expect(() => FinancialUtils.assertBalanced(100.010, 100.000),
          throwsA(isA<UnbalancedJournalException>()),
          reason: '$_tag: الحد القديم صار مرفوضاً');
    });

    test('JournalBalance.isBalanced: وحدة واحدة غير متوازن', () {
      expect(const JournalBalance(debit: 1.000, credit: 1.0).isBalanced, true);
      expect(
          const JournalBalance(debit: 1.001, credit: 1.0).isBalanced, false);
    });

    test('المصنع ومزامنة القيود والكاتب تقرأ الحد من المصدر الواحد', () {
      final factory = readLibrarySource('lib/services/journal_entry_factory.dart');
      expect(factory.contains('balanceToleranceMinorUnits'), isTrue,
          reason: '$_tag: حارس المصنع بالوحدات الصغرى');
      final sync = readLibrarySource(
          'lib/services/sync/strategies/journal_sync_strategy.dart');
      expect(sync.contains('balanceToleranceMinorUnits'), isTrue,
          reason: '$_tag: مزامنة القيود بالوحدات الصغرى');
      expect(sync.contains('FinancialUtils.balanceTolerance)'), isFalse);
      final writer =
          readLibrarySource('lib/data/database/daos/accounting_dao_writes.dart');
      expect(writer.contains('balanceToleranceMinorUnits'), isTrue);
      expect(writer.contains("'rounding_difference'"), isFalse,
          reason: '$_tag: الكاتب لا يكتب على rounding_difference');
    });
  });
}

class _ClientModeInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
