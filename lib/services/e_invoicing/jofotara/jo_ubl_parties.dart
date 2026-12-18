// أطراف الفاتورة في UBL (الدليل ص15-18: البائع والمشتري وتسلسل مصدر الدخل).
// الترتيب والوسوم كما في أمثلة الدليل (الأسطر 200-234 و236-299 و309-315).
library;

import 'jo_invoice_model.dart';
import 'jo_xml.dart';

bool _has(String? s) => s != null && s.trim().isNotEmpty;

void _country(JoXmlWriter w) {
  w.open('cac:Country');
  w.leaf('cbc:IdentificationCode', 'JO');
  w.close('cac:Country');
}

void _vatScheme(JoXmlWriter w) {
  w.open('cac:TaxScheme');
  w.leaf('cbc:ID', 'VAT');
  w.close('cac:TaxScheme');
}

/// `AccountingSupplierParty`: الرقم الضريبي والاسم المسجَّل (الدليل ص15).
void writeSeller(JoXmlWriter w, JoSeller s) {
  w.open('cac:AccountingSupplierParty');
  w.open('cac:Party');
  w.open('cac:PostalAddress');
  _country(w);
  w.close('cac:PostalAddress');
  w.open('cac:PartyTaxScheme');
  w.leaf('cbc:CompanyID', s.tin);
  _vatScheme(w);
  w.close('cac:PartyTaxScheme');
  w.open('cac:PartyLegalEntity');
  w.leaf('cbc:RegistrationName', s.registeredName);
  w.close('cac:PartyLegalEntity');
  w.close('cac:Party');
  w.close('cac:AccountingSupplierParty');
}

/// `AccountingCustomerParty`: الحقول الفارغة لا تُكتب؛ والهيكل الثابت
/// (البلد `JO` ونظام `VAT`) يبقى. إلزامية الاسم والهوية يفحصها د4 لا هنا.
void writeBuyer(JoXmlWriter w, JoBuyer b) {
  w.open('cac:AccountingCustomerParty');
  w.open('cac:Party');
  if (_has(b.idValue)) {
    w.open('cac:PartyIdentification');
    w.leaf('cbc:ID', b.idValue!.trim(),
        attrs: _has(b.idScheme) ? {'schemeID': b.idScheme!.trim()} : null);
    w.close('cac:PartyIdentification');
  }
  w.open('cac:PostalAddress');
  if (_has(b.postalCode)) w.leaf('cbc:PostalZone', b.postalCode!.trim());
  if (_has(b.cityCode)) w.leaf('cbc:CountrySubentityCode', b.cityCode!.trim());
  _country(w);
  w.close('cac:PostalAddress');
  w.open('cac:PartyTaxScheme');
  _vatScheme(w);
  w.close('cac:PartyTaxScheme');
  if (_has(b.name)) {
    w.open('cac:PartyLegalEntity');
    w.leaf('cbc:RegistrationName', b.name!.trim());
    w.close('cac:PartyLegalEntity');
  }
  w.close('cac:Party');
  if (_has(b.phone)) {
    w.open('cac:AccountingContact');
    w.leaf('cbc:Telephone', b.phone!.trim());
    w.close('cac:AccountingContact');
  }
  w.close('cac:AccountingCustomerParty');
}

/// `SellerSupplierParty`: تسلسل مصدر الدخل (الدليل ص18).
void writeIncomeSource(JoXmlWriter w, JoSeller s) {
  w.open('cac:SellerSupplierParty');
  w.open('cac:Party');
  w.open('cac:PartyIdentification');
  w.leaf('cbc:ID', s.incomeSourceSeq);
  w.close('cac:PartyIdentification');
  w.close('cac:Party');
  w.close('cac:SellerSupplierParty');
}
