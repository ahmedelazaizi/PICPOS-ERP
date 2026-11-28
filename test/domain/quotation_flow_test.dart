// P5-أ (خ-11): خريطة انتقالات حالة العرض — جدولٌ بكل أزواج الحالات.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_flow.dart';

void main() {
  const states = ['draft', 'approved', 'converted', 'cancelled'];
  // المسموح صراحةً (من ← إلى)، ما عدا from == to.
  const allowed = {
    'draft→approved',
    'draft→converted', // التحويل المباشر من مسودة (QuotationConversionService)
    'draft→cancelled',
    'approved→converted',
    'approved→cancelled',
  };

  test('كل أزواج الحالات الأربع: 16 زوجاً، 5 انتقالات + 4 تطابقات مسموحة و7 مرفوضة', () {
    var ok = 0;
    var no = 0;
    for (final f in states) {
      for (final t in states) {
        final expected = f == t || allowed.contains('$f→$t');
        expect(quotationTransitionAllowed(f, t), expected, reason: '$f→$t');
        expected ? ok++ : no++;
      }
    }
    expect(ok, 9);
    expect(no, 7);
  });

  test('الحالتان النهائيتان converted وcancelled لا تخرجان إلى أي حالة أخرى', () {
    for (final f in const ['converted', 'cancelled']) {
      for (final t in states.where((s) => s != f)) {
        expect(quotationTransitionAllowed(f, t), isFalse, reason: '$f→$t');
      }
    }
  });

  test('لا رجوع من approved إلى draft', () {
    expect(quotationTransitionAllowed('approved', 'draft'), isFalse);
  });

  test('حالة غير معروفة (مصدراً أو هدفاً) مرفوضة حتى عند التطابق', () {
    for (final bogus in const ['expired', 'sent', 'accepted', 'rejected', '', 'APPROVED']) {
      expect(quotationTransitionAllowed('draft', bogus), isFalse, reason: 'draft→$bogus');
      expect(quotationTransitionAllowed(bogus, 'draft'), isFalse, reason: '$bogus→draft');
      expect(quotationTransitionAllowed(bogus, bogus), isFalse, reason: '$bogus→$bogus');
    }
  });

  test('kQuotationStatuses هي الحالات الأربع المخزَّنة فعلاً', () {
    expect(kQuotationStatuses, states.toSet());
  });
}
