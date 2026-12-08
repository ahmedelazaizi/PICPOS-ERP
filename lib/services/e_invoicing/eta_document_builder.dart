// بنّاءُ مستندات ETA v1.0 — فاتورة `i` · إشعار دائن `c` · إشعار مدين `d`.
//
// **خالصٌ**: لا شبكةَ ولا قاعدةَ ولا ساعة. مدخلٌ بسيطٌ ⇒ شجرةُ JSON رسميّة
// (ترتيبُ الحقول كما في الأمثلة الرسميّة) تُسلسَل وتُرسَل **بالنصِّ نفسِه**.
//
// المصادر (قُرئت في 8-12، ومقدَّمةٌ على أيّ ملخّص):
//  * https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/
//  * https://sdk.invoicing.eta.gov.eg/documents/credit-note-v1-0/  (و debit-note-v1-0)
//  * https://sdk.invoicing.eta.gov.eg/document-validation-rules/  ← المعادلات
//  * https://sdk.invoicing.eta.gov.eg/codes/tax-types/
//
// ═══ المعادلاتُ (من «validation rules» الرسميّة) ═══
//
//  salesTotal   = quantity × unitValue.amountEGP
//  discount.amount = discount.rate% × salesTotal (إن أُعطي معدّل)
//  netTotal     = salesTotal − discount.amount
//  T5..T12      = rate% × netTotal                       ⇒ totalTaxableFees
//  T13..T20     = rate% × netTotal                       ⇒ غيرُ الخاضعة
//  T3 / T6 / T14 مبلغٌ ثابتٌ (rate = 0)
//  T2           = rate% × (net + totalTaxableFees + valueDifference + T3)
//  T1 (ق.م.م)   = rate% × (net + totalTaxableFees + valueDifference + T2 + T3)
//  T4 (خصم منبع)= rate% × (net − itemsDiscount)           ⇒ يُطرَح من الإجمالي
//  total        = net + T1 + T2 + T3 + totalTaxableFees + غيرُ الخاضعة
//                 − itemsDiscount − ΣT4          ← **بعد الضريبة** لا قبلها
//  الفاتورة: totalSalesAmount=Σ salesTotal · netAmount=Σ netTotal ·
//  totalDiscountAmount=Σ discount.amount · totalItemsDiscountAmount=Σ itemsDiscount
//  · totalAmount = Σ total − extraDiscountAmount · taxTotals = Σ لكلّ نوع.
//
// ═══ الخصمُ مرّةً واحدة ═══
//
// `discount.amount` = **الخصمُ التجاريّ** ويُطرح في `netTotal`. أمّا
// `itemsDiscount` فخصمُ «أصنافٍ غيرِ خاضعةٍ للضريبة» (مفهومٌ آخر) ويبقى صفراً
// هنا ما لم يُمرَّر صراحةً. كان الكودُ القديمُ يكتب القيمةَ نفسَها فيهما معاً —
// فتُخصَم مرّتين في `total` (‏`− itemsDiscount`) وتُجمَع مرّتين في المجاميع.
//
// ═══ ما لا يدعمه هذا البنّاءُ (مسجَّلٌ في تقرير الدفعة أ) ═══
//
// `valueDifference` صفرٌ دائماً · لا مستندات تصدير (`EX`) ولا إيصال · لا `S`.
library;

import 'eta_decimal.dart';

/// فشلُ بناءٍ برمزٍ ثابتٍ (يُعرض ويُسجَّل، ولا يُرسَل شيء).
class EtaBuildException implements Exception {
  const EtaBuildException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// نوعُ المستند ورمزُه الرسميّ (`documentType`).
enum EtaDocumentKind {
  invoice('i'),
  creditNote('c'),
  debitNote('d');

  const EtaDocumentKind(this.code);

