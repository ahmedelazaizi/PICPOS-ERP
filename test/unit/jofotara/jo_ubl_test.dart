// د3: مولّد UBL 2.1 لـJoFotara مقابل أمثلة الدليل F1-F8 (مقاطع حرفية في
// test/fixtures/jofotara/guide_ubl_fragments.json، تُقارَن بنية الوسوم والقيم
// كمتتالية مرتَّبة لا فاتورة كاملة حرفاً بحرف لأن الأمثلة مقاطع).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_amount.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_totals.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_ubl_builder.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_xml.dart';

import 'jo_ubl_support.dart';

final _origRef = JoReturnRef(
    originalId: 'EIN00001', originalUuid: uuid1, originalTotal: JoAmount.zero, reason: reason);

JoInvoiceModel _income() => model();

JoInvoiceModel _incomeReturn() => model(
      id: 'EIN00002',
      uuid: uuid2,
      icv: 2,
      at: DateTime.utc(2023, 11, 1, 9),
      lines: [incomeLines().first],
      ref: JoReturnRef(
          originalId: 'EIN00001', originalUuid: uuid1, originalTotal: a('64'), reason: reason),
    );

JoInvoiceModel _general() => model(
      id: 'EIN0001',
      at: DateTime.utc(2023, 11, 20, 9),
      tp: JoTaxpayerKind.generalSales,
    );

JoInvoiceModel _generalReturn() => model(
      id: 'EIN0002',
      uuid: uuid2,
      icv: 2,
      at: DateTime.utc(2023, 11, 20, 9),
      tp: JoTaxpayerKind.generalSales,
      note: null,
      lines: generalLines(secondRate: '10', second: JoTaxCategory.s),
      ref: JoReturnRef(
          originalId: 'EIN0001',
          originalUuid: '0043e15e-740b-4e1b-889d-8504afdb1d1d2',
          originalTotal: a('68.48'),
          reason: reason),
    );

void _contains(String id, String xml) {
  final miss = firstMissing(fragmentTokens(id), xmlTokens(xml));
  expect(miss, isNull, reason: 'مقطع $id: لم يُوجد "$miss" بترتيبه في المخرج');
}

