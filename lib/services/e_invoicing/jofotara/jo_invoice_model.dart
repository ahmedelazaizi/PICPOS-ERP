// نموذج فاتورة JoFotara: رأس الفاتورة وأطرافها وسطورها. نقي لا يعرف القاعدة
// ولا الشبكة. المجاميع من [computeJoTotals] وحدها (لا حساب مكرَّر هنا).
library;

import 'jo_amount.dart';
import 'jo_totals.dart';
import 'jo_type_code.dart';

/// فئة الضريبة على السطر (الدليل ص42): `S` خاضع (1 و2 و3 و4 و5 و7 و8 و10 و16)،
/// `Z` معفى، `O` خاضع لنسبة الصفر (الملحق §2.9). التبديل بين Z وO يُغيّر
/// المعاملة الضريبية، فالرمز يُكتب من هنا وحده.
enum JoTaxCategory {
  s('S'),
  z('Z'),
  o('O');

  const JoTaxCategory(this.code);
  final String code;
}

/// سطر فاتورة. السعر **قبل** الضريبة والخصم موجب (الدليل ص20-21 و41).
final class JoLine {
  const JoLine({
    required this.lineId,
    required this.name,
    required this.qty,
    required this.unitPriceExTax,
    required this.discount,
    this.category = JoTaxCategory.s,
    required this.ratePct,
  });

  /// رقم تسلسلي لا يتكرر في الفاتورة، ويبقى كما هو في الأصلية عند الإرجاع.
  final int lineId;
  final String name;
  final JoAmount qty;
  final JoAmount unitPriceExTax;
  final JoAmount discount;
  final JoTaxCategory category;

  /// بالمئة (16 تعني 16%).
  final JoAmount ratePct;

  JoTotalsLine get totalsLine => JoTotalsLine(
        qty: qty,
        unitPriceExTax: unitPriceExTax,
        discount: discount,
        ratePct: ratePct,
      );
}

/// البائع (المكلَّف): الرقم الضريبي واسمه المسجَّل وتسلسل مصدر الدخل (الدليل ص15 و18).
final class JoSeller {
  const JoSeller({
    required this.tin,
    required this.registeredName,
    required this.incomeSourceSeq,
  });

  final String tin;
  final String registeredName;
  final String incomeSourceSeq;
}

/// المشتري: كل الحقول اختيارية في النموذج؛ إلزامها يخص المحقق المحلي (د4).
final class JoBuyer {
  const JoBuyer({
    this.name,
    this.idScheme,
    this.idValue,
    this.postalCode,
    this.cityCode,
    this.phone,
  });

  final String? name;

  /// `NIN` أو `PN` أو `TN` (الدليل ص16-17).
  final String? idScheme;
  final String? idValue;
  final String? postalCode;

  /// رمز المحافظة مثل `JO-AM`.
  final String? cityCode;
  final String? phone;
}

/// مرجع الفاتورة الأصلية وسبب الإرجاع (`BillingReference` و`PaymentMeans`).
final class JoReturnRef {
  const JoReturnRef({
    required this.originalId,
    required this.originalUuid,
    required this.originalTotal,
    required this.reason,
  });

  final String originalId;
  final String originalUuid;

  /// إجمالي الفاتورة الأصلية (يُكتب في `DocumentDescription`).
  final JoAmount originalTotal;
  final String reason;
}

/// الفاتورة كاملة. الإرجاع = وجود [returnRef] (رمز 381 بدل 388).
final class JoInvoiceModel {
  const JoInvoiceModel({
    required this.id,
    required this.uuid,
    required this.icv,
    required this.issuedAt,
    required this.taxpayer,
    required this.kind,
    required this.payment,
    required this.seller,
    required this.lines,
    this.buyer = const JoBuyer(),
    this.currency = 'JOD',
    this.note,
    this.returnRef,
  });

  /// `cbc:ID` ويشكّل مع [uuid] المفتاح الرئيسي عند الدائرة (الدليل ص12 و104).
  final String id;
  final String uuid;

  /// العدّاد من 1 ويشترك فيه البيع والإرجاع (الدليل F2 وF4).
  final int icv;

  /// لحظة الإصدار؛ التاريخ المكتوب بتوقيت عمّان ([joLocalDate]).
  final DateTime issuedAt;
  final JoTaxpayerKind taxpayer;
  final JoInvoiceKind kind;
  final JoPayment payment;
  final JoSeller seller;
  final JoBuyer buyer;
  final List<JoLine> lines;

  /// `DocumentCurrencyCode`؛ المدعوم `JOD` وحده (انظر jo_ubl_builder.dart).
  final String currency;
  final String? note;
  final JoReturnRef? returnRef;

  bool get isReturn => returnRef != null;

  JoTypeCode get typeCode => JoTypeCode.of(taxpayer, kind, payment);

  /// فاتورة الدخل بلا ضريبة إطلاقاً (الدليل ص18-21).
  bool get isTaxable => taxpayer != JoTaxpayerKind.income;

  JoTotals get totals => computeJoTotals(
        [for (final l in lines) l.totalsLine],
        taxable: isTaxable,
      );
}
