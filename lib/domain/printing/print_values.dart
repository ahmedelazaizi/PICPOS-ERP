// قيمُ حقول المطبوع — حسابٌ خالصٌ، مصدرٌ واحدٌ للمسارين.
//
// ── لماذا هنا لا في الخدمة ────────────────────────────────────────────────
// المسارُ القديم (`layout_version == 1`) يحلّ كلَّ حقلٍ داخل مبدّلٍ يُرجع
// **ودجتَ `pw`**، والمسارُ الجديد (`== 2`) يحتاج **نصّاً** يضعه في
// `LayoutEngine.paginate(values: …)`. فلو كُتب لكلٍّ حاسبُه لافترقا: يُصلَح
// عطبٌ في أحدهما ويبقى في الآخر، ويخرج المستندُ نفسُه بقيمتين مختلفتين حسب
// نسخة التخطيط.
//
// وهذا هو **عينُ** الحساب الذي كان في `TemplatedInvoiceService._getDataValue`
// — نُقل كما هو لا أُعيد كتابتُه، والملفّاتُ الذهبيّةُ السبعةُ والعشرون هي
// الدليلُ على أنّ المطبوعَ لم يتحرّك بحرف.
//
// ولا `package:pdf` هنا ولا `package:flutter`: يحرسه
// `test/structural/template_document_has_no_ui_deps_test.dart`.

import 'package:picpos_erp/core/utils/time_display.dart';
import '../entities/shift_closing_snapshot.dart';
import 'company_identity.dart';
import 'amount_in_words.dart';
import 'cash_tender_tag.dart';
import 'party_statement_snapshot.dart';
import 'tax_breakdown.dart';
export '../../core/utils/time_display.dart' show formatClock;

/// ملاحظاتُ الإيصال (الوسمُ سطراً).
String? receiptNotesText(String? notes, String locale) =>
    CashTenderTag.forReceipt(notes, locale: locale);

/// علامةُ **يسار-إلى-يمين** — `U+200E LRM`.
const String kLrm = '‎';

/// يُثبّت اتّجاهَ معرِّفٍ لاتينيٍّ داخلَ فقرةٍ عربيّة.
///
/// ── العطبُ الذي يعالجه ────────────────────────────────────────────────────
///
/// رقمٌ مثل `310-123-456-789` بعد تسميةٍ عربيّةٍ يخرج على الورق
/// `789-456-123-310` — **مقلوبَ المقاطع**. وكان مشحوناً فعلاً؛ يُرى في
/// `test/goldens/printing/asset_a4_customer_statement.txt`.
///
/// ── الجذر: قاعدةُ W2 لا W4 ───────────────────────────────────────────────
///
/// الأرقامُ اللاتينيّةُ صنفُها `EN`، وقاعدةُ **W2** تحوّلها إلى `AN` حين
/// يكون أقربُ صنفٍ قويٍّ **سابقٍ** هو `AL` (حرفٌ عربيّ) — وهو حالُ التسمية
/// قبلها. وبعد التحوّل **تسقط W4**: هي تصل `EN ES EN` فقط ولا تعرف
/// `AN ES AN`، فتبقى الشُّرَطُ محايدةً وتُقطَّع السلسلةُ مقاطعَ تُرتَّب من
/// اليمين لليسار ⇒ الانقلاب.
///
/// ⚠️ **ولا يُعالَج بـ`U+2066 LRI`** رغم أنّه المحرفُ «الصحيح» نظريّاً:
/// حزمةُ الـPDF **لا تنفّذ محارفَ العزل**، فيمرُّ كأنّه لا شيءٌ ويبقى
/// الرقمُ مقلوباً. وقد وُصف ذلك العلاجُ في تسليمٍ أقدمَ وهو لا يعمل.
///
/// و`LRM` يعمل لأنّه **صنفٌ قويٌّ يساريّ**: يصير هو أقربَ صنفٍ قويٍّ سابق،
/// فلا تنطبق W2، فتبقى الأرقامُ `EN`، فتعمل W4 وتصل السلسلةَ مقطعاً واحداً.
///
/// ويُحاط الطرفان: الأوّلُ يمنع W2، والأخيرُ يمنع امتدادَ الاتّجاه
/// اليساريِّ إلى ما بعده.
String ltrIsolate(String value) => value.isEmpty ? value : '$kLrm$value$kLrm';

