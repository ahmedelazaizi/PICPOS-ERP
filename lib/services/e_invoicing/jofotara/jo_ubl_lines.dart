// سطور الفاتورة في UBL (الدليل ص20-21 للدخل و40-42 للعامة).
// وحدة القياس `PCE` في كل أمثلة الدليل (الملحق §2.5).
library;

import 'jo_invoice_model.dart';
import 'jo_totals.dart';
import 'jo_xml.dart';

/// وحدة القياس الثابتة.
const String kJoUnitCode = 'PCE';

/// `InvoiceLine`. [taxable] صحيح للمبيعات العامة: يُضاف `TaxTotal` بفئته ونسبته
/// وخطه `RoundingAmount`؛ وفاتورة الدخل بلا أي عنصر ضريبة في السطر.
void writeLine(JoXmlWriter w, JoLine l, JoLineTotals t, {required bool taxable}) {
  w.open('cac:InvoiceLine');
  w.leaf('cbc:ID', '${l.lineId}');
  w.leaf('cbc:InvoicedQuantity', joExactXml(l.qty), attrs: const {'unitCode': kJoUnitCode});
  w.amount('cbc:LineExtensionAmount', t.lineExtension);
  if (taxable) _lineTax(w, l, t);
  w.open('cac:Item');
  w.leaf('cbc:Name', l.name);
  w.close('cac:Item');
  w.open('cac:Price');
  w.amountExact('cbc:PriceAmount', l.unitPriceExTax);
  w.open('cac:AllowanceCharge');
  w.leaf('cbc:ChargeIndicator', 'false');
  w.leaf('cbc:AllowanceChargeReason', 'DISCOUNT');
  w.amountExact('cbc:Amount', l.discount);
  w.close('cac:AllowanceCharge');
  w.close('cac:Price');
  w.close('cac:InvoiceLine');
}

void _lineTax(JoXmlWriter w, JoLine l, JoLineTotals t) {
  w.open('cac:TaxTotal');
  w.amount('cbc:TaxAmount', t.tax);
  w.amount('cbc:RoundingAmount', t.rounding);
  w.open('cac:TaxSubtotal');
  w.amount('cbc:TaxAmount', t.tax);
  w.open('cac:TaxCategory');
  w.leaf('cbc:ID', l.category.code,
      attrs: const {'schemeAgencyID': '6', 'schemeID': 'UN/ECE 5305'});
  w.leaf('cbc:Percent', joPercentXml(l.ratePct));
  w.open('cac:TaxScheme');
  w.leaf('cbc:ID', 'VAT',
      attrs: const {'schemeAgencyID': '6', 'schemeID': 'UN/ECE 5153'});
  w.close('cac:TaxScheme');
  w.close('cac:TaxCategory');
  w.close('cac:TaxSubtotal');
  w.close('cac:TaxTotal');
}
