// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — إقفال السنة المالية والأصول الثابتة (بيع/إعادة
// تقييم) بعد إهلاك غير مقرَّب.
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md.
//  • الإقفال (accounting_fiscal_dao.dart:222): يرحّل كل حساب إيراد/مصروف بصافٍ
//    `> 0.001` فقط، بينما سطر الأرباح المحتجزة يُشتقّ من `netProfit` المستقل
//    (`:197`)؛ فحسابٌ صافيه وحدة صغرى واحدة (0.001) يسقط من الأسطر ويبقى في الربح.
//  • الأصول: سجل الأصل يخزّن الإهلاك خاماً (DEFECT-212) فيصل خاماً إلى قيد البيع.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

import '../helpers/rounding_inventory_probe.dart';

void main() {
  late AppDatabase db;
  late RoundingProbe probe;
  late int fyId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
  });
  tearDown(() => db.close());

  group('C1 إقفال السنة المالية (closeFiscalYear)', () {
    Future<void> post(String dr, String cr, double amount, DateTime at) async {
      final d = await db.getAccountByCode(dr);
      final c = await db.getAccountByCode(cr);
      await db.createJournalEntry(
        description: 'قيد C1',
        date: at,
        lines: [
          JournalLine(accountId: d!.id, debit: amount),
          JournalLine(accountId: c!.id, credit: amount),
        ],
      );
    }

    Future<PathProbe> close(double tinyRevenue) async {
      fyId = await db.into(db.fiscalYears).insert(FiscalYearsCompanion(
            name: const Value('2026'),
            startDate: Value(DateTime(2026, 1, 1)),
            endDate: Value(DateTime(2026, 12, 31)),
            isCurrent: const Value(true),
            isClosed: const Value(false),
          ));
      await post('1111', '4121', 10.0, DateTime(2026, 3, 5));
      if (tinyRevenue > 0) {
        await post('1111', '4111', tinyRevenue, DateTime(2026, 3, 6));
      }
      await db.generatePeriodsForYear(
          fyId, DateTime(2026, 1, 1), DateTime(2026, 12, 31));
      await db.customStatement(
          'UPDATE accounting_periods SET is_closed = 1 WHERE year = 2026');
      return probe.run(() => db.closeFiscalYear(fyId, 1));
    }

    test('إيرادان صافيهما 10.000 و0.100: قيد الإقفال بلا باقٍ', () async {
      final p = await close(0.1);
      // ignore: avoid_print
      print(p.describe('C1 close clean'));
      expect(p.posted, isTrue, reason: p.describe('C1'));
      expect(p.zeroResidual, isTrue, reason: p.describe('C1 clean'));
    });

    test('الوضع الحالي: حساب إيراد صافيه 0.001 يسقط من الأسطر فيبقى باقٍ ≠ 0',
        () async {
      final p = await close(0.001);
      // ignore: avoid_print
      print(p.describe('C1 close tiny 0.001 (current)'));
      expect(p.posted, isTrue, reason: p.describe('C1b'));
      expect(p.roundingLines, greaterThan(0), reason: p.describe('C1b'));
    });

    test('المواصفة: إقفال بحساب إيراد صافيه 0.001 بلا باقٍ قبل الكاتب', () async {
      final p = await close(0.001);
      expect(p.zeroResidual, isTrue, reason: p.describe('C1b spec'));
    },
        skip: 'DEFECT-220: إقفال السنة (accounting_fiscal_dao.dart:197,222): باقٍ '
            '±1 وحدة صغرى مع حساب إيراد صافيه 0.001 (الحد > 0.001 يُسقطه من '
            'الأسطر بينما netProfit يشمله)');
  });

  group('A1 الأصول الثابتة بعد إهلاك خام (بيع / إعادة تقييم)', () {
    Future<int> assetAfter12Months() async {
      final asset = (await db.getAccountByCode('1213'))!;
      final acc = (await db.getAccountByCode('1219'))!;
      final cat = await db.createAssetCategory(
        name: 'فئة A1',
        defaultUsefulLife: 3,
        defaultDepreciationMethod: 'straight_line',
        accountId: asset.id,
        depreciationAccountId: acc.id,
      );
      final id = await db.createFixedAsset(
        code: 'A1-A',
        name: 'أصل A1',
        categoryId: cat,
        purchasePrice: 1000,
        purchaseDate: DateTime(2026, 1, 1),
        usefulLifeYears: 3,
      );
      for (var m = 1; m <= 12; m++) {
        await db.runMonthlyDepreciation(DateTime(2026, m, 28));
      }
      return id;
    }

    test('بيع الأصل بعد 12 قسطاً (الإهلاك المخزَّن خام 333.3333…)', () async {
      final id = await assetAfter12Months();
      final p = await probe.run(() => db.disposeAsset(id,
          disposalValue: 700.5, disposalDate: DateTime(2026, 12, 31)));
      // ignore: avoid_print
      print(p.describe('A1 disposeAsset after raw depreciation'));
      expect(p.posted, isTrue, reason: p.describe('A1'));
      expect(p.zeroResidual, isTrue, reason: p.describe('A1 dispose'));
    });

    test('إعادة تقييم الأصل بقيمة عادلة 700.1234', () async {
      final id = await assetAfter12Months();
      final p = await probe.run(
          () => db.revalueAsset(id, newFairValue: 700.1234));
      // ignore: avoid_print
      print(p.describe('A1 revalueAsset'));
      expect(p.posted, isTrue, reason: p.describe('A1b'));
      expect(p.zeroResidual, isTrue, reason: p.describe('A1 revalue'));
    });
  });
}