/// علامةُ **يمين-إلى-يسار** — `U+200F RLM`.
const String kRlm = '‏';

/// نسبةٌ لاتينيّةٌ تُغرَس **وسطَ** نصٍّ عربيٍّ يتبعها المزيدُ منه.
///
/// تختلف عن [ltrIsolate] في الختم وحدَه، والفرقُ مقيسٌ لا نظريّ:
///
/// راسمُ التدفّق يكتب الحقلَ سطراً واحداً `'$label: $value'`. فحين تُختم
/// النسبةُ بـ`LRM` ترث النقطتان اتّجاهاً يساريّاً، فتنضمّ هي **والقيمةُ**
/// إلى جزيرةٍ يساريّةٍ واحدة، وتُرسَم القيمةُ يمينَ النسبة:
///
///     ﺿﺮﻳﺒﺔ ﺍﻟﻘﻴﻤﺔ ﺍﻟﻤﻀﺎﻓﺔ   11.76   16%:
///
/// وهو صحيحٌ بخوارزمية bidi (الجزيرةُ تُقرأ يساراً-يميناً) لكنّ المسحَ
/// البصريَّ لقارئٍ عربيٍّ يرى **القيمةَ قبل النسبة** — وورقةُ العميل تُقرأ
/// بالعين لا بالخوارزمية، وقيمةٌ في موضع النسبة تُقرأ خطأً.
///
/// و`RLM` يُعيد ما بعد النسبة إلى اليمين، فيصير المرسومُ:
///
///     ﺿﺮﻳﺒﺔ ﺍﻟﻘﻴﻤﺔ ﺍﻟﻤﻀﺎﻓﺔ   :16%   11.76
///
/// ⚠️ **والنقطتان تسبقان النسبةَ ولا تلتصقان بالتسمية** — مقيسٌ لا مفترَض،
/// وهو أثرٌ باقٍ. وقُبل عن قصد: ترتيبُ «تسمية ← نسبة ← قيمة» هو ما يمنع
/// سوءَ القراءة، وموضعُ نقطتَين تفصيلُ شكلٍ لا يقلب معنى. ويقع في راسم
/// التدفّق وحدَه (قالبٌ مبذورٌ واحد)؛ وقوالبُ الأصول تفصل التسميةَ عن
/// القيمة عنصرَين فتخرج سليمةً تماماً.
///
/// و`LRM` في الصدر يبقى ضروريّاً كما هو في [ltrIsolate]: بدونه تنطبق W2
/// فتنقلب أرقامُ النسبة.
String ltrTagInRtl(String value) => value.isEmpty ? value : '$kLrm$value$kRlm';

/// كلُّ ما يحتاجه حقلٌ ليُحلَّ نصّاً.
///
/// حاملُ بياناتٍ خالصٌ — لا يقرأ قاعدةً ولا يبني ودجت. تبنيه طبقةُ الخدمة
/// مرّةً وتمرّره.
class PrintPayload {
  final String invoiceNumber;
  final DateTime date;

  final String? customerName;
  final String? customerPhone;
  final String? customerAddress;
  final String? adhocCustomerName;
  final String? adhocCustomerPhone;

  final String companyName;
  final String companyAddress;
  final String companyPhone;
  final String? companyTaxId;

  /// الاسمُ الإنجليزيُّ والسجلُّ التجاريُّ — يحفظهما المعالج ويحرّرهما
  /// «معلومات الشركة». قاعدةُ ظهورهما في `company_identity.dart`.
  final String? companyNameEn;
  final String? companyCrNumber;

  /// لغةُ المستند (`ar` | `en`) — تحسم أيُّ اسمٍ يكون الرئيسيّ.
  final String locale;

  final String paymentMethod;
  final String? cashierName;
  final String? saleType;
  final String? notes;
  final String? salesInvoiceFooterNote;

