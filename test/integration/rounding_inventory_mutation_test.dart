// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب — إثبات أن الاختبارات الملزِمة تكتشف عيباً مُضمَّناً (طفرة).
// ═══════════════════════════════════════════════════════════════════════════
//
// لا يُعدَّل lib/. المولِّد هنا نسخة اختبارية محلية تبني قيد بيع بالنمط المطلوب
// في ح-5 (الإيراد يُشتقّ بالطرح من الإجمالي المقرَّب، والضريبة تُقرَّب سطراً
// سطراً) ثم تُرحَّل بالكاتب الحقيقي، وتُقاس بأداة الجرد نفسها المستعملة في
// الاختبارات الملزِمة. الطفرة: تعطيل التقريب/الاشتقاق بالطرح (يبني الإيراد من
// مجموع خام لكل سطر). المتوقع: النسخة السليمة صفر باقٍ، والطافرة يرفضها الكاتب (ح-5 (ج): كان
// يحجز الباقي على فروق التقريب) فيفشل معيار `zeroResidual` الذي تحرسه الاختبارات.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

import '../helpers/rounding_inventory_probe.dart';

/// صافي سطور خام (قبل الضريبة) بكسور تتجاوز ثلاث خانات.
const _nets = <double>[1.1114, 2.2224, 0.3334, 4.4446];
const _rate = 16.0;

void main() {
  late AppDatabase db;
  late RoundingProbe probe;
  late int cashId;
  late int salesId;
  late int vatId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
    cashId = (await db.getLeafAccountByPurpose('cash'))!.id;
    salesId = (await db.getLeafAccountByPurpose('sales'))!.id;
    vatId = (await db.getLeafAccountByPurpose('output_vat'))!.id;
  });
  tearDown(() => db.close());

  Future<int> post(List<JournalLine> lines) => db.createJournalEntry(
        description: 'قيد طفرة',
        date: DateTime.now(),
        lines: lines,
        referenceType: 'test_je',
      );

  /// المولِّد السليم: ضريبة كل سطر مقرَّبة، الإجمالي مقرَّب، الإيراد بالطرح.
  List<JournalLine> correct() {
    final vat = _nets
        .map((n) => FinancialUtils.calculateTaxAmount(FinancialUtils.round(n), _rate))
        .fold<double>(0, (s, v) => s + v);
    final net = _nets.fold<double>(0, (s, n) => s + FinancialUtils.round(n));
    final total = FinancialUtils.round(net + vat);
    return [
      JournalLine(accountId: cashId, debit: total),
      JournalLine(accountId: vatId, credit: FinancialUtils.round(vat)),
      JournalLine(accountId: salesId, credit: FinancialUtils.round(total - vat)),
    ];
  }

  /// الطفرة: تعطيل التقريب والاشتقاق بالطرح (كل سطر إيراد وضريبة خام على حدة).
  List<JournalLine> mutant() {
    final rawVat = _nets.map((n) => n * _rate / 100).toList();
    final total = _nets.fold<double>(0, (s, n) => s + n * (1 + _rate / 100));
    return [
      JournalLine(accountId: cashId, debit: total),
      for (var i = 0; i < _nets.length; i++) ...[
        JournalLine(accountId: salesId, credit: _nets[i]),
        JournalLine(accountId: vatId, credit: rawVat[i]),
      ],
    ];
  }

  test('السليم: صفر باقٍ بلا سطر فرق تقريب (يمرّ معيار zeroResidual)', () async {
    final p = await probe.run(() async {
      await post(correct());
    });
    // ignore: avoid_print
    print(p.describe('MUT correct'));
    expect(p.zeroResidual, isTrue, reason: p.describe('MUT correct'));
  });

  test('الطافر: باقٍ ≠ 0 وسطر فرق تقريب (يفشل معيار zeroResidual)', () async {
    final p = await probe.run(() async {
      await post(mutant());
    });
    // ignore: avoid_print
    print(p.describe('MUT mutant'));
    // ح-5 (ج): الكاتب لم يعد يحجز الباقي على فروق التقريب — يرفض القيد.
    expect(p.posted, isFalse, reason: 'الكاتب يجب أن يرفض القيد الطافر');
    expect(p.zeroResidual, isFalse,
        reason: 'الطفرة يجب أن تُقتل: ${p.describe("MUT mutant")}');
    expect(p.entries, isEmpty, reason: 'لا قيد نصف محفوظ');
    expect(p.roundingLines, 0, reason: 'لا سطر على فروق التقريب');
    expect(p.error.toString(), contains('خطأ في قيد اليومية'));
    expect(p.error.toString(), contains('لا يساوي الدائن'));
  });
}
