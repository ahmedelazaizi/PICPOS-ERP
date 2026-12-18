// طفرات د2 (نسخ متعمَّدة الخطأ من الحاسبة) يُحاكِمها مُحكِّم jo_totals_test.dart.
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_amount.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_totals.dart';

JoAmount _a(String s) => JoAmount.parse(s);

Map<String, String> real(List<JoTotalsLine> l, bool taxable) {
  final t = computeJoTotals(l, taxable: taxable);
  return {
    'exclusive': t.taxExclusive.toXml(),
    'allowance': t.allowance.toXml(),
    'tax': t.tax.toXml(),
    'inclusive': t.taxInclusive.toXml(),
    'payable': t.payable.toXml(),
  };
}

/// طفرة 1: TaxExclusive بعد الخصم.
Map<String, String> mutAfterDiscount(List<JoTotalsLine> l, bool taxable) {
  final t = computeJoTotals(l, taxable: taxable);
  final m = real(l, taxable);
  m['exclusive'] = (t.taxExclusive - t.allowance).toXml();
  return m;
}

/// طفرة 2: تقريب كل سطر إلى 3 خانات قبل الجمع.
Map<String, String> mutRoundPerLine(List<JoTotalsLine> l, bool taxable) {
  var ex = JoAmount.zero, tx = JoAmount.zero, inc = JoAmount.zero;
  var al = JoAmount.zero;
  for (final x in l) {
    final gross = _a((x.qty * x.unitPriceExTax).toXml());
    final ext = _a((gross - x.discount).toXml());
    final lt = taxable ? _a(ext.pct(x.ratePct).toXml()) : JoAmount.zero;
    ex = ex + gross;
    al = al + x.discount;
    tx = tx + lt;
    inc = inc + ext + lt;
  }
  return {
    'exclusive': ex.toXml(),
    'allowance': al.toXml(),
    'tax': tx.toXml(),
    'inclusive': inc.toXml(),
    'payable': inc.toXml(),
  };
}

/// طفرة 3: الحساب كله عبر double.
Map<String, String> mutDouble(List<JoTotalsLine> l, bool taxable) {
  double d(JoAmount a) => double.parse(a.toString());
  var ex = 0.0, al = 0.0, tx = 0.0, inc = 0.0;
  for (final x in l) {
    final gross = d(x.qty) * d(x.unitPriceExTax);
    final ext = gross - d(x.discount);
    final lt = taxable ? ext * d(x.ratePct) / 100 : 0.0;
    ex += gross;
    al += d(x.discount);
    tx += lt;
    inc += ext + lt;
  }
  String f(double v) => v.toStringAsFixed(3);
  return {
    'exclusive': f(ex),
    'allowance': f(al),
    'tax': f(tx),
    'inclusive': f(inc),
    'payable': f(inc),
  };
}