  final double subtotal;
  final double discount;
  final double tax;
  final double deliveryFee;
  final double total;
  final double paid;
  final double remaining;

  final String? orderNumber;
  final String? platformOrderNumber;

  final double? cashAmount;
  final double? bankAmount;
  final double? clickAmount;

  /// منازلُ الكسر للمستند كلِّه — تُحسم مرّةً في الخدمة كي لا يفترق
  /// الإجماليُّ عن الجدول في نفس الورقة.
  final int decimals;

  /// رقمُ الطرف الضريبيّ (`customer_tax_number`) — `Parties.taxId` ثم `tin`.
  /// `null` للعميل العابر وللمستندات التي لا طرفَ ضريبيّاً لها.
  final String? customerTaxNumber;

  /// رقمُ الفاتورة الأصليّة في المرتجع (`original_invoice_number`). `null` لغير
  /// المرتجعات.
  final String? originalInvoiceNumber;

  /// أسطرُ الضريبة بالنسبة (`tax_breakdown`) — فارغةٌ حين لا أسطرَ مصدراً.
  final List<TaxBreakdownLine> taxBreakdown;

  /// عددُ البنود الحقيقيّة وإجماليُّ كمّيّاتها — `null` ⇒ المنادي لم يمرّر بنوداً.
  final int? itemsCount;
  final double? totalQuantity;

  /// هل يوجد شعارٌ مطبوع (`has_logo`)، لشرطِ الإظهار `has_logo == 1`.
  final bool hasLogo;

  /// اسمُ فرع المستند (`branch_name`) — `null` حين لا فرعَ على المستند.
  final String? branchName;

  /// عملةُ المستند لـ`amount_in_words` — رمزُها واسمُها العربيّ.
  final String currencyCode;
  final String? currencyNameAr;

  const PrintPayload({
    required this.invoiceNumber,
    required this.date,
    required this.companyName,
    required this.companyAddress,
    required this.companyPhone,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.deliveryFee,
    required this.total,
    required this.paid,
    required this.remaining,
    this.customerName,
    this.customerPhone,
    this.customerAddress,
    this.adhocCustomerName,
    this.adhocCustomerPhone,
    this.companyTaxId,
    this.companyNameEn,
    this.companyCrNumber,
    this.locale = 'ar',
    this.paymentMethod = 'نقدي',
    this.cashierName,
    this.saleType,
    this.notes,
    this.salesInvoiceFooterNote,
    this.orderNumber,
    this.platformOrderNumber,
    this.cashAmount,
    this.bankAmount,
    this.clickAmount,
    this.decimals = 2,
    this.customerTaxNumber,
    this.originalInvoiceNumber,
    this.taxBreakdown = const [],
    this.itemsCount,
    this.totalQuantity,
    this.hasLogo = false,
    this.currencyCode = 'JOD',
    this.currencyNameAr,
    this.branchName,
  });
}

/// رقمُ الطرف الضريبيّ المطبوع: `taxId` ثم `tin` — أوّلُ غير الفارغ، مقصوصاً.
///
/// عمودان للمعنى نفسِه في `Parties` (`tin` أضيف لامتثال السعودية/مصر)، والعميلُ
/// قد يحمل أيَّهما. `null` حين يغيبان.
String? partyTaxNumber(String? taxId, String? tin) {
  for (final v in [taxId, tin]) {
    if (v != null && v.trim().isNotEmpty) return v.trim();
  }
  return null;
}

/// كمّيّةٌ بلا أصفارٍ زائدة: `3` لا `3.000`، و`2.5` لا `2.500`.
String _plainQuantity(double v) => v == v.roundToDouble()
    ? v.toInt().toString()
    : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

/// ملخّصُ الضريبة: ثلاثةُ أسطرٍ معنونةٍ لكلّ نسبة؛ `''` بلا بيانات.
///
/// كلّ مقدارٍ في سطره: جمعُ النسبة والمبلغ في سطر RTL واحدٍ كان يدمجهما
/// بصريّاً. علامات LRM تحافظ على العدد دون الاعتماد على عزلٍ لا يدعمه PDF.
String formatTaxBreakdown(List<TaxBreakdownLine> lines, {int decimals = 2}) {
  String pct(double v) =>
      v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  return lines
      .map(
        (l) =>
            'النسبة: ${ltrIsolate('${pct(l.ratePercent)}%')}\n'
            'الخاضع للضريبة: ${ltrIsolate(l.taxable.toStringAsFixed(decimals))}\n'
            'الضريبة: ${ltrIsolate(l.tax.toStringAsFixed(decimals))}',
      )
      .join('\n');
}