  final String code;
}

/// عنوان (مُصدِرٍ أو مستلم).
class EtaAddress {
  const EtaAddress({
    this.branchId,
    this.country = 'EG',
    this.governate = '',
    this.regionCity = '',
    this.street = '',
    this.buildingNumber = '',
    this.postalCode,
    this.floor,
    this.room,
    this.landmark,
    this.additionalInformation,
  });

  /// إلزاميٌّ للمُصدِر من النوع `B` فقط.
  final String? branchId;
  final String country;
  final String governate;
  final String regionCity;
  final String street;
  final String buildingNumber;
  final String? postalCode;
  final String? floor;
  final String? room;
  final String? landmark;
  final String? additionalInformation;

  /// الحقولُ الأربعةُ النصّيّةُ المطلوبةُ للمُصدِر كلُّها غيرُ فارغة.
  bool get isComplete => [governate, regionCity, street, buildingNumber]
      .every((s) => s.trim().isNotEmpty);
}

/// طرفٌ (مُصدِر/مستلم).
class EtaParty {
  const EtaParty({
    required this.type,
    required this.id,
    required this.name,
    this.address,
  });

  /// `B` شركةٌ في مصر · `P` شخصٌ طبيعيّ · `F` أجنبيّ.
  final String type;
  final String id;
  final String name;
  final EtaAddress? address;
}

/// ضريبةُ سطر. ‏[amount] للأنواع ذات المبلغ الثابت (T3 · T6 · T14) فقط؛ وما سواها
/// يُحسَب دائماً من المعادلة الرسميّة فلا يخالفها مبلغٌ مُمرَّر.
class EtaTaxInput {
  const EtaTaxInput({
    required this.taxType,
    required this.subType,
    required this.rate,
    this.amount,
  });

  final String taxType;
  final String subType;
  final EtaDecimal rate;
  final EtaDecimal? amount;
}

/// سطرُ فاتورة.
class EtaLineInput {
  const EtaLineInput({
    required this.description,
    required this.itemType,
    required this.itemCode,
    required this.unitType,
    required this.quantity,
    required this.unitPrice,
    this.discountAmount,
    this.discountRate,
    this.itemsDiscount,
    this.taxes = const [],
    this.internalCode,
    this.currencySold = 'EGP',
    this.amountSold,
    this.currencyExchangeRate,
  });

  final String description;

  /// `GS1` أو `EGS` **فقط** في هذه النسخة.
  final String itemType;
  final String itemCode;

  /// رمزٌ من جدول الوحدات الرسميّ (`/codes/unit-types/`).
  final String unitType;
  final EtaDecimal quantity;

  /// سعرُ الوحدة بالجنيه (يُهمَل إن كانت العملةُ أجنبيّةً ويُشتقّ من الصرف).
  final EtaDecimal unitPrice;

  /// خصمٌ تجاريٌّ بالمبلغ **أو** بالمعدّل (المعدّلُ يغلب ويُشتقّ منه المبلغ).
  final EtaDecimal? discountAmount;
  final EtaDecimal? discountRate;
  final EtaDecimal? itemsDiscount;
  final List<EtaTaxInput> taxes;
  final String? internalCode;

  /// عملةٌ أجنبيّة: `amountSold` و`currencyExchangeRate` إلزاميّان وتُشتقّ منهما
  /// `amountEGP` بخمس خانات.
  final String currencySold;
  final EtaDecimal? amountSold;
  final EtaDecimal? currencyExchangeRate;
}

/// مُدخلُ المستند كلِّه.
class EtaDocumentInput {
  const EtaDocumentInput({
    required this.kind,
    required this.issuer,
    required this.issuedAt,
    required this.activityCode,
    required this.internalId,
    required this.lines,
    this.version = EtaDocumentBuilder.defaultVersion,
    this.receiver,
    this.extraDiscount,
    this.references = const [],
  });

  final EtaDocumentKind kind;
  final String version;
  final EtaParty issuer;
  final EtaParty? receiver;
  final DateTime issuedAt;
  final String activityCode;
  final String internalId;
  final List<EtaLineInput> lines;

