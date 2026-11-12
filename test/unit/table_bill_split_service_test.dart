import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/services/table_bill_split_service.dart';

typedef _Item = ({int itemId, String name, double quantity, double unitPrice});

List<BillSplitLine> _lines(List<_Item> items,
    {double discount = 0, double taxRate = 0}) {
  final gross = items.fold<double>(0, (s, i) => s + i.quantity * i.unitPrice);
  final net = gross - discount;
  final totals = <int, double>{};
  for (final i in items) {
    final base = i.quantity * i.unitPrice * (gross > 0 ? net / gross : 1);
    totals[i.itemId] = double.parse((base * (1 + taxRate)).toStringAsFixed(3));
  }
  return TableBillSplitService.buildLines(
      items: items, lineTotals: totals, discountTotal: discount);
}

void main() {
  final items = <_Item>[
    (itemId: 1, name: 'شاورما', quantity: 3, unitPrice: 7.123),
    (itemId: 2, name: 'كولا', quantity: 2, unitPrice: 5.0),
    (itemId: 3, name: 'بطاطا', quantity: 1, unitPrice: 4.333),
  ];

  test('كلُّ بندٍ لشخصٍ: المجموعُ = إجماليُّ الطاولة بالضبط', () {
    final lines = _lines(items, discount: 1.5, taxRate: 0.16);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 3,
      assignments: {
        1: {0: 3},
        2: {1: 2},
        3: {2: 1},
      },
    );
    expect(r.hasUnassigned, isFalse);
    expect(r.reconciles, isTrue);
    expect(r.isReady, isTrue);
  });

  test('تقسيمُ كمّيّةٍ (1 من 3) مع ضريبةٍ وخصمٍ: يتطابق المجموعُ للوحدة', () {
    final lines = _lines(items, discount: 1.5, taxRate: 0.16);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 3,
      assignments: {
        1: {0: 1, 1: 1, 2: 1},
        2: {0: 1, 2: 1},
        3: {1: 1},
      },
    );
    expect(r.reconciles, isTrue);
    expect(r.personsTotalUnits, r.tableTotalUnits);
    // مكوّناتُ كلّ شخصٍ تجمع مجموعَه.
    for (final p in r.persons) {
      expect(p.subtotalUnits - p.discountUnits + p.taxUnits + p.serviceUnits,
          p.totalUnits);
    }
    // مجموعُ مكوّنات الأشخاص = مكوّنات الطاولة.
    expect(r.persons.fold<int>(0, (s, p) => s + p.discountUnits),
        TableBillSplitService.toUnits(1.5));
  });

  test('الباقي الكسريُّ على آخر شخصٍ في البند (قسمةُ 10.000 على 3)', () {
    final lines = _lines([
      (itemId: 1, name: 'طبقٌ', quantity: 3, unitPrice: 3.334),
    ]);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 3,
      assignments: {
        1: {0: 1, 1: 1, 2: 1}
      },
    );
    expect(r.persons[0].totalUnits, 3334);
    expect(r.persons[1].totalUnits, 3334);
    expect(r.persons[2].totalUnits, 3334);
    final odd = _lines([
      (itemId: 1, name: 'x', quantity: 3, unitPrice: 3.3333),
    ]);
    final r2 = TableBillSplitService.compute(
      lines: odd,
      personCount: 3,
      assignments: {
        1: {0: 1, 1: 1, 2: 1}
      },
    );
    expect(r2.reconciles, isTrue);
    expect(r2.persons[2].totalUnits >= r2.persons[0].totalUnits, isTrue);
  });

  test('كميّةٌ كسريّة (0.5) وغيرُ المُسنَد يُكتشف ولا يُحسب متطابقاً', () {
    final lines = _lines([
      (itemId: 1, name: 'x', quantity: 2, unitPrice: 4.0),
    ]);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 2,
      assignments: {
        1: {0: 0.5, 1: 1}
      },
    );
    expect(r.unassigned, {1: 0.5});
    expect(r.isReady, isFalse);
    expect(r.reconciles, isFalse);
    expect(() => TableBillSplitService.toPlan(r),
        throwsA(isA<SplitPlanException>()));
  });

  test('إسنادٌ يتجاوز الكميّة يُرفَض', () {
    final lines = _lines([
      (itemId: 1, name: 'x', quantity: 2, unitPrice: 4.0),
    ]);
    expect(
      () => TableBillSplitService.compute(
        lines: lines,
        personCount: 2,
        assignments: {
          1: {0: 2, 1: 1}
        },
      ),
      throwsA(isA<SplitPlanException>()),
    );
  });

  test('عددُ الأشخاص خارج 2..12 يُرفَض', () {
    expect(
        () => TableBillSplitService.compute(
            lines: const [], personCount: 1, assignments: const {}),
        throwsA(isA<SplitPlanException>()));
    expect(
        () => TableBillSplitService.compute(
            lines: const [], personCount: 13, assignments: const {}),
        throwsA(isA<SplitPlanException>()));
  });

  test('توزيعٌ بالتساوي: لا يبقى شيءٌ بلا صاحب، والمجموعُ مطابق (12 شخصاً)', () {
    final lines = _lines(items, discount: 2, taxRate: 0.16);
    for (final n in [2, 3, 5, 12]) {
      final a = TableBillSplitService.distributeEvenly(
          lines: lines, personCount: n);
      final r = TableBillSplitService.compute(
          lines: lines, personCount: n, assignments: a);
      expect(r.hasUnassigned, isFalse, reason: 'n=$n');
      expect(r.reconciles, isTrue, reason: 'n=$n');
    }
  });

  test('أسماءُ الأشخاص اختياريّة وتسميةُ السجلّ ثابتة', () {
    final lines = _lines(items);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 2,
      names: ['سالم', ' '],
      assignments: TableBillSplitService.distributeEvenly(
          lines: lines, personCount: 2),
    );
    expect(r.persons[0].name, 'سالم');
    expect(r.persons[1].name, splitPartLabel(1));
    expect(r.persons[0].label, splitPartLabel(0));
    final plan = TableBillSplitService.toPlan(r);
    expect(plan.producesSeparateInvoices, isTrue);
    expect(plan.parts.first.displayName, 'سالم');
    expect(plan.parts.fold<double>(0, (s, p) => s + p.amount),
        closeTo(TableBillSplitService.fromUnits(r.tableTotalUnits), 1e-9));
  });

  test('شخصٌ بلا بنود يُستبعد من الخطّة، وشخصٌ واحدٌ فقط غيرُ جاهز', () {
    final lines = _lines(items);
    final r = TableBillSplitService.compute(
      lines: lines,
      personCount: 3,
      assignments: {
        1: {0: 3},
        2: {0: 2},
        3: {0: 1},
      },
    );
    expect(r.activePersons.length, 1);
    expect(r.isReady, isFalse);
  });
}