/// نسبةٌ واحدة (`tax_breakdown_1..4`) لتصميمٍ ينمو بعدد النسب؛ الرابعة تحمل الباقي.
String formatTaxBreakdownSlot(List<TaxBreakdownLine> l, int slot, int dec) =>
    formatTaxBreakdown(
      slot < 4 ? l.skip(slot - 1).take(1).toList() : l.skip(3).toList(),
      decimals: dec,
    );

/// قيمةُ الحقل نصّاً — `''` تعني «لا بيانَ لهذا الحقل».
///
/// و`''` ليست إخفاقاً بل قرار: عنصرٌ بلا قيمةٍ **لا يُطبع**. تسميةٌ وحدَها
/// أسوأُ من لا شيء — القارئُ يظنّ البيانَ ناقصاً لا الحقلَ غيرَ مفعَّل، وهو
/// عطبٌ رُصد على ورقٍ حقيقيّ (‏«الكاشير:» و«المخزن:» بلا قيمة).
String resolveContentValue(String type, PrintPayload p) =>
    resolveKnownContentValue(type, p) ?? '';

/// يُميّز الحقلَ المجهول عن حقلٍ معروفٍ بلا بيانات لتبقى الشروطُ آمنة.
String? resolveKnownContentValue(String type, PrintPayload p) {
  String n(double v) => v.toStringAsFixed(p.decimals);

  switch (type) {
    case 'invoice_number':
      return p.invoiceNumber;
    case 'order_number':
      return p.platformOrderNumber ?? p.orderNumber ?? p.invoiceNumber;
    case 'date':
      return '${p.date.day}/${p.date.month}/${p.date.year}';
    case 'time':
      return formatClock(p.date, arabic: p.locale != 'en');
    case 'customer_name':
    case 'customer':
      return p.customerName ?? '';
    case 'customer_phone':
      return ltrIsolate(p.customerPhone ?? '');
    case 'customer_address':
      return p.customerAddress ?? '';
    case 'customer_tax_number':
      return ltrIsolate((p.customerTaxNumber ?? '').trim());
    case 'original_invoice_number':
      return ltrIsolate((p.originalInvoiceNumber ?? '').trim());
    case 'adhoc_customer_name':
      return p.adhocCustomerName ?? '';
    case 'adhoc_customer_phone':
      return ltrIsolate(p.adhocCustomerPhone ?? '');
    case 'company_name':
      // الرئيسيُّ وحدَه: الإنجليزيُّ في مستندٍ إنجليزيّ، وإلّا العربيّ. والسطرُ
      // الثانويُّ عنصرٌ مستقلٌّ (`company_name_en`) — صندوقُ `company_name`
      // بارتفاعٍ ثابتٍ ويليه عنصرٌ بإحداثيٍّ ثابت، فاسمان في صندوقٍ واحدٍ
      // كانا يلتفّان ويفيضان فوق العنوان (قِيس على فاتورة A4).
      return companyMainName(
        nameAr: p.companyName,
        nameEn: p.companyNameEn,
        locale: p.locale,
      );
    case 'company_name_en':
      // السطرُ الثانويُّ: الاسمُ الإنجليزيُّ على المستند العربيّ. وعلى
      // الإنجليزيّ `''` لأنّه صار الاسمَ الرئيسيَّ فلا يتكرّر.
      return companySecondaryName(
        nameAr: p.companyName,
        nameEn: p.companyNameEn,
        locale: p.locale,
      );
    case 'company_cr_number':
      return companyCrLine(p.companyCrNumber, locale: p.locale);
    case 'company_address':
      return p.companyAddress;
    case 'company_phone':
      return ltrIsolate(p.companyPhone);
    case 'company_tax_id':
    case 'company_tax_number':
      return companyTaxWithCr(
        taxId: p.companyTaxId,
        crNumber: p.companyCrNumber,
        locale: p.locale,
      );
    case 'tax_registration':
      return ltrIsolate(p.companyTaxId ?? '');
    case 'payment_method':
      return mapPaymentMethodLabel(p.paymentMethod);
    case 'sale_type':
      return mapSaleTypeLabel(p.saleType ?? '');
    case 'invoice_type_label':
      return p.saleType == null ? '' : mapSaleTypeLabel(p.saleType!);
    case 'cashier_name':
      return p.cashierName ?? '';
    case 'supplier_name':
      return p.customerName ?? '';
    case 'sales_invoice_footer_note':
      return p.salesInvoiceFooterNote ?? '';
    case 'notes':
      return receiptNotesText(p.notes, p.locale) ?? '';
    case 'kitchen_notes':
      return CashTenderTag.strip(p.notes) ?? '';
    case 'subtotal':
      return n(p.subtotal);
    case 'discount':
      return n(p.discount);
    case 'tax':
    case 'tax_amount':
      return n(p.tax);
    case 'delivery_fee':
      return n(p.deliveryFee);
    // المبلغُ قبل الضريبة = الإجماليُّ − الضريبة − رسمُ التوصيل: مشتقٌّ من
    // الإجماليّ المخزَّن نفسِه فيصحّ مع الأسعار الشاملة وغيرِ الشاملة معاً.
    case 'taxable_amount':
      return n((p.total - p.tax - p.deliveryFee).clamp(0, double.infinity));
    case 'tax_breakdown':
      return formatTaxBreakdown(p.taxBreakdown, decimals: p.decimals);
    case 'tax_breakdown_1':
    case 'tax_breakdown_2':
    case 'tax_breakdown_3':
    case 'tax_breakdown_4':
      return formatTaxBreakdownSlot(
        p.taxBreakdown,
        int.parse(type.substring(14)),
        p.decimals,
      );
    // التفقيطُ لإجماليّ المستند، بعملته. `''` للسالب (انظر `amountToArabicWords`).
    case 'amount_in_words':
    case 'total_in_words':
      return amountInWords(
        p.total,
        WordsCurrency.fromCode(p.currencyCode, nameAr: p.currencyNameAr),
      );
    case 'items_count':
      return p.itemsCount?.toString() ?? '';
    case 'total_quantity':
      return p.totalQuantity == null ? '' : _plainQuantity(p.totalQuantity!);
    // `1`/`0` لا `''`: الصفرُ **قيمةٌ** يقرؤها شرطُ الإظهار (`has_logo == 0`).
    case 'has_logo':
      return p.hasLogo ? '1' : '0';
    case 'total':
    case 'total_amount':
    case 'grand_total':
      return n(p.total);
    case 'paid':
    case 'paid_amount':
    case 'paid_total':
      return n(p.paid);
    case 'remaining':
      return n((p.total - p.paid).clamp(0, double.infinity));
    // الباقي من وسم المستلَم إن وُجد وإلا paid−total.
    case 'change':
      return n(CashTenderTag.parse(p.notes)?.change ??
          (p.paid - p.total).clamp(0, double.infinity));
    case 'tendered':
      final tt = CashTenderTag.parse(p.notes);
      return tt == null ? '' : n(tt.tendered);
    // حقولٌ لم تصل الخدمةَ بياناتُها بعد — تُرجع `''` عن قصد.
    case 'table_number':
      return p.platformOrderNumber ??
          p.adhocCustomerName ??
          p.customerName ??
          '';
    case 'branch_name':
      return p.branchName ?? '';
    case 'warehouse_name':
    case 'delivery_type':
    case 'delivery_address':
    case 'courier_name':
    case 'waiter_name':
      // ⚠️ **و`return` لا تعليقٌ وحدَه**: كانت الستّةُ تسقط إلى `cash_amount`
      //    التي تليها، فيطبع «الفرع» و«المخزن» و«الويتر» **المبلغَ النقديَّ**
      //    رقماً. مقيسٌ على البصمة الذهبيّة: «ﺍﻟﻔﺮﻉ: 300.00». وكان نائماً
      //    لأنّ أيَّ قالبٍ مشحونٍ لم يستعمل هذه المفاتيح قطُّ — استيقظ يومَ
      //    استعملها قالبُ A4 الافتراضيُّ الجديد.
      return '';
    // استردادُ مرتجع المبيعات — نقداً وبنكياً.
    case 'cash_amount':
    case 'cash_paid':
      return p.cashAmount == null ? '' : n(p.cashAmount!);
    case 'bank_amount':
    case 'bank_paid':
      return p.bankAmount == null ? '' : n(p.bankAmount!);
    case 'click_amount':
    case 'click_paid':
      return p.clickAmount == null ? '' : n(p.clickAmount!);
    case 'payment_breakdown':
      final methods = <String>[];
      if ((p.cashAmount ?? 0) != 0) methods.add('نقدي: ${n(p.cashAmount!)}');
      if ((p.bankAmount ?? 0) != 0) methods.add('بنك: ${n(p.bankAmount!)}');
      if ((p.clickAmount ?? 0) != 0) methods.add('كليك: ${n(p.clickAmount!)}');
      return methods.join(' | ');
    default:
      return null;
  }
}

