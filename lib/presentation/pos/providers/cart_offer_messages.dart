// نصوصُ طلب العرض من شاشة البيع: واحدةٌ للزرّ وللباركود.
import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/repositories/offers_repository.dart' show Offer;
import 'cart_controller.dart';

/// سببُ رفض [offer]، أو `null` إن أُضيف.
String? offerRefusalMessage(Offer offer, ApplyOfferOutcome outcome) {
  final name = {'p0': offer.name};
  return switch (outcome) {
    ApplyOfferOutcome.added || ApplyOfferOutcome.alreadyInCart => null,
    ApplyOfferOutcome.inactive => tr('العرض "{p0}" موقوف.', name),
    ApplyOfferOutcome.notStarted => tr('العرض "{p0}" لم يبدأ بعد.', name),
    ApplyOfferOutcome.expired => tr('العرض "{p0}" انتهى.', name),
    ApplyOfferOutcome.outsideHours =>
      tr('العرض "{p0}" خارج ساعات سريانه الآن.', name),
    ApplyOfferOutcome.exhausted =>
      tr('العرض "{p0}" بلغ الحد الأقصى للاستخدام.', name),
    ApplyOfferOutcome.notADiscount => tr(
        'العرض "{p0}" سعره أعلى من مجموع أسعار بيع أصنافه — اترفض عشان ما يرفعش الأسعار. راجع سعر العرض.',
        name),
    ApplyOfferOutcome.noItems =>
      tr('تعذّر تطبيق العرض "{p0}" — تأكد من أصناف العرض.', name),
  };
}

/// «عرض الفطور × 2 = 24.000 …» بعد الإضافة.
String offerAddedMessage(Offer offer, CartState cart) {
  final (:sets, :total) = offerInCart(cart.items, offer);
  if (offer.offerType != 'bundle' || sets == 0) {
    return tr('أضيفت أصناف العرض "{p0}".', {'p0': offer.name});
  }
  return tr('{p0} × {p1} = {p2} {p3}', {
    'p0': offer.name,
    'p1': sets,
    'p2': total.toStringAsFixed(AppConstants.decimalPlaces),
    'p3': AppConstants.currencySymbolEn,
  });
}