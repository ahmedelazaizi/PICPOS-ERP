import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_local_validator.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_policy.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_ubl_builder.dart';

import 'jo_ubl_support.dart';

JoLine line({int id = 1, String qty = '1', String price = '100',
    String rate = '0', JoTaxCategory category = JoTaxCategory.o}) => JoLine(
  lineId: id, name: 'صنف', qty: a(qty), unitPriceExTax: a(price),
  discount: a('0'), ratePct: a(rate), category: category,
);

Set<String> codes(JoInvoiceModel invoice, [JoPolicy? policy]) =>
    JoLocalValidator.validate(invoice, policy ?? JoPolicy()).map((e) => e.code).toSet();

void main() {
  test('مثال المبيعات العامة الكامل صالح محلياً', () {
    expect(fragmentLines('F6').join(), contains('EIN0001'));
    expect(JoLocalValidator.validate(model(id: 'EIN0001', tp: JoTaxpayerKind.generalSales), JoPolicy()), isEmpty);
  });

  test('حدود الاسم والهاتف تعتمد الإجمالي الشامل', () {
    for (final entry in {'4999.999': false, '5000': true, '10000': true, '10000.001': true}.entries) {
      final found = codes(model(tp: JoTaxpayerKind.generalSales, b: const JoBuyer(), lines: [line(price: entry.key)]));
      expect(found.contains('buyer_name_required'), entry.value, reason: entry.key);
      expect(found.contains('buyer_phone_required'), entry.value, reason: entry.key);
    }
    final taxed = codes(model(tp: JoTaxpayerKind.generalSales, b: const JoBuyer(), lines: [line(price: '4999', rate: '1', category: JoTaxCategory.s)]));
    expect(taxed, containsAll(['buyer_name_required', 'buyer_phone_required']));
  });

  test('الذمم تلزم الاسم والهاتف بغض النظر عن المبلغ', () {
    for (final amount in ['4999.999', '5000', '10000', '10000.001']) {
      final found = codes(model(tp: JoTaxpayerKind.generalSales,
          pay: JoPayment.receivable, b: const JoBuyer(), lines: [line(price: amount)]));
      expect(found, containsAll(['buyer_name_required', 'buyer_phone_required']), reason: amount);
    }
  });

  test('الحد الحكومي للاسم يبقى عند رفع حد الشركة', () {
    final policy = JoPolicy.fromSettings({'einvoice_jo_cash_buyer_threshold': '20000'});
    for (final amount in ['10000', '10000.001']) {
      final found = codes(model(tp: JoTaxpayerKind.generalSales, b: const JoBuyer(), lines: [line(price: amount)]), policy);
      expect(found, contains('buyer_name_required'));
    }
  });

  test('تكرار معرف السطر ونسبة صفر مع S يرفضان', () {
    final found = codes(model(tp: JoTaxpayerKind.generalSales, lines: [line(category: JoTaxCategory.s), line()]));
    expect(found, containsAll(['line_id_duplicate', 'tax_category_rate']));
  });

  test('F12 تكرار معرف السطر يحدد السطر المخالف', () {
    final issues = JoLocalValidator.validate(model(tp: JoTaxpayerKind.generalSales,
        lines: [line(), line()]), JoPolicy());
    final issue = issues.singleWhere((e) => e.code == 'line_id_duplicate');
    expect(issue.fieldPath, 'lines[1].lineId');
    expect(issue.messageAr, isNotEmpty);
  });

  test('F12 نسبة صفر مع S تحدد الفئة المخالفة', () {
    final issues = JoLocalValidator.validate(model(tp: JoTaxpayerKind.generalSales,
        lines: [line(category: JoTaxCategory.s)]), JoPolicy());
    expect(issues.singleWhere((e) => e.code == 'tax_category_rate').fieldPath,
        'lines[0].category');
  });

  test('F12 الرمز البريدي الطويل يحدد حقل المشتري', () {
    final issues = JoLocalValidator.validate(model(tp: JoTaxpayerKind.generalSales,
        b: const JoBuyer(postalCode: '123456')), JoPolicy());
    expect(issues.singleWhere((e) => e.code == 'buyer_postal_length').fieldPath,
        'buyer.postalCode');
  });

  test('F12 وسم XML المكسور يُرفض قبل الإرسال', () {
    final xml = JoUblBuilder.build(model(tp: JoTaxpayerKind.generalSales));
    expect(JoLocalValidator.validateXml(xml), isEmpty);
    final broken = xml.replaceFirst(' xmlns:cac=', '\nxmlns:cac=');
    final issue = JoLocalValidator.validateXml(broken).single;
    expect(issue.code, 'invoice_minification');
    expect(issue.fieldPath, 'xml');
  });

  test('بيانات المشتري غير الصالحة وغياب رقم التنمية ترفض', () {
    final found = codes(model(tp: JoTaxpayerKind.generalSales, kind: JoInvoiceKind.devZone,
      b: const JoBuyer(idScheme: 'PN', idValue: '12A', postalCode: '123456', cityCode: 'JO-XX', phone: '123')));
    expect(found, containsAll(['buyer_id_digits', 'buyer_postal_length', 'buyer_city_code', 'buyer_phone_format', 'dev_zone_buyer_tin']));
  });

  test('الكمية والسعر والنسب والفئة غير المحلية ترفض عند مخالفتها', () {
    final found = codes(model(tp: JoTaxpayerKind.generalSales, kind: JoInvoiceKind.export,
      lines: [line(qty: '0', price: '0', rate: '15', category: JoTaxCategory.z)]));
    expect(found, containsAll(['line_quantity', 'line_unit_price', 'tax_rate', 'tax_category_rate', 'nonlocal_tax']));
  });
}