/// تسميةُ الحقل العربيّة حين لا يكتب المصمّمُ تسميةً خاصّة.
String contentLabel(String type) =>
    const {
      'invoice_number': 'رقم الفاتورة',
      'order_number': 'رقم الطلب',
      'date': 'التاريخ',
      'time': 'الوقت',
      'customer_name': 'اسم العميل',
      'customer': 'العميل',
      'customer_phone': 'الهاتف',
      'customer_address': 'العنوان',
      'cashier_name': 'الكاشير',
      'payment_method': 'طريقة الدفع',
      'sale_type': 'نوع البيع',
      'invoice_type_label': 'نوع الفاتورة',
      'supplier_name': 'المورد',
      'notes': 'ملاحظات',
      'kitchen_notes': 'ملاحظات',
      'subtotal': 'المجموع',
      'discount': 'الخصم',
      'tax': 'الضريبة',
      'tax_amount': 'الضريبة',
      'delivery_fee': 'رسوم التوصيل',
      'customer_tax_number': 'الرقم الضريبي للعميل',
      'original_invoice_number': 'الفاتورة الأصلية',
      'taxable_amount': 'المبلغ الخاضع للضريبة',
      'tax_breakdown': 'ملخص الضريبة',
      'amount_in_words': 'المبلغ بالحروف',
      'total_in_words': 'المبلغ بالحروف',
      'items_count': 'عدد الأصناف',
      'total_quantity': 'إجمالي الكمية',
      'has_logo': 'الشعار',
      'total': 'الإجمالي',
      'total_amount': 'الإجمالي',
      'grand_total': 'الإجمالي',
      'paid': 'المدفوع',
      'paid_amount': 'المدفوع',
      'paid_total': 'إجمالي المدفوع',
      'remaining': 'المتبقي',
      'change': 'الباقي',
      'tendered': 'المستلَم',
      'cash_amount': 'نقداً',
      'cash_paid': 'نقداً',
      'bank_amount': 'بنكي',
      'bank_paid': 'بنكي',
      'click_amount': 'كليك',
      'click_paid': 'كليك',
      'payment_breakdown': 'تفصيل الدفع',
      'company_tax_id': 'السجل الضريبي',
      'company_tax_number': 'السجل الضريبي',
      'tax_registration': 'السجل الضريبي',
      'warehouse_name': 'المخزن',
      'branch_name': 'الفرع',
      'delivery_type': 'نوع التوصيل',
      'delivery_address': 'عنوان التوصيل',
      'courier_name': 'المندوب',
      'table_number': 'رقم الطاولة',
      'waiter_name': 'الويتر',
      'footer_text': 'التذييل',
    }[type] ??
    '';