void main() {
  group('F1: الوسم الأول وProfileID', () {
    test('السطر الأول هو الوسم Invoice كاملاً بنطاقاته الأربعة على سطر واحد', () {
      final xml = JoUblBuilder.build(_income());
      final first = xml.split('\n').first;
      expect(first, kJoInvoiceOpenTag);
      expect(xmlTokens(first).single, xmlTokens(fragmentLines('F1').first).single);
      for (final ns in ['xmlns=', 'xmlns:cac=', 'xmlns:cbc=', 'xmlns:ext=']) {
        expect(RegExp('\\s$ns"urn:oasis:names:specification:ubl:schema:xsd:')
            .hasMatch(first), isTrue, reason: ns);
      }
      expect(first, isNot(contains('\n')));
      expect(xml.split('\n')[1].trim(), '<cbc:ProfileID>reporting:1.0</cbc:ProfileID>');
      expect(xml.trimRight().split('\n').last, '</Invoice>');
    });

    test('لا تصريح XML قبل الوسم (مثال الدليل س:102 يعرضه) ولا CR ولا أحرف تحكم', () {
      final xml = JoUblBuilder.build(_general());
      expect(xml.startsWith('<Invoice '), isTrue);
      expect(fragmentLines('F1_DECL').single, startsWith('<?xml'));
      expect(xml, isNot(contains('\r')));
      expect(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]').hasMatch(xml), isFalse);
      expect(JoUblBuilder.build(_general()), xml);
    });
  });

  group('أمثلة الدليل كمتتاليات مرتَّبة', () {
    test('F1 وF2 والبائع والمشتري ومصدر الدخل وF3 (دخل)', () {
      final xml = JoUblBuilder.build(_income());
      for (final id in [
        'F1', 'F2', 'F2_SELLER', 'F2_BUYER', 'F2_INCOMESRC',
        'F3_TOTALS', 'F3_LINE1', 'F3_LINE2', //
      ]) {
        _contains(id, xml);
      }
    });

    test('F4 + سبب الإرجاع + إرجاع الدخل: BillingReference والرمز 381 وICV 2', () {
      final xml = JoUblBuilder.build(_incomeReturn());
      _contains('F4', xml);
      _contains('F4_REASON', xml);
      final x = parseXml(xml);
      expect(x.child('cbc:InvoiceTypeCode').text, '381');
      expect(x.child('cbc:InvoiceTypeCode').attrs['name'], '011');
      final br = x.child('cac:BillingReference').child('cac:InvoiceDocumentReference');
      expect([br.child('cbc:ID').text, br.child('cbc:UUID').text], ['EIN00001', uuid1]);
      expect(br.child('cbc:DocumentDescription').text, '64.000');
      expect(x.child('cac:PaymentMeans').child('cbc:PaymentMeansCode').text, '10');
    });

    test('F6 + F7 (مبيعات عامة 012 بـTaxTotal وأسطر S وZ)', () {
      final xml = JoUblBuilder.build(_general());
      for (final id in ['F6', 'F7_TOTALS', 'F7_LINE1', 'F7_LINE2']) {
        _contains(id, xml);
      }
    });

    test('F8: إرجاع العامة 012/381 وسبب الإرجاع ومجاميع 116 / 9.48 / 123.48', () {
      final xml = JoUblBuilder.build(_generalReturn());
      for (final id in ['F8', 'F8_REASON', 'F8_TOTALS']) {
        _contains(id, xml);
      }
    });

    test('البيع بلا BillingReference ولا PaymentMeans، والإرجاع بهما', () {
      for (final m in [_income(), _general()]) {
        final x = parseXml(JoUblBuilder.build(m));
        expect(x.first('cac:BillingReference'), isNull);
        expect(x.first('cac:PaymentMeans'), isNull);
        expect(x.child('cbc:InvoiceTypeCode').text, '388');
      }
      for (final m in [_incomeReturn(), _generalReturn()]) {
        final x = parseXml(JoUblBuilder.build(m));
        expect(x.first('cac:BillingReference'), isNotNull);
        expect(x.first('cac:PaymentMeans'), isNotNull);
      }
    });
  });

  group('المجاميع والعملة والوحدة والأرقام', () {
    test('فاتورة الدخل بلا أي عنصر ضريبة (F3): 116 − 7 = 109', () {
      final x = parseXml(JoUblBuilder.build(_income()));
      for (final n in ['cac:TaxTotal', 'cac:TaxSubtotal', 'cac:TaxCategory', 'cbc:RoundingAmount']) {
        expect(x.first(n), isNull, reason: n);
      }
      final m = x.child('cac:LegalMonetaryTotal');
      expect(m.child('cbc:TaxExclusiveAmount').text, '116.000');
      expect(m.child('cbc:AllowanceTotalAmount').text, '7.000');
      expect(m.child('cbc:TaxInclusiveAmount').text, '109.000');
      expect(m.child('cbc:PayableAmount').text, '109.000');
    });

    test('المبيعات العامة بـTaxTotal على الفاتورة وعلى كل سطر (F7)', () {
      final x = parseXml(JoUblBuilder.build(_general()));
      expect(x.child('cac:TaxTotal').child('cbc:TaxAmount').text, '4.480');
      expect(x.all('cac:InvoiceLine').every((l) => l.first('cac:TaxTotal') != null), isTrue);
    });

    test('مجاميع XML = computeJoTotals لأمثلة F3 وF5 وF7 وF8', () {
      final cases = (loadJson('test/fixtures/jofotara/guide_totals_examples.json')['cases']
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases.map((c) => c['id']), ['F3', 'F5', 'F7', 'F8']);
      for (final c in cases) {
        final id = c['id'] as String;
        final taxable = c['taxable'] as bool;
        final lines = [
          for (final (i, l) in (c['lines'] as List<dynamic>).indexed)
            JoLine(
              lineId: i + 1,
              name: 'n$i',
              qty: a(l['qty'] as String),
              unitPriceExTax: a(l['price'] as String),
              discount: a(l['discount'] as String),
              category: a(l['ratePct'] as String).isZero ? JoTaxCategory.z : JoTaxCategory.s,
              ratePct: a(l['ratePct'] as String),
            ),
        ];
        final m = model(
          tp: taxable ? JoTaxpayerKind.generalSales : JoTaxpayerKind.income,
          lines: lines,
          ref: (id == 'F5' || id == 'F8') ? _origRef : null,
        );
        final x = parseXml(JoUblBuilder.build(m));
        final t = computeJoTotals([for (final l in lines) l.totalsLine], taxable: taxable);
        final want = c['expected'] as Map<String, dynamic>;
        final mt = x.child('cac:LegalMonetaryTotal');
        final got = {
          'exclusive': mt.child('cbc:TaxExclusiveAmount').text,
          'allowance': mt.child('cbc:AllowanceTotalAmount').text,
          'inclusive': mt.child('cbc:TaxInclusiveAmount').text,
          'payable': mt.child('cbc:PayableAmount').text,
          'tax': taxable ? x.child('cac:TaxTotal').child('cbc:TaxAmount').text : '0.000',
        };
        for (final k in want.keys) {
          expect(a(got[k]!), a(want[k] as String), reason: '$id.$k');
        }
        expect(got['exclusive'], t.taxExclusive.toXml(), reason: id);
        expect(got['payable'], t.payable.toXml(), reason: id);
        expect(x.child('cac:AllowanceCharge').child('cbc:Amount').text, t.allowance.toXml());
        expect(x.first('cac:TaxTotal') != null, taxable, reason: id);
      }
    });

    test('currencyID="JO" في كل المبالغ و`JOD` في رمز العملة (الملحق §2.10)', () {
      final x = parseXml(JoUblBuilder.build(_general()));
      final amounts = [for (final e in x.all('cbc:TaxAmount')) e]
        ..addAll(x.all('cbc:PriceAmount'))
        ..addAll(x.all('cbc:LineExtensionAmount'))
        ..addAll(x.all('cbc:PayableAmount'));
      expect(amounts, isNotEmpty);
      for (final e in amounts) {
        expect(e.attrs['currencyID'], 'JO', reason: e.name);
      }
      expect(x.child('cbc:DocumentCurrencyCode').text, 'JOD');
      expect(x.child('cbc:TaxCurrencyCode').text, 'JOD');
      expect(() => JoUblBuilder.build(model(currency: 'USD')), throwsA(isA<JoUnsupportedError>()));
    });

    test('وحدة القياس PCE على كل سطر', () {
      final x = parseXml(JoUblBuilder.build(_general()));
      final q = x.all('cbc:InvoicedQuantity').toList();
      expect(q, hasLength(2));
      expect(q.every((e) => e.attrs['unitCode'] == 'PCE'), isTrue);
    });

    test('أرقام JoAmount: ثلاث منازل، وتسع للأسعار الكسرية، وبلا مفاجآت double', () {
      final line = JoLine(
          lineId: 1,
          name: 'p',
          qty: a('3.333'),
          unitPriceExTax: a('0.862068966'),
          discount: a('0.1'),
          ratePct: a('16'));
      final xml = JoUblBuilder.build(model(tp: JoTaxpayerKind.generalSales, lines: [line]));
      final x = parseXml(xml);
      final l = x.child('cac:InvoiceLine');
      expect(l.child('cbc:InvoicedQuantity').text, '3.333');
      expect(l.child('cac:Price').child('cbc:PriceAmount').text, '0.862068966');
      expect(l.child('cac:Price').child('cac:AllowanceCharge').child('cbc:Amount').text, '0.100');
      for (final e in [...x.all('cbc:TaxExclusiveAmount'), ...x.all('cbc:PayableAmount'),
          ...x.all('cbc:LineExtensionAmount'), ...x.all('cbc:RoundingAmount')]) {
        expect(RegExp(r'^-?\d+\.\d{3}$').hasMatch(e.text), isTrue, reason: '${e.name}=${e.text}');
      }
      expect(joPercentXml(a('16')), '16');
      expect(joPercentXml(a('7.5')), '7.5');
      expect(joPercentXml(JoAmount.zero), '0');
      expect(joExactXml(a('2')), '2.000');
    });
  });
}
