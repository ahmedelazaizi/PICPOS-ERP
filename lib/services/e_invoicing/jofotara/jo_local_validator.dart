import '../../../core/config/country_profile.dart';
import 'jo_amount.dart';
import 'jo_invoice_model.dart';
import 'jo_policy.dart';
import 'jo_type_code.dart';
import 'jo_ubl_builder.dart';

final class JoIssue {
  const JoIssue(this.code, this.fieldPath, this.messageAr, {this.blocking = true});
  final String code;
  final String fieldPath;
  final String messageAr;
  final bool blocking;
}

abstract final class JoLocalValidator {
  static List<JoIssue> validate(JoInvoiceModel invoice, JoPolicy policy) {
    final issues = <JoIssue>[];
    _validateBuyer(invoice, policy, issues);
    _validateLines(invoice, issues);
    if (!invoice.totals.writtenValuesBalance()) {
      issues.add(const JoIssue('total_general_amount', 'totals',
          'مجموع الفاتورة المكتوب لا يطابق مكوناته ضمن هامش التقريب'));
    }
    try {
      final xml = JoUblBuilder.build(invoice);
      issues.addAll(validateXml(xml));
    } on JoUnsupportedError {
      issues.add(const JoIssue('unsupported_invoice', 'typeCode',
          'نوع الفاتورة أو عملتها غير مدعوم محلياً'));
    }
    return List.unmodifiable(issues);
  }

  /// يُفحص المستند الفعلي بعد البناء وقبل الإرسال، لا النموذج وحده.
  static List<JoIssue> validateXml(String xml) {
    if (xml.startsWith('$kJoInvoiceOpenTag\n')) return const [];
    return const [JoIssue('invoice_minification', 'xml',
        'وسم الفاتورة الأول يجب أن يكون كاملاً في سطر واحد')];
  }
}

bool _blank(String? text) => text == null || text.trim().isEmpty;

void _validateBuyer(JoInvoiceModel invoice, JoPolicy policy, List<JoIssue> issues) {
  final buyer = invoice.buyer;
  final total = invoice.totals.taxInclusive;
  // القاعدة القديمة مرتبطة بحارس التفعيل وتستخدم double وحداً ثابتاً؛
  // المحقق يعمل قبل التفعيل ويقارن عشرياً وبحد الشركة القابل للضبط.
  final internalReached = total >= policy.cashBuyerThreshold;
  final governmentNameReached = total >= JoAmount.fromInt(10000);
  if (_blank(buyer.name) && (invoice.payment == JoPayment.receivable ||
      internalReached || governmentNameReached)) {
    issues.add(const JoIssue('buyer_name_required', 'buyer.name', 'اسم المشتري إلزامي لهذه الفاتورة'));
  }
  if (_blank(buyer.phone) && (invoice.payment == JoPayment.receivable || internalReached)) {
    issues.add(const JoIssue('buyer_phone_required', 'buyer.phone', 'هاتف المشتري إلزامي وفق سياسة الشركة'));
  }
  _validateBuyerIdentity(invoice, issues);
  final postal = buyer.postalCode;
  if (!_blank(postal) && postal!.trim().length > 5) {
    issues.add(const JoIssue('buyer_postal_length', 'buyer.postalCode', 'الرمز البريدي لا يتجاوز خمس خانات'));
  }
  final city = buyer.cityCode;
  if (!_blank(city) && !_cities.contains(city!.trim())) {
    issues.add(const JoIssue('buyer_city_code', 'buyer.cityCode', 'رمز المحافظة غير صالح'));
  }
  final phone = buyer.phone;
  if (!_blank(phone) && !RegExp(r'^[0-9]{9,14}$').hasMatch(phone!.trim())) {
    issues.add(const JoIssue('buyer_phone_format', 'buyer.phone', 'الهاتف من 9 إلى 14 رقماً'));
  }
}

const _cities = {'JO-AM', 'JO-IR', 'JO-AZ', 'JO-BA', 'JO-MN', 'JO-MD',
  'JO-MA', 'JO-KA', 'JO-JA', 'JO-AT', 'JO-AQ', 'JO-AJ'};

void _validateBuyerIdentity(JoInvoiceModel invoice, List<JoIssue> issues) {
  final buyer = invoice.buyer;
  final scheme = buyer.idScheme?.trim();
  final id = buyer.idValue?.trim();
  if ((!_blank(scheme) || !_blank(id)) &&
      (_blank(scheme) || !kJoBuyerIdTypes.contains(scheme))) {
    issues.add(const JoIssue('buyer_id_scheme', 'buyer.idScheme', 'نوع هوية المشتري غير صالح'));
  }
  if ((!_blank(scheme) || !_blank(id)) &&
      (_blank(id) || !RegExp(r'^[0-9]+$').hasMatch(id!))) {
    issues.add(const JoIssue('buyer_id_digits', 'buyer.idValue', 'هوية المشتري يجب أن تتكون من أرقام فقط'));
  }
  if (invoice.kind == JoInvoiceKind.devZone && (scheme != 'TN' || _blank(id))) {
    issues.add(const JoIssue('dev_zone_buyer_tin', 'buyer.idValue', 'الرقم الضريبي للمشتري إلزامي في المناطق التنموية'));
  }
}

void _validateLines(JoInvoiceModel invoice, List<JoIssue> issues) {
  final ids = <int>{};
  for (var i = 0; i < invoice.lines.length; i++) {
    final line = invoice.lines[i];
    final path = 'lines[$i]';
    if (!ids.add(line.lineId)) {
      issues.add(JoIssue('line_id_duplicate', '$path.lineId', 'رقم السطر مكرر'));
    }
    if (line.qty <= JoAmount.zero) {
      issues.add(JoIssue('line_quantity', '$path.qty', 'الكمية يجب أن تكون أكبر من صفر'));
    }
    if (line.unitPriceExTax <= JoAmount.zero) {
      issues.add(JoIssue('line_unit_price', '$path.unitPriceExTax', 'سعر الوحدة يجب أن يكون أكبر من صفر'));
    }
    if (line.discount < JoAmount.zero || line.discount > line.qty * line.unitPriceExTax) {
      issues.add(JoIssue('line_discount', '$path.discount', 'الخصم يجب ألا يكون سالباً أو أكبر من قيمة السطر'));
    }
    _validateTax(invoice, line, path, issues);
  }
}

void _validateTax(JoInvoiceModel invoice, JoLine line, String path, List<JoIssue> issues) {
  if (!kJoGatewayTaxRates.any((rate) => JoAmount.parse(rate.toString()) == line.ratePct)) {
    issues.add(JoIssue('tax_rate', '$path.ratePct', 'نسبة الضريبة غير معتمدة'));
  }
  if (invoice.isTaxable && ((line.category == JoTaxCategory.s && line.ratePct.isZero) ||
      (line.category != JoTaxCategory.s && !line.ratePct.isZero))) {
    issues.add(JoIssue('tax_category_rate', '$path.category', 'فئة الضريبة لا تطابق النسبة'));
  }
  if (invoice.kind != JoInvoiceKind.local &&
      (line.category != JoTaxCategory.o || !line.ratePct.isZero)) {
    issues.add(JoIssue('nonlocal_tax', '$path.category', 'الفاتورة غير المحلية تتطلب فئة O ونسبة صفر'));
  }
}
