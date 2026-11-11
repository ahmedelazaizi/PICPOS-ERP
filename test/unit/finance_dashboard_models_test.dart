// test/unit/finance_dashboard_models_test.dart
//
// الدوالُّ الخالصة لـ«الأداء المالي»: فصلُ النقد/البنك، هامشُ الربح، أكبرُ
// المصروفات + «أخرى»، تحويلُ السلسلة الشهريّة، ومجموعُ حالات النتيجة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';

void main() {
  group('splitCashAndBank', () {
    const safes = [
      SafeBalance(type: 'cash', balance: 100, branchId: 1),
      SafeBalance(type: 'bank', balance: 900, branchId: 1),
      SafeBalance(type: 'cash', balance: 50, branchId: 2),
      SafeBalance(type: 'electronic', balance: 7, branchId: null),
    ];

    test('كلُّ ما ليس bank يُحسب نقداً', () {
      final r = splitCashAndBank(safes);
      expect(r.cash, 157);
      expect(r.bank, 900);
      expect(r.total, 1057);
    });

    test('تضييقٌ على فرع: الصندوقُ بلا فرعٍ يُحسب دائماً', () {
      final r = splitCashAndBank(safes, branchId: 1);
      expect(r.cash, 107); // 100 + الإلكترونيّ بلا فرع
      expect(r.bank, 900);
    });

    test('قائمةٌ فارغة ⇒ أصفار', () {
      final r = splitCashAndBank(const []);
      expect(r.total, 0);
    });
  });

  group('grossMarginPct', () {
    test('الحالةُ العاديّة', () => expect(grossMarginPct(200, 50), 25));
    test('بلا إيراد ⇒ 0 لا قسمةَ على صفر', () {
      expect(grossMarginPct(0, 10), 0);
      expect(grossMarginPct(0, 0), 0);
    });
    test('هامشٌ سالب لخسارةٍ إجماليّة', () => expect(grossMarginPct(100, -20), -20));
  });

  group('topNExpenses', () {
    List<Map<String, dynamic>> rows(Map<String, num> m) =>
        [for (final e in m.entries) {'name': e.key, 'amount': e.value}];

    test('أكبرُ ٥ + أخرى، والنسبُ مجموعُها 100', () {
      final r = topNExpenses(rows({
        'إيجار': 800, 'كهرباء': 200, 'رواتب': 500, 'صيانة': 100,
        'دعاية': 50, 'نقل': 30, 'قرطاسية': 20,
      }), otherLabel: 'أخرى');
      expect(r.map((s) => s.name),
          ['إيجار', 'رواتب', 'كهرباء', 'صيانة', 'دعاية', 'أخرى']);
      expect(r.last.amount, 50); // نقل + قرطاسية
      expect(r.fold<double>(0, (s, e) => s + e.percent), closeTo(100, 1e-9));
      expect(r.first.percent, closeTo(800 / 1700 * 100, 1e-9));
    });

    test('بلا باقٍ لا شريحةَ «أخرى»', () {
      final r = topNExpenses(rows({'إيجار': 70, 'كهرباء': 30}));
      expect(r, hasLength(2));
      expect(r.any((s) => s.name == 'أخرى'), isFalse);
    });

    test('البنودُ الصفريّةُ والسالبةُ تُهمَل ولا نسبَ سالبة', () {
      final r = topNExpenses(rows({'إيجار': 100, 'عكس': -40, 'صفر': 0}));
      expect(r.single.name, 'إيجار');
      expect(r.single.percent, 100);
    });

    test('لا مصروفات ⇒ قائمةٌ فارغة', () {
      expect(topNExpenses(const []), isEmpty);
      expect(topNExpenses(rows({'عكس': -5})), isEmpty);
    });
  });

  group('toMonthlyPoints', () {
    Map<String, dynamic> row(String ym, num sales, num cogs, num exp) => {
          'ym': ym,
          'net_sales': sales * 1.1,
          'net_sales_ex_tax': sales,
          'cogs': cogs,
          'expenses': exp,
        };

    test('مرتّبٌ زمنياً والربحُ الإجماليّ = المبيعات − التكلفة (بلا ضريبة)', () {
      final p = toMonthlyPoints([
        row('2026-03', 300, 100, 10),
        row('2026-01', 100, 40, 5),
      ]);
      expect(p.map((e) => e.month), ['2026-01', '2026-03']);
      expect(p.first.sales, 100);
      expect(p.first.grossProfit, 60);
      expect(p.last.expenses, 10);
    });

    test('آخرُ ستّة أشهر فقط', () {
      final p = toMonthlyPoints([
        for (var m = 1; m <= 9; m++)
          row('2026-${m.toString().padLeft(2, '0')}', m * 10, 0, 0),
      ]);
      expect(p, hasLength(6));
      expect(p.first.month, '2026-04');
      expect(p.last.month, '2026-09');
    });

    test('صفٌّ بلا شهرٍ يُتجاهَل وقيمٌ ناقصةٌ تُعدّ صفراً', () {
      final p = toMonthlyPoints([
        {'ym': null, 'net_sales_ex_tax': 5},
        {'ym': '2026-02'},
      ]);
      expect(p, hasLength(1));
      expect(p.single.sales, 0);
      expect(p.single.grossProfit, 0);
    });
  });

  test('FinanceResult: القفلُ والبيانات نوعان مختلفان', () {
    const FinanceResult<int> locked = FinanceLocked();
    const FinanceResult<int> data = FinanceData(3);
    String describe(FinanceResult<int> r) => switch (r) {
          FinanceLocked() => 'locked',
          FinanceData(:final value) => 'data:$value',
        };
    expect(describe(locked), 'locked');
    expect(describe(data), 'data:3');
  });
}