/// حقلٌ يُرسم صفَّ «تسمية ↔ قيمة» بمحاذاةٍ إلى الحافّتين.
bool isTotalField(String type) => const {
  'subtotal',
  'discount',
  'tax',
  'tax_amount',
  'total',
  'total_amount',
  'grand_total',
  'paid',
  'paid_amount',
  'paid_total',
  'remaining',
  'change',
  'tendered',
  'cash_amount',
  'cash_paid',
  'bank_amount',
  'bank_paid',
  'click_amount',
  'click_paid',
  'payment_breakdown',
  'delivery_fee',
  'taxable_amount',
}.contains(type);

/// كودُ طريقة الدفع ⇒ تسميةٌ عربيّة.
///
/// وما لا يُعرف يُعاد كما هو لا يُبتلع: تسميةٌ عربيةٌ وصلت جاهزةً من منادٍ
/// آخر تمرّ، وكودٌ جديدٌ يظهر فيُرى بدل أن يختفي صامتاً.
String mapPaymentMethodLabel(String method) {
  switch (method.trim().toLowerCase()) {
    case 'cash':
      return 'نقدي';
    case 'card':
    case 'visa':
    case 'mastercard':
      return 'بطاقة';
    case 'bank':
    case 'transfer':
      return 'تحويل بنكي';
    case 'click':
      return 'كليك';
    case 'credit':
    case 'deferred':
      return 'آجل';
    case 'wallet':
      return 'محفظة';
    case 'mixed':
    case 'multi':
      return 'مختلط';
    default:
      return method;
  }
}

