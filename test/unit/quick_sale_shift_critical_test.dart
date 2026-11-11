// «الحد الحرج» لفرق الوردية (`critdiff`) — قرار المالك: لا رفضَ أبداً؛
// فوق `diffmax` سببٌ مكتوب، وفوق هذا الحد اعتمادُ مدير. الافتراضُ بلا حد.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';

QuickSalePolicyValues _v(Map<String, String> m) => QuickSalePolicyValues(m);

void main() {
  group('صفُّ critdiff', () {
    final row = kQuickSaleRows.firstWhere((r) => r.id == 'critdiff');

    test('مفتاحُه وعنوانُه وخياراتُه كما قرّر المالك', () {
      expect(row.settingKey, 'pos_shift_critical_threshold');
      expect(row.kind, QuickSaleControl.pill);
      expect(row.title, 'الحد الحرج (يتطلب موافقة مدير)');
      expect(row.options, ['بلا حد', '١٠٠', '٥٠٠', '١٠٠٠']);
      expect(row.defaultIndex, 0, reason: 'الافتراضيّ «بلا حد».');
      expect(row.enforced, isTrue);
    });

    test('يقع بعد diffmax في خطوة الوردية', () {
      final shift = kQuickSaleSteps.last;
      final ids = [for (final g in shift.rows) g.id];
      expect(ids.indexOf('critdiff'), ids.indexOf('diffmax') + 1);
    });
  });

  group('quickSaleShiftCriticalLimit', () {
    test('الافتراضُ بلا حد (null) لا صفر', () {
      expect(quickSaleShiftCriticalLimit(const QuickSalePolicyValues({})),
          isNull);
    });

    test('كلُّ فهرس يُترجَم: بلا حد · ١٠٠ · ٥٠٠ · ١٠٠٠', () {
      const expected = <double?>[null, 100, 500, 1000];
      for (var i = 0; i < expected.length; i++) {
        expect(
          quickSaleShiftCriticalLimit(
              _v({'pos_shift_critical_threshold': '$i'})),
          expected[i],
          reason: 'الفهرسُ $i',
        );
      }
    });
  });

  group('quickSaleShiftNeedsApproval', () {
    test('بلا حد ⇒ لا اعتماد مهما كبر الفرق', () {
      expect(
        quickSaleShiftNeedsApproval(difference: -1e9, limit: null),
        isFalse,
      );
    });

    test('بالقيمة المطلقة: العجزُ كالفائض، والتساوي لا يتجاوز', () {
      expect(quickSaleShiftNeedsApproval(difference: -300, limit: 100), isTrue);
      expect(quickSaleShiftNeedsApproval(difference: 300, limit: 100), isTrue);
      expect(quickSaleShiftNeedsApproval(difference: -100, limit: 100), isFalse);
      expect(quickSaleShiftNeedsApproval(difference: 99.99, limit: 100), isFalse);
    });

    test('الفرقُ الحاكم أكبرُ القنوات مطلقاً — لا مجموعُها المقاصَّ', () {
      final governing =
          quickSaleGoverningShiftDiff(cash: -300, bank: 300, click: 0);
      expect(governing, 300, reason: 'المجموعُ صفرٌ ويُخفي العجز');
      expect(
        quickSaleShiftNeedsApproval(difference: governing, limit: 100),
        isTrue,
      );
    });

    test('طبقتان مستقلّتان: سببٌ فوق diffmax، واعتمادٌ فوق critdiff', () {
      final v = _v({
        'pos_shift_diff_threshold': '1', // ٢٠
        'pos_shift_critical_threshold': '2', // ٥٠٠
      });
      final reasonLimit = quickSaleShiftDiffLimit(v);
      final critical = quickSaleShiftCriticalLimit(v);
      // ٣٠٠: سببٌ نعم، اعتمادٌ لا.
      expect(quickSaleShiftDiffNeedsReason(difference: -300, limit: reasonLimit),
          isTrue);
      expect(quickSaleShiftNeedsApproval(difference: -300, limit: critical),
          isFalse);
      // ٦٠٠: الاثنان.
      expect(quickSaleShiftNeedsApproval(difference: -600, limit: critical),
          isTrue);
      // ١٠: لا هذا ولا ذاك — ويُغلَق مع قيد تسوية تلقائي.
      expect(quickSaleShiftDiffNeedsReason(difference: -10, limit: reasonLimit),
          isFalse);
    });
  });
}
