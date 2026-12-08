// يحوّل الحمولةَ الداخليّةَ (`UnifiedInvoice.toPayload`) إلى مُدخل
// `EtaDocumentBuilder` — **وحدَه**. لا حسابَ هنا: كلُّ رقمٍ يُحسَب في البنّاء.
//
// ما يأتي من الحمولة: المرجعُ الداخليّ · التاريخ · البنود · المشتري · مرجعُ
// الفاتورة الأصليّة (`originalInvoiceId`). وما يأتي من الإعداد (EtaConfig):
// المُصدِر (اسمٌ وعنوانٌ ورمزُ فرعٍ ونشاط) والنسخة — فالمُصدِرُ ليس من الحمولة.
library;

import '../../core/tax/einvoice_exempt_codes.dart';
import 'eta_decimal.dart';
import 'eta_document_builder.dart';

/// بيانات المُصدِر والنسخة من إعداد المنصّة.
class EtaIssuerSetup {
  const EtaIssuerSetup({
    required this.registrationNumber,
    required this.version,
    this.name,
    this.address,
    this.branchId,
    this.activityCode,
  });

  final String registrationNumber;
  final String version;
  final String? name;
  final EtaAddress? address;
  final String? branchId;
  final String? activityCode;
}

/// الحمولةُ الداخليّةُ ⇒ مُدخلُ البنّاء. يرمي [EtaBuildException] على ما لا يصحّ.
EtaDocumentInput etaInputFromPayload(
  Map<String, dynamic> payload,
  EtaIssuerSetup setup,
) {
  final kind = _kind(payload['documentType']);

  final issued = DateTime.tryParse('${payload['issueDate'] ?? ''}');
  if (issued == null) {
    throw const EtaBuildException(
        'issue_date_invalid', 'تاريخُ الفاتورة غيرُ صالح');
  }

  final seller = (payload['seller'] as Map?)?.cast<String, dynamic>() ?? const {};
  final branch = _text(setup.branchId) ?? _text(seller['branchId']);
  final baseAddress = setup.address;
  final issuerAddress = baseAddress == null
      ? null
      : EtaAddress(
          branchId: branch,
          country: baseAddress.country,
          governate: baseAddress.governate,
          regionCity: baseAddress.regionCity,
          street: baseAddress.street,
          buildingNumber: baseAddress.buildingNumber,
          postalCode: baseAddress.postalCode,
          floor: baseAddress.floor,
          room: baseAddress.room,
          landmark: baseAddress.landmark,
          additionalInformation: baseAddress.additionalInformation,
        );

  final original = _text(payload['originalInvoiceId']);
  final refs = <String>[
    ...((payload['references'] as List?)?.whereType<String>() ?? const []),
    ?original,
  ];

  return EtaDocumentInput(
    kind: kind,
    version: setup.version,
    issuer: EtaParty(
      type: 'B',
      // ⚠️ بلا شرطات: البوّابةُ رفضت رقمَ التسجيل بها (CF342) في Excel_ERP
      // [مصدرٌ غيرُ رسميّ]؛ والمثالُ الرسميّ أرقامٌ متّصلة.
      id: (_text(seller['registrationNumber']) ?? setup.registrationNumber)
          .replaceAll(RegExp(r'[\s-]'), ''),
      name: setup.name ?? '',
      address: issuerAddress,
    ),
    receiver: _receiver(payload['buyer']),
    issuedAt: issued,
    activityCode: _text(seller['activityCode']) ?? setup.activityCode ?? '',
    internalId: '${payload['internalId'] ?? ''}',
    lines: [
      for (final raw in (payload['items'] as List? ?? const []))
        _line((raw as Map).cast<String, dynamic>()),
    ],
    references: kind == EtaDocumentKind.invoice ? const [] : refs,
  );
}

EtaDocumentKind _kind(Object? raw) {
  switch ('${raw ?? ''}'.trim().toLowerCase()) {
    case '':
    case 'i':
    case 'invoice':
      return EtaDocumentKind.invoice;
    case 'c':
    case 'credit_note':
      return EtaDocumentKind.creditNote;
    case 'd':
    case 'debit_note':
      return EtaDocumentKind.debitNote;
    default:
      // التصدير (EX) والإيصال (R) مساران مستقلّان رسميّاً — لا يُرسَلان كفاتورة.
      throw EtaBuildException('unsupported_document_type',
          'نوعُ المستند «$raw» غيرُ مدعومٍ في فواتير ETA v1.0 (i/c/d فقط)');
  }
}

EtaParty? _receiver(Object? raw) {
  if (raw is! Map) return null;
  final id = _text(raw['taxNumber']);
  if (id == null) return null;
  // ‏[لم يُؤكَّد رسمياً] أنّ الرقم القوميّ 14 خانة: يُعامَل ذو الأربع عشرة
  // خانةً شخصاً طبيعيّاً `P`، وما سواه رقمَ تسجيلٍ لشركةٍ `B`.
  final person = RegExp(r'^\d{14}$').hasMatch(id);
  return EtaParty(
    type: person ? 'P' : 'B',
    id: id,
    name: _text(raw['name']) ?? '',
    // عنوانُ الطرف نصٌّ حرٌّ واحدٌ في `parties.address` — يُوضَع شارعاً (فجوةٌ
    // مسجَّلة: لا محافظةَ ولا مدينةَ منظَّمتان للمشتري).
    address: EtaAddress(street: _text(raw['address']) ?? ''),
  );
}

EtaLineInput _line(Map<String, dynamic> m) {
  EtaDecimal dec(Object? v, [double fallback = 0]) =>
      EtaDecimal.fromDouble(v is num ? v.toDouble() : fallback);

  final exempt = m['taxExempt'] == true;
  return EtaLineInput(
    description: _text(m['description']) ?? '',
    itemType: _text(m['itemType']) ?? 'EGS',
    itemCode: _text(m['itemCode']) ?? '',
    unitType: _text(m['unitType']) ?? 'EA',
    quantity: dec(m['quantity'], 1),
    unitPrice: dec(m['unitPrice']),
    discountAmount: dec(m['discount']),
    taxes: [
      EtaTaxInput(
        taxType: _text(m['taxType']) ?? 'T1',
        // B3: السطرُ «المعفى» يُعلَن معفىً (V003) بنسبة صفر — لا صفريَّ النسبة.
        subType:
            exempt ? kEtaExemptTaxSubtype : (_text(m['taxSubtype']) ?? 'V009'),
        rate: exempt ? EtaDecimal.zero : dec(m['taxRate']),
      ),
    ],
  );
}

String? _text(Object? v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}