  /// خصمٌ على مستوى المستند (يُطرح من `totalAmount`).
  final EtaDecimal? extraDiscount;

  /// UUIDs الفواتير الأصليّة — **إلزاميّةٌ** للإشعار الدائن/المدين، ومحظورةٌ
  /// للفاتورة.
  final List<String> references;
}

/// ناتجُ البناء: الشجرةُ الرسميّةُ وأهمُّ مجاميعها.
class EtaBuiltDocument {
  const EtaBuiltDocument({
    required this.document,
    required this.totalAmount,
    required this.netAmount,
    required this.totalSalesAmount,
  });

  /// الشجرةُ كما تُسلسَل وتُرسَل (بلا `signatures` بعد).
  final Map<String, Object?> document;
  final EtaDecimal totalAmount;
  final EtaDecimal netAmount;
  final EtaDecimal totalSalesAmount;
}

/// بنّاءُ المستند.
class EtaDocumentBuilder {
  const EtaDocumentBuilder();

  /// النسخةُ الافتراضيّة: **1.0** (توقيعُها إلزاميّ). و`0.9` بنيتُها نفسُها
  /// «والفرقُ الوحيدُ أنّ التحقّقَ من التوقيع معطَّل» (`/types/`) — فهي لتجارب
  /// preprod وحدَها وتُرفَض على الإنتاج في `EtaService`.
  static const String defaultVersion = '1.0';
  static const Set<String> supportedVersions = {'1.0', '0.9'};

  /// أنواعُ الترميز المسموحةُ رسميّاً. **`GPC` مرفوضٌ**: «Must be GS1 or EGS».
  static const Set<String> allowedItemTypes = {'GS1', 'EGS'};

  EtaBuiltDocument build(EtaDocumentInput input) {
    _validateHeader(input);

    final lines = <Map<String, Object?>>[];
    var sumSales = EtaDecimal.zero;
    var sumDiscount = EtaDecimal.zero;
    var sumNet = EtaDecimal.zero;
    var sumItemsDiscount = EtaDecimal.zero;
    var sumTotal = EtaDecimal.zero;
    final taxTotals = <String, EtaDecimal>{};

    for (var i = 0; i < input.lines.length; i++) {
      final r = _line(input.lines[i], i);
      lines.add(r.json);
      sumSales += r.sales;
      sumDiscount += r.discount;
      sumNet += r.net;
      sumItemsDiscount += r.itemsDiscount;
      sumTotal += r.total;
      r.taxes.forEach((type, amount) {
        taxTotals[type] = (taxTotals[type] ?? EtaDecimal.zero) + amount;
      });
    }

    final extra = input.extraDiscount ?? EtaDecimal.zero;
    if (extra.isNegative) {
      throw const EtaBuildException(
          'extra_discount_negative', 'خصمُ المستند لا يكون سالباً');
    }
    final totalAmount = sumTotal - extra;

    final doc = <String, Object?>{
      'issuer': _party(input.issuer, issuer: true),
      if (input.receiver != null) 'receiver': _party(input.receiver!),
      'documentType': input.kind.code,
      'documentTypeVersion': input.version,
      'dateTimeIssued': _utcSeconds(input.issuedAt),
      'taxpayerActivityCode': input.activityCode.trim(),
      'internalID': input.internalId,
      if (input.kind != EtaDocumentKind.invoice)
        'references': List<Object?>.of(input.references),
      'invoiceLines': lines,
      'totalSalesAmount': sumSales,
      'totalDiscountAmount': sumDiscount,
      'netAmount': sumNet,
      'taxTotals': [
        for (final e in taxTotals.entries)
          <String, Object?>{'taxType': e.key, 'amount': e.value},
      ],
      'totalAmount': totalAmount,
      'extraDiscountAmount': extra,
      'totalItemsDiscountAmount': sumItemsDiscount,
    };
    return EtaBuiltDocument(
      document: doc,
      totalAmount: totalAmount,
      netAmount: sumNet,
      totalSalesAmount: sumSales,
    );
  }