String mapSaleTypeLabel(String saleType) {
  switch (saleType.trim().toLowerCase()) {
    case 'cash':
      return 'نقدي';
    case 'credit':
      return 'آجل';
    case 'default':
      return 'محلي';
    case 'delivery':
      return 'توصيل';
    case 'takeaway':
      return 'سفري';
    case 'dine_in':
      return 'صالة';
    default:
      return saleType;
  }
}

/// قيمةُ حقلٍ من لقطة إغلاق الوردية — `null` تعني أن الحقل ليس من حقولها.
/// نفسُ محلّل المسار القديم، مع تمرير دقّة المستند دون ربطه بالخدمة.
String? resolveShiftClosingValue(
  String type,
  ShiftClosingSnapshot s, {
  int decimals = 2,
}) {
  String n(double v) => v.toStringAsFixed(decimals);

  switch (type) {
    case 'shift_invoice_count':
      return s.invoiceCount.toString();
    case 'shift_total_sales':
      return n(s.totalSales);
    case 'shift_system_cash':
      return n(s.systemCash);
    case 'shift_actual_cash':
      return n(s.actualCash);
    case 'shift_cash_variance':
      return n(s.cashVariance);
    case 'shift_system_card':
      return n(s.systemCard);
    case 'shift_actual_card':
      return n(s.actualCard);
    case 'shift_card_variance':
      return n(s.cardVariance);
    case 'shift_system_click':
      return n(s.systemClick);
    case 'shift_actual_click':
      return n(s.actualClick);
    case 'shift_click_variance':
      return n(s.clickVariance);
    case 'shift_total_variance':
      return n(s.totalVariance);
    case 'shift_total_expenses':
      return n(s.totalExpenses);
    case 'shift_cash_refunds':
      return n(s.cashRefunds);
    case 'shift_opening_balance':
      return n(s.openingBalance);
    case 'shift_cash_income':
      return n(s.cashIncome);
    case 'shift_credit_sales':
      return n(s.creditSales);
    case 'shift_credit_count':
      return s.creditSalesCount.toString();
    case 'shift_total_system':
      return n(s.systemCash + s.systemCard + s.systemClick);
    case 'shift_total_actual':
      return n(s.actualCash + s.actualCard + s.actualClick);
    case 'shift_status':
      if (s.totalVariance.abs() < 0.001) return 'مطابق';
      return s.totalVariance < 0
          ? 'عجز: ${n(s.totalVariance)}'
          : 'زيادة: +${n(s.totalVariance)}';
    case 'shift_number':
      final who = s.employeeName?.trim();
      final when = s.closedAt;
      if (who != null && who.isNotEmpty && when != null) {
        return '$who — ${when.day}/${when.month}/${when.year}';
      }
      return who?.isNotEmpty == true ? who! : '—';
    case 'shift_closing':
      return 'تقرير إغلاق الوردية';
    default:
      return null;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// كشفُ حساب الطرف
// ═══════════════════════════════════════════════════════════════════════════

/// أعمدةُ جدول الحركة، بمفاتيحها كما يبنيها [PartyStatementSnapshot.rowMaps].
///
/// ⚠️ **مصدرٌ واحدٌ للاثنين**: مفتاحٌ في الصفوف بلا عمودٍ هنا يختفي من الورقة،
/// وعمودٌ هنا بلا مفتاحٍ هناك يخرج فارغاً — وكلاهما صامت.
const ledgerColumnKeys = <String>[
  'date',
  'document',
  'description',
  'debit',
  'credit',
  'balance',
];

/// قيمةُ حقلٍ من لقطة كشف الحساب — **و`null` تعني «هذا النوع ليس لي»**.
///
/// ── ولماذا `null` لا `''` ─────────────────────────────────────────────────
/// نفسُ عقد `resolveShiftValue` بحرفه: `''` تعني «حقلي وقيمتُه فارغة»
/// فيُسقَط العنصرُ من الورقة، و`null` تعني «ليس حقلي» فيُسأل مُحلِّلُ الفاتورة
/// بعدي. ولو أرجعتُ `''` في `default` لخطفتُ **كلَّ** حقول الفاتورة فخرج
/// كشفُ الحساب بلا اسم شركةٍ ولا تاريخ.
///
/// و[decimals] منازلُ المستند — تُحسم مرّةً كي لا يفترق الإجماليُّ عن الجدول
/// في نفس الورقة.
String? resolvePartyStatementValue(
  String type,
  PartyStatementSnapshot s, {
  int decimals = 2,
}) {
  String n(double v) => v.toStringAsFixed(decimals);
  String d(DateTime v) => '${v.day}/${v.month}/${v.year}';

  switch (type) {
    case 'party_name':
      return s.partyName;
    case 'party_code':
      return s.partyCode;
    case 'party_tax_number':
      return s.partyTaxNumber ?? '';
    case 'period_from':
      return d(s.periodFrom);
    case 'period_to':
      return d(s.periodTo);
    case 'credit_limit':
      return n(s.creditLimit);
    case 'opening_balance':
      return n(s.openingBalance);
    case 'total_debit':
      return n(s.totalDebit);
    case 'total_credit':
      return n(s.totalCredit);
    case 'closing_balance':
      return n(s.closingBalance);

    // ⚠️ حقلانِ متبادلان: المتأخّراتُ للعميل، والأوراقُ القائمةُ للمورد.
    //    و`null` للطرف الآخر تعني «ليس حقلي» فيُحذف العنصرُ من الورقة بدل
    //    أن يطبع «متأخرات: 0.00» على كشف مورد.
    case 'overdue_amount':
      return s.isSupplier ? null : n(s.overdueAmount);
    case 'outstanding_papers':
      return s.isSupplier ? n(s.outstandingPapers) : null;

    case 'ageing_buckets':
      return formatAgeingBuckets(s.ageingBuckets, decimals: decimals);

    // تسميةُ الطرف تنقلب بنوعه — كشفُ مورّدٍ لا يقول «العميل».
    case 'party_role':
      return s.isSupplier ? 'مورد' : 'عميل';

    default:
      // ← الحرفُ المهمّ: لا يخطف أنواعَ الفاتورة.
      return null;
  }
}

/// «٠-٣٠: ١٢٣٫٠٠ · ٣١-٦٠: ٤٥٫٠٠» — سطرٌ واحد.
///
/// وفارغةٌ تُرجع `''` لا «لا يوجد»: العنصرُ بلا قيمةٍ لا يُطبع أصلاً.
String formatAgeingBuckets(Map<String, double> buckets, {int decimals = 2}) {
  if (buckets.isEmpty) return '';
  return buckets.entries
      .map((e) => '${e.key}: ${e.value.toStringAsFixed(decimals)}')
      .join(' · ');
}
