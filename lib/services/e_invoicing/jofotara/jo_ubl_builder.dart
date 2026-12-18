// مولّد XML بمعيار UBL 2.1 لفاتورة JoFotara وفق أمثلة الدليل الرسمي v1.5.
//
// قرارات موثَّقة:
//  - السطر الأول هو وسم `<Invoice ...>` كاملاً بنطاقاته الأربعة على سطر واحد
//    (الدليل س:103 وخطأ `Invalid Invoice Minification` س:2653)؛ ولا يسبقه
//    تصريح `<?xml ...?>` مع أن مثال الدليل (س:102) يعرضه قبله. [لم أتحقق]
//    هل تقبله البوابة وجوده: عقد د3 يشترط أن يكون الوسم هو السطر الأول.
//  - الخرج نص UTF-16 عادي من Dart؛ ترميزه UTF-8 ثم Base64 عند الإرسال (د5).
//  - العملة المدعومة `JOD` وحدها: الدليل يسمح بـ17 عملة لكن قيمة `currencyID`
//    فيها لم ترد (الملحق §2.10) فلا نخمّنها [لم أتحقق].
//  - الإرجاع (381) يتبع نوع الفاتورة الأصلية وعملتها (الدليل س:498).
library;

import 'jo_invoice_model.dart';
import 'jo_totals.dart';
import 'jo_type_code.dart';
import 'jo_ubl_lines.dart';
import 'jo_ubl_parties.dart';
import 'jo_xml.dart';

/// الوسم الجذر حرفياً: سطر واحد، مسافة واحدة بين النطاقات (الدليل س:103).
const String kJoInvoiceOpenTag =
    '<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" '
    'xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2" '
    'xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2" '
    'xmlns:ext="urn:oasis:names:specification:ubl:schema:xsd:CommonExtensionComponents-2">';

/// `ProfileID` الثابت (الدليل س:104).
const String kJoProfileId = 'reporting:1.0';

abstract final class JoUblBuilder {
  /// يبني XML الفاتورة. يرفع [JoUnsupportedError] لرمز نوع غير مدعوم أو
  /// عملة غير `JOD`؛ ولا يفحص قواعد البوابة (ذلك للمحقق المحلي د4).
  static String build(JoInvoiceModel m) {
    final type = m.typeCode..requireSupported();
    if (m.currency != 'JOD') {
      throw JoUnsupportedError(
          'العملة ${m.currency} غير مدعومة: قيمة currencyID لها لم ترد في الدليل [لم أتحقق]');
    }
    final totals = m.totals;
    final w = JoXmlWriter()..raw(kJoInvoiceOpenTag);
    w.leaf('cbc:ProfileID', kJoProfileId);
    _header(w, m, type);
    writeSeller(w, m.seller);
    writeBuyer(w, m.buyer);
    writeIncomeSource(w, m.seller);
    if (m.returnRef != null) _returnReason(w, m.returnRef!);
    _documentTotals(w, m, totals);
    for (var i = 0; i < m.lines.length; i++) {
      writeLine(w, m.lines[i], totals.lines[i], taxable: m.isTaxable);
    }
    w.raw('</Invoice>');
    return w.toString();
  }

  static void _header(JoXmlWriter w, JoInvoiceModel m, JoTypeCode type) {
    w.leaf('cbc:ID', m.id);
    w.leaf('cbc:UUID', m.uuid);
    w.leaf('cbc:IssueDate', joLocalDate(m.issuedAt));
    w.leaf('cbc:InvoiceTypeCode', JoTypeCode.documentCode(isReturn: m.isReturn),
        attrs: {'name': type.name});
    final note = m.note;
    if (note != null && note.trim().isNotEmpty) w.leaf('cbc:Note', note.trim());
    w.leaf('cbc:DocumentCurrencyCode', m.currency);
    w.leaf('cbc:TaxCurrencyCode', m.currency);
    final ref = m.returnRef;
    if (ref != null) {
      w.open('cac:BillingReference');
      w.open('cac:InvoiceDocumentReference');
      w.leaf('cbc:ID', ref.originalId);
      w.leaf('cbc:UUID', ref.originalUuid);
      w.leaf('cbc:DocumentDescription', ref.originalTotal.toXml());
      w.close('cac:InvoiceDocumentReference');
      w.close('cac:BillingReference');
    }
    w.open('cac:AdditionalDocumentReference');
    w.leaf('cbc:ID', 'ICV');
    w.leaf('cbc:UUID', '${m.icv}');
    w.close('cac:AdditionalDocumentReference');
  }

  /// سبب الإرجاع: `PaymentMeans` برمز 10 و`InstructionNote` (الدليل س:638-640).
  static void _returnReason(JoXmlWriter w, JoReturnRef ref) {
    w.open('cac:PaymentMeans');
    w.leaf('cbc:PaymentMeansCode', '10', attrs: const {'listID': 'UN/ECE 4461'});
    w.leaf('cbc:InstructionNote', ref.reason);
    w.close('cac:PaymentMeans');
  }

  /// الخصم ثم (للعامة فقط) مجموع الضريبة ثم المجاميع القانونية (س:343-352
  /// للدخل بلا `TaxTotal`، وس:983-994 للعامة معه).
  static void _documentTotals(JoXmlWriter w, JoInvoiceModel m, JoTotals t) {
    w.open('cac:AllowanceCharge');
    w.leaf('cbc:ChargeIndicator', 'false');
    w.leaf('cbc:AllowanceChargeReason', 'discount');
    w.amount('cbc:Amount', t.allowance);
    w.close('cac:AllowanceCharge');
    if (m.isTaxable) {
      w.open('cac:TaxTotal');
      w.amount('cbc:TaxAmount', t.tax);
      w.close('cac:TaxTotal');
    }
    w.open('cac:LegalMonetaryTotal');
    w.amount('cbc:TaxExclusiveAmount', t.taxExclusive);
    w.amount('cbc:TaxInclusiveAmount', t.taxInclusive);
    w.amount('cbc:AllowanceTotalAmount', t.allowance);
    w.amount('cbc:PayableAmount', t.payable);
    w.close('cac:LegalMonetaryTotal');
  }
}