  // ── الرأس ────────────────────────────────────────────────────────────────

  void _validateHeader(EtaDocumentInput d) {
    if (!supportedVersions.contains(d.version)) {
      throw EtaBuildException('document_version_unsupported',
          'نسخةُ المستند «${d.version}» غيرُ مدعومة (1.0 أو 0.9)');
    }
    if (d.lines.isEmpty) {
      throw const EtaBuildException(
          'lines_required', 'المستندُ يحتاج سطراً واحداً على الأقلّ');
    }
    if (d.activityCode.trim().isEmpty) {
      throw const EtaBuildException('activity_code_required',
          'رمزُ النشاط (taxpayerActivityCode) إلزاميٌّ');
    }
    if (d.internalId.trim().isEmpty) {
      throw const EtaBuildException(
          'internal_id_required', 'المرجعُ الداخليُّ (internalID) إلزاميّ');
    }

    final issuer = d.issuer;
    if (issuer.type != 'B') {
      throw EtaBuildException('issuer_type_unsupported',
          'نوعُ المُصدِر «${issuer.type}» غيرُ مدعوم (B فقط اليوم)');
    }
    if (issuer.id.trim().isEmpty || issuer.name.trim().isEmpty) {
      throw const EtaBuildException('issuer_incomplete',
          'اسمُ المُصدِر ورقمُ تسجيله إلزاميّان');
    }
    final a = issuer.address;
    if (a == null || !a.isComplete) {
      throw const EtaBuildException('issuer_address_incomplete',
          'عنوانُ المُصدِر ناقص: المحافظةُ والمدينةُ والشارعُ ورقمُ المبنى إلزاميّة');
    }
    if ((a.branchId ?? '').trim().isEmpty) {
      throw const EtaBuildException('issuer_branch_required',
          'رمزُ الفرع (branchID) إلزاميٌّ لمُصدِرٍ من النوع B');
    }

    final r = d.receiver;
    if (r != null &&
        r.id.trim().isNotEmpty &&
        r.id.trim() == issuer.id.trim()) {
      throw const EtaBuildException('receiver_is_issuer',
          'المستلمُ لا يكون هو المُصدِر نفسَه');
    }

    if (d.kind == EtaDocumentKind.invoice) {
      if (d.references.isNotEmpty) {
        throw const EtaBuildException('references_not_allowed',
            'المراجعُ للإشعار الدائن/المدين فقط');
      }
    } else if (d.references.isEmpty ||
        d.references.any((s) => s.trim().isEmpty)) {
      throw const EtaBuildException('references_required',
          'الإشعارُ الدائن/المدين يحمل uuid الفاتورة الأصليّة (references)');
    }
  }

  /// `yyyy-MM-ddTHH:mm:ssZ` — UTC بلا أجزاء ثانية (كما في الأمثلة الرسميّة).
  static String _utcSeconds(DateTime t) {
    final u = t.toUtc();
    String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    return '${p(u.year, 4)}-${p(u.month)}-${p(u.day)}T${p(u.hour)}:${p(u.minute)}:${p(u.second)}Z';
  }

  Map<String, Object?> _party(EtaParty p, {bool issuer = false}) {
    final a = p.address;
    return <String, Object?>{
      'address': <String, Object?>{
        if (issuer) 'branchID': a?.branchId?.trim() ?? '',
        'country': a?.country ?? 'EG',
        'governate': a?.governate ?? '',
        'regionCity': a?.regionCity ?? '',
        'street': a?.street ?? '',
        'buildingNumber': a?.buildingNumber ?? '',
        if (_has(a?.postalCode)) 'postalCode': a!.postalCode,
        if (_has(a?.floor)) 'floor': a!.floor,
        if (_has(a?.room)) 'room': a!.room,
        if (_has(a?.landmark)) 'landmark': a!.landmark,
        if (_has(a?.additionalInformation))
          'additionalInformation': a!.additionalInformation,
      },
      'type': p.type,
      'id': p.id.trim(),
      'name': p.name,
    };
  }

