// د3: التاريخ بتوقيت عمّان (الملحق أ-12) والهروب XML للأحرف `& < > " '` .
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_ubl_builder.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_xml.dart';

import 'jo_ubl_mutants.dart';
import 'jo_ubl_support.dart';

void main() {
  group('التاريخ بتوقيت عمّان (UTC+3)', () {
    String dateOf(DateTime at) => parseXml(JoUblBuilder.build(model(at: at))).child('cbc:IssueDate').text;

    test('صادرة 00:30 محلياً لا ترجع إلى اليوم السابق', () {
      expect(dateOf(DateTime.utc(2026, 12, 17, 21, 30)), '2026-12-18');
    });
    test('23:30 UTC تُنسب لليوم التالي بتوقيت عمّان', () {
      expect(dateOf(DateTime.utc(2026, 12, 17, 23, 30)), '2026-12-18');
    });
    test('حدّ منتصف الليل: 20:59:59 UTC يومٌ، و21:00:00 يوم تالٍ، ونهاية السنة', () {
      expect(dateOf(DateTime.utc(2026, 12, 17, 20, 59, 59)), '2026-12-17');
      expect(dateOf(DateTime.utc(2026, 12, 17, 21)), '2026-12-18');
      expect(dateOf(DateTime.utc(2026, 12, 31, 22)), '2027-01-01');
      expect(joLocalDate(DateTime.utc(2023, 10, 30, 9)), '2023-10-30');
    });
  });

  group('الهروب XML', () {
    test('& < > " \' في الأسماء العربية والبائع والمشتري والوصف والملاحظة وسبب الإرجاع', () {
      expect(ublViolations(real), isEmpty);
      final ref = JoReturnRef(
          originalId: 'A&B', originalUuid: 'u', originalTotal: a('1'), reason: specials);
      final xml = JoUblBuilder.build(model(
        b: const JoBuyer(name: specials, idScheme: 'TN', idValue: '1'),
        lines: [
          JoLine(lineId: 1, name: 'قهوة <عربية> & "حليب"', qty: a('1'),
              unitPriceExTax: a('1'), discount: a('0'), ratePct: a('0')),
        ],
        ref: ref,
      ));
      final x = parseXml(xml);
      expect(x.first('cbc:Name')!.text, 'قهوة <عربية> & "حليب"');
      expect(x.first('cbc:InstructionNote')!.text, specials);
      expect(x.first('cac:InvoiceDocumentReference')!.child('cbc:ID').text, 'A&B');
      for (final e in ['&amp;', '&lt;', '&gt;', '&quot;', '&apos;', '&amp;lt;']) {
        expect(xml, contains(e), reason: e);
      }
      expect(JoUblBuilder.build(model(note: 'a\u0000b\u0008c')), contains('<cbc:Note>abc</cbc:Note>'));
    });
  });
}
