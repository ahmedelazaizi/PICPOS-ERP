// قواعدُ العرض المشتركة بين شاشة العروض وسلّة البيع: حالتُه الآن، وصحّةُ
// مدخلاته قبل الحفظ.
import '../../core/i18n/tr.dart';
import '../../core/utils/number_utils.dart';
import '../../data/database/database.dart';

enum OfferStatus {
  live,
  inactive,
  notStarted,
  expired,
  exhausted,
  outsideHours,
}

/// حالةُ [offer] عند [now]. تاريخُ النهاية شاملٌ ليومه كلِّه (كاستعلام
/// `getActiveOffers`)، و[withinTimeWindow] يأتي من
/// `isOfferWithinTimeWindow` في المستودع.
OfferStatus offerStatus(
  Offer offer, {
  required DateTime now,
  required bool withinTimeWindow,
  bool ignoreUsageLimit = false,
}) {
  if (!offer.isActive) return OfferStatus.inactive;
  final today = DateTime(now.year, now.month, now.day);
  final end = offer.endDate;
  if (end != null && end.isBefore(today)) return OfferStatus.expired;
  final start = offer.startDate;
  if (start != null && start.isAfter(now)) return OfferStatus.notStarted;
  final maxUses = offer.maxUses;
  if (!ignoreUsageLimit && maxUses != null && offer.currentUses >= maxUses) {
    return OfferStatus.exhausted;
  }
  return withinTimeWindow ? OfferStatus.live : OfferStatus.outsideHours;
}

/// نافذةُ ساعات العرض عند [at].
bool isOfferWithinHours(Offer offer, DateTime at) {
  final from = offer.timeStart;
  final to = offer.timeEnd;
  if (from == null || to == null) return true;
  final time = '${'${at.hour}'.padLeft(2, '0')}:'
      '${'${at.minute}'.padLeft(2, '0')}';
  return time.compareTo(from) >= 0 && time.compareTo(to) <= 0;
}

/// سعرُ الوحدة بعد خصم النسبة أو المبلغ (لا ينزل تحت الصفر).
double offerDiscountedPrice(Offer offer, double price) {
  final value = offer.discountValue ?? 0;
  final discounted = offer.offerType == 'percentage'
      ? price * (1 - value.clamp(0.0, 100.0) / 100)
      : price - value;
  return NumberUtils.roundCurrency(discounted < 0 ? 0 : discounted);
}

/// `H:mm` / `HH:mm` ⇒ `HH:mm` (المقارنةُ في المستودع نصّيّة)، وإلا `null`.
String? normalizeOfferTime(String text) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  return '${'$hour'.padLeft(2, '0')}:${match.group(2)}';
}

/// رسالةُ أوّلِ خطأٍ في مدخلات نموذج العرض، أو `null` إن صلح للحفظ.
///
/// النصوصُ كما كتبها المستخدم: حقلٌ اختياريٌّ مكتوبٌ خطأً يُرفَض ولا يُحفَظ
/// فارغاً بصمت. [items] أصنافُ العرض بكمياتها وأسعار بيعها.
String? offerInputError({
  required String type,
  required String discountText,
  required String buyQtyText,
  required String getQtyText,
  required String minQtyText,
  required String maxUsesText,
  required String timeStartText,
  required String timeEndText,
  required DateTime? startDate,
  required DateTime? endDate,
  required List<({double quantity, double salePrice})> items,
}) {
  if (items.isEmpty) return tr('يرجى إضافة أصناف للعرض');
  if (items.any((i) => i.quantity <= 0)) {
    return tr('كمية كل صنف في العرض يجب أن تكون أكبر من صفر');
  }

  final discount = double.tryParse(discountText.trim());
  if (type == 'percentage' &&
      (discount == null || !(discount > 0 && discount <= 100))) {
    return tr('نسبة الخصم يجب أن تكون أكبر من 0 ولا تزيد على 100');
  }
  if (type == 'fixed_discount') {
    if (discount == null || !(discount > 0)) {
      return tr('مبلغ الخصم يجب أن يكون أكبر من صفر');
    }
    if (items.any((i) => discount > i.salePrice)) {
      return tr('مبلغ الخصم أكبر من سعر بيع أحد أصناف العرض');
    }
  }

  bool positiveInt(String text) => (int.tryParse(text.trim()) ?? 0) > 0;
  if (type == 'buy_x_get_y' &&
      (!positiveInt(buyQtyText) || !positiveInt(getQtyText))) {
    return tr('كمية الشراء والكمية المجانية يجب أن تكونا أكبر من صفر');
  }
  for (final optional in [minQtyText, maxUsesText]) {
    if (optional.trim().isNotEmpty && !positiveInt(optional)) {
      return tr('الحد الأدنى للكمية وحد الاستخدام أرقام صحيحة أكبر من صفر');
    }
  }

  if (startDate != null && endDate != null) {
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    if (day(startDate).isAfter(day(endDate))) {
      return tr('تاريخ البداية يجب ألا يكون بعد تاريخ النهاية');
    }
  }

  final from = timeStartText.trim();
  final to = timeEndText.trim();
  if (from.isNotEmpty || to.isNotEmpty) {
    final a = normalizeOfferTime(from);
    final b = normalizeOfferTime(to);
    if (a == null || b == null || a.compareTo(b) >= 0) {
      return tr('وقت العرض: أدخل البداية والنهاية بصيغة HH:mm والبداية قبل النهاية');
    }
  }
  return null;
}