  static bool _has(String? s) => s != null && s.trim().isNotEmpty;

  // ── السطر ────────────────────────────────────────────────────────────────

  _LineResult _line(EtaLineInput l, int index) {
    final at = 'السطر ${index + 1}';
    if (!allowedItemTypes.contains(l.itemType)) {
      throw EtaBuildException('unsupported_item_type',
          '$at: نوعُ الصنف «${l.itemType}» مرفوض — GS1 أو EGS فقط');
    }
    if (l.itemCode.trim().isEmpty) {
      throw EtaBuildException('item_code_required', '$at: كودُ الصنف إلزاميّ');
    }
    if (l.unitType.trim().isEmpty) {
      throw EtaBuildException('unit_type_required', '$at: الوحدةُ إلزاميّة');
    }
    if (l.description.trim().isEmpty) {
      throw EtaBuildException('description_required', '$at: وصفُ الصنف إلزاميّ');
    }
    if (l.quantity <= EtaDecimal.zero) {
      throw EtaBuildException('quantity_invalid', '$at: الكميّةُ أكبرُ من صفر');
    }

    final unit = <String, Object?>{'currencySold': l.currencySold};
    final EtaDecimal amountEgp;
    if (l.currencySold == 'EGP') {
      if (l.unitPrice.isNegative) {
        throw EtaBuildException('price_invalid', '$at: السعرُ لا يكون سالباً');
      }
      amountEgp = l.unitPrice;
      unit['amountEGP'] = amountEgp;
    } else {
      final sold = l.amountSold;
      final fx = l.currencyExchangeRate;
      if (sold == null || fx == null || sold.isNegative || fx <= EtaDecimal.zero) {
        throw EtaBuildException('foreign_currency_incomplete',
            '$at: العملةُ الأجنبيّةُ تلزمها amountSold وcurrencyExchangeRate صالحتان');
      }
      amountEgp = sold * fx;
      unit['amountEGP'] = amountEgp;
      unit['amountSold'] = sold;
      unit['currencyExchangeRate'] = fx;
    }

    final sales = l.quantity * amountEgp;

    final rate = l.discountRate;
    if (rate != null && (rate.isNegative || rate > EtaDecimal.fromInt(100))) {
      throw EtaBuildException('discount_rate_invalid',
          '$at: معدّلُ الخصم بين 0 و100');
    }
    final discount = rate != null
        ? sales.percent(rate)
        : (l.discountAmount ?? EtaDecimal.zero);
    if (discount.isNegative || discount > sales) {
      throw EtaBuildException('discount_invalid',
          '$at: الخصمُ بين صفرٍ وإجماليّ المبيعات (salesTotal)');
    }
    final net = sales - discount;
    final itemsDiscount = l.itemsDiscount ?? EtaDecimal.zero;
    if (itemsDiscount.isNegative) {
      throw EtaBuildException('items_discount_invalid',
          '$at: itemsDiscount لا يكون سالباً');
    }

    // ── الضرائب ───────────────────────────────────────────────────────────
    final seen = <String>{};
    for (final t in l.taxes) {
      if (!RegExp(r'^T([1-9]|1\d|20)$').hasMatch(t.taxType)) {
        throw EtaBuildException('tax_type_invalid',
            '$at: نوعُ الضريبة «${t.taxType}» ليس من T1..T20');
      }
      if (!seen.add(t.taxType)) {
        throw EtaBuildException('tax_type_duplicate',
            '$at: ${t.taxType} مرّتين — النوعُ يتكرّر مرّةً واحدةً في السطر');
      }
      if (t.rate.isNegative || t.rate > EtaDecimal.fromInt(999)) {
        throw EtaBuildException('tax_rate_invalid', '$at: النسبةُ بين 0 و999');
      }
      if (t.subType.trim().isEmpty) {
        throw EtaBuildException('tax_subtype_required',
            '$at: النوعُ الفرعيُّ للضريبة ${t.taxType} إلزاميّ');
      }
    }
    EtaTaxInput? tax(String type) {
      for (final t in l.taxes) {
        if (t.taxType == type) return t;
      }
      return null;
    }

    final amounts = <String, EtaDecimal>{};
    const fixedTypes = {'T3', 'T6', 'T14'};
    var taxableFees = EtaDecimal.zero; // T5..T12
    var nonTaxable = EtaDecimal.zero; // T13..T20

    for (final t in l.taxes) {
      final n = int.parse(t.taxType.substring(1));
      if (fixedTypes.contains(t.taxType)) {
        final a = t.amount;
        if (a == null || a.isNegative || !t.rate.isZero) {
          throw EtaBuildException('tax_fixed_amount_required',
              '$at: ${t.taxType} مبلغٌ ثابتٌ — يلزمه amount ونسبةٌ صفر');
        }
        amounts[t.taxType] = a;
      } else if (n >= 5 && n <= 12) {
        amounts[t.taxType] = net.percent(t.rate);
      } else if (n >= 13) {
        amounts[t.taxType] = net.percent(t.rate);
      }
      if (n >= 5 && n <= 12) taxableFees += amounts[t.taxType]!;
      if (n >= 13) nonTaxable += amounts[t.taxType]!;
    }
    final t3 = amounts['T3'] ?? EtaDecimal.zero;
    final t2In = tax('T2');
    if (t2In != null) {
      amounts['T2'] = (net + taxableFees + t3).percent(t2In.rate);
    }
    final t2 = amounts['T2'] ?? EtaDecimal.zero;
    final t1In = tax('T1');
    if (t1In != null) {
      amounts['T1'] = (net + taxableFees + t2 + t3).percent(t1In.rate);
    }
    final t4In = tax('T4');
    if (t4In != null) {
      amounts['T4'] = (net - itemsDiscount).percent(t4In.rate);
    }

    final total = net +
        (amounts['T1'] ?? EtaDecimal.zero) +
        t2 +
        t3 +
        taxableFees +
        nonTaxable -
        itemsDiscount -
        (amounts['T4'] ?? EtaDecimal.zero);

    final json = <String, Object?>{
      'description': l.description,
      'itemType': l.itemType,
      'itemCode': l.itemCode.trim(),
      'unitType': l.unitType.trim(),
      'quantity': l.quantity,
      if (_has(l.internalCode)) 'internalCode': l.internalCode,
      'salesTotal': sales,
      'total': total,
      'valueDifference': EtaDecimal.zero,
      'totalTaxableFees': taxableFees,
      'netTotal': net,
      'itemsDiscount': itemsDiscount,
      'unitValue': unit,
      'discount': <String, Object?>{
        'rate': rate ?? EtaDecimal.zero,
        'amount': discount,
      },
      'taxableItems': [
        for (final t in l.taxes)
          <String, Object?>{
            'taxType': t.taxType,
            'amount': amounts[t.taxType]!,
            'subType': t.subType,
            'rate': t.rate,
          },
      ],
    };
    return _LineResult(
      json: json,
      sales: sales,
      discount: discount,
      net: net,
      itemsDiscount: itemsDiscount,
      total: total,
      taxes: amounts,
    );
  }
}

class _LineResult {
  const _LineResult({
    required this.json,
    required this.sales,
    required this.discount,
    required this.net,
    required this.itemsDiscount,
    required this.total,
    required this.taxes,
  });

  final Map<String, Object?> json;
  final EtaDecimal sales;
  final EtaDecimal discount;
  final EtaDecimal net;
  final EtaDecimal itemsDiscount;
  final EtaDecimal total;
  final Map<String, EtaDecimal> taxes;
}
