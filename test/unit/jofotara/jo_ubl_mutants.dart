// طفرات د3 (مخرجات مولّد معيبة عمداً) يُحاكِمها المُحكِّم [ublViolations] في
// jo_ubl_test.dart. الطفرة تحوّل مخرج المولّد الحقيقي إلى ما كان سيخرجه لو
// وُجد العيب؛ وتأكيد أن العيب في المصدر نفسه يسقط الاختبار مثبَّت بـSHA-256 لنص
// التعبيرات الحارسة في المصدر (jo_ubl_test.dart) وبتجربة طفرة حقيقية في التقرير.
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_ubl_builder.dart';

import 'jo_ubl_support.dart';

typedef Build = String Function(JoInvoiceModel m);

/// المولّد الحقيقي.
String real(JoInvoiceModel m) => JoUblBuilder.build(m);

/// 1) كسر الوسم الأول على سطرين (`Invalid Invoice Minification`).
String mutSplitFirstTag(JoInvoiceModel m) =>
    real(m).replaceFirst('" xmlns:cac=', '"\n xmlns:cac=');

/// 2) التبديل Z↔O في فئة الضريبة.
String mutSwapZO(JoInvoiceModel m) => real(m).replaceAllMapped(
    RegExp(r'(schemeID="UN/ECE 5305">)([ZO])<'),
    (x) => '${x.group(1)}${x.group(2) == 'Z' ? 'O' : 'Z'}<');

/// 3) التاريخ بتوقيت UTC بدل عمّان.
String mutUtcDate(JoInvoiceModel m) {
  final u = m.issuedAt.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return real(m).replaceFirstMapped(RegExp(r'<cbc:IssueDate>[^<]*<'),
      (_) => '<cbc:IssueDate>${u.year}-${two(u.month)}-${two(u.day)}<');
}

/// 4) حذف هروب الأحرف الخمسة (يعيد الأحرف الخام داخل النصوص).
String mutNoEscape(JoInvoiceModel m) => real(m)
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

const specials = 'A & B < C > "D" \'E\' أحمد &lt; ';

/// المُحكِّم: ما يخالف عقد د3 في المخرج (فارغ = سليم).
List<String> ublViolations(Build b) {
  final bad = <String>[];
  void guard(String id, bool Function() check) {
    try {
      if (!check()) bad.add(id);
    } on FormatException {
      bad.add(id);
    }
  }

  final want = xmlTokens(fragmentLines('F1').first).single;
  guard('first-tag', () {
    final xml = b(model());
    final first = xml.split('\n').first;
    return xmlTokens(first).length == 1 && xmlTokens(first).single == want && first.endsWith('>');
  });

  for (final at in [DateTime.utc(2026, 12, 17, 21, 30), DateTime.utc(2026, 12, 17, 23, 30)]) {
    guard('date-${at.hour}', () =>
        parseXml(b(model(at: at))).child('cbc:IssueDate').text == '2026-12-18');
  }
  guard('date-before-midnight', () =>
      parseXml(b(model(at: DateTime.utc(2026, 12, 17, 20, 59, 59)))).child('cbc:IssueDate').text ==
      '2026-12-17');

  guard('tax-category', () {
    final lines = [
      for (final (i, c) in [JoTaxCategory.s, JoTaxCategory.z, JoTaxCategory.o].indexed)
        JoLine(
            lineId: i + 1,
            name: 'x$i',
            qty: a('1'),
            unitPriceExTax: a('10'),
            discount: a('0'),
            category: c,
            ratePct: a(c == JoTaxCategory.s ? '16' : '0')),
    ];
    final x = parseXml(b(model(tp: JoTaxpayerKind.generalSales, lines: lines)));
    final ids = x.all('cac:TaxCategory').map((e) => e.child('cbc:ID').text).toList();
    return ids.join() == 'SZO';
  });

  guard('escape', () {
    final x = parseXml(b(model(
      b: const JoBuyer(name: specials),
      note: specials,
      s: const JoSeller(tin: '1', registeredName: specials, incomeSourceSeq: '2'),
      lines: [
        JoLine(
            lineId: 1,
            name: specials,
            qty: a('1'),
            unitPriceExTax: a('1'),
            discount: a('0'),
            ratePct: a('0')),
      ],
    )));
    return x.first('cbc:Note')!.text == specials.trim() &&
        x.first('cbc:RegistrationName')!.text == specials &&
        x.first('cbc:Name')!.text == specials;
  });
  return bad;
}
