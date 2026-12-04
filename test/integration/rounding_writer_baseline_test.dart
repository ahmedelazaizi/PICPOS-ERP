// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب — خط أساس الكاتب `writer_tolerance_baseline` (ح-5 الخطوة أ).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/final_alignment_part1.md §1-د «ح-5 بالتفصيل» (الأسطر
// 98-130) و.agents/qa/rounding_inventory_report.md.
//
// هذه الاختبارات **تصف السلوك الحالي** لكاتب القيد `createJournalEntry` وحراسه
// حرفياً، وستتغير عند الخطوة (ج) «قلب الحد إلى صفر»:
//   (أ) باقٍ ≤ 0.010 ⇒ سطر على حساب الغرض `rounding_difference` (اليوم).
//   (ب) باقٍ > 0.010 ⇒ رفض بنص ثابت يصنّفه عامل المزامنة رسالة ميتة.
//   (ج) وضع العميل بلا الحساب ⇒ دمج الباقي في أكبر طرف في الجهة الناقصة.
//   (د) الحراس الأربعة تقرأ الحد نفسه (0.01 = 10 وحدات صغرى).
//
// عند قلب الحد إلى صفر تُقلب التوقعات المسمّاة `writer_tolerance_baseline`
// ولا تُحذف. لا تغيير في lib/ ولا في اختبار قائم.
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

  group('$_tag (أ): باقٍ ≤ 0.010 ⇒ سطر rounding_difference يُكتب اليوم', () {
    test('الحد نفسه: 0.01 = 10 وحدات صغرى عند ثلاث خانات', () {
      expect(FinancialUtils.balanceTolerance, 0.01);
      expect(FinancialUtils.balanceToleranceMinorUnits, 10);
    });

    test('باقٍ +1 وحدة صغرى ⇒ سطر دائن 0.001 ويتوازن القيد', () async {
      final id = await post([
        JournalLine(accountId: cashId, debit: 100.001),
        JournalLine(accountId: salesId, credit: 100.000),
      ]);
      final lines = await linesOf(id);
      final r = lines.where((l) => l.accountId == roundingId).toList();
      expect(r, hasLength(1), reason: '$_tag: سطر فرق تقريب يُكتب');
      expect(minor(r.single.credit), 1);
      expect(r.single.debit, 0);
      final d = lines.fold<int>(0, (s, l) => s + minor(l.debit));
      final c = lines.fold<int>(0, (s, l) => s + minor(l.credit));
      expect(d, c);
      expect(JournalEntryDiagnostics.lastRoundingAdjustment,
          closeTo(0.001, 1e-9));
    });

    test('الكاتب يقرّب كل سطر على حدة: ثلاثة أسطر 0.3334 ⇒ باقٍ −1', () async {
      // كل سطر يصير 0.333 فمجموع المدين 0.999 مقابل دائن 1.000.
      final id = await post([
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: cashId, debit: 0.3334),
        JournalLine(accountId: salesId, credit: 1.0),
      ]);
      final r = (await linesOf(id)).where((l) => l.accountId == roundingId);
      expect(r, hasLength(1), reason: '$_tag: الباقي من تقريب السطور');
      expect(minor(r.single.debit), 1);
    });

    test('باقٍ عند الحد بالضبط (10 وحدات) ⇒ يُكتب سطر 0.010', () async {
      final id = await post([
        JournalLine(accountId: cashId, debit: 100.010),
        JournalLine(accountId: salesId, credit: 100.000),
      ]);
      final r = (await linesOf(id)).where((l) => l.accountId == roundingId);
      expect(r, hasLength(1));
      expect(minor(r.single.credit), 10);
    });

    test('قيد متوازن بالوحدات الصغرى ⇒ لا سطر فرق تقريب', () async {
      final id = await post([
        JournalLine(accountId: cashId, debit: 114.000),
        JournalLine(accountId: salesId, credit: 100.000),
        JournalLine(accountId: salesId, credit: 14.000),
      ]);
      expect((await linesOf(id)).where((l) => l.accountId == roundingId),
          isEmpty);
    });
  });

  group('$_tag (ب): باقٍ > 0.010 ⇒ رفض', () {
    test('11 وحدة صغرى ⇒ يرفض بنص الرسالة الميتة ولا يكتب شيئاً', () async {
      final before = (await db.select(db.journalEntries).get()).length;
      Object? err;
      try {
        await post([
          JournalLine(accountId: cashId, debit: 100.011),
          JournalLine(accountId: salesId, credit: 100.000),
        ]);
      } catch (e) {
        err = e;
      }
      expect(err, isNotNull, reason: '$_tag: فوق الحد يُرفض');
      expect(err.toString(), contains('خطأ في قيد اليومية'));
      expect(err.toString(), contains('لا يساوي الدائن'));
      expect((await db.select(db.journalEntries).get()).length, before);
    });
  });

  group('$_tag (ج): وضع العميل بلا حساب الغرض ⇒ دمج في أكبر طرف', () {
    test('بلا سطر إضافي: الباقي في أكبر ساق دائنة', () async {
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
        final id = await post([
          JournalLine(accountId: cashId, debit: 100.001),
          JournalLine(accountId: salesId, credit: 100.000),
        ]);
        final lines = await linesOf(id);
        expect(lines, hasLength(2), reason: '$_tag: لا سطر ظاهر');
        expect(minor(lines.firstWhere((l) => l.accountId == salesId).credit),
            100001,
            reason: '$_tag: دُمج الباقي في أكبر طرف ناقص');
      } finally {
        SyncInterceptor.instance = prev;
      }
    });
  });

  group('$_tag (د): الحراس الأخرى تقرأ الحد نفسه', () {
    test('FinancialUtils.assertBalanced: 0.009 يمرّ و0.011 يُرفض', () {
      FinancialUtils.assertBalanced(100.009, 100.000);
      expect(() => FinancialUtils.assertBalanced(100.011, 100.000),
          throwsA(isA<UnbalancedJournalException>()));
    });

    test('assertBalanced عند الحد بالضبط يقارن عائماً (فرق 0.010 ⇒ يُرفض) '
        'بينما الكاتب يقبله', () {
      // الكاتب: 10 وحدات ≤ 10 ⇒ مقبول. assertBalanced: 0.010000000000005 >
      // 0.01 ⇒ مرفوض. تباين الحارسين عند الحد نفسه (يُوحَّد مع قلب الحد صفراً).
      expect(() => FinancialUtils.assertBalanced(100.010, 100.000),
          throwsA(isA<UnbalancedJournalException>()),
          reason: '$_tag: مقارنة عائمة');
    });

    test('المواصفة: assertBalanced يتّفق مع الكاتب عند الحد بالوحدات الصغرى', () {
      FinancialUtils.assertBalanced(100.010, 100.000);
    },
        skip: 'DEFECT-218: FinancialUtils.assertBalanced (financial_utils.dart:'
            '92-93): يرفض فرق 10 وحدات صغرى (0.010000000000005 عائماً > 0.01) '
            'بينما الكاتب يقبله (10 ≤ 10)؛ المقارنة عائمة لا بالوحدات الصغرى');

    test('JournalBalance.isBalanced: 10 وحدات متوازن و11 غير متوازن', () {
      expect(const JournalBalance(debit: 1.010, credit: 1.0).isBalanced, true);
      expect(
          const JournalBalance(debit: 1.011, credit: 1.0).isBalanced, false);
    });

    test('مصنع القيود ومزامنة القيود تقرآن الحد من المصدر الواحد', () {
      final factory = readLibrarySource('lib/services/journal_entry_factory.dart');
      expect(factory.contains('balanceToleranceMinorUnits'), isTrue,
          reason: '$_tag: حارس المصنع بالوحدات الصغرى');
      final sync = readLibrarySource(
          'lib/services/sync/strategies/journal_sync_strategy.dart');
      expect(sync.contains('FinancialUtils.balanceTolerance'), isTrue,
          reason: '$_tag: مقارنة عائمة بالحد نفسه');
      final writer =
          readLibrarySource('lib/data/database/daos/accounting_dao_writes.dart');
      expect(writer.contains('balanceToleranceMinorUnits'), isTrue);
      expect(writer.contains("'rounding_difference'"), isTrue,
          reason: '$_tag: الكاتب يكتب على rounding_difference');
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
