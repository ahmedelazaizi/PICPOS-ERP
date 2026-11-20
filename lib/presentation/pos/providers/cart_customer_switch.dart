// S4.4 — اختيارُ عميلٍ في البيع السريع.
//
// الاسمُ/الهاتفُ الحرّان هويةُ «عميلٍ نقديّ» لا تلحق بفاتورة عميلٍ مسجَّل (وإلّا
// حُفظا عليها وطُبع الاسمُ الحرّ على تذكرة المطبخ بدل اسم المسجَّل). يُمسحان عند
// اختيار عميلٍ **مختلف**؛ والعودةُ إلى «بلا عميل» (id == null) أو إعادةُ اختيار
// العميل نفسه تُبقيهما. ملاحظةُ الطلب لا تُمسّ (ليست هويةَ عميل).
import 'cart_controller.dart';

CartState cartWithCustomer(CartState s, int? id, String? name) {
  var next = s.copyWith(
      selectedCustomerId: id,
      selectedCustomerName: name,
      // النقاطُ مرتبطةٌ بعميلٍ بعينه: تغييرُه يُلغي الاستبدال المختار.
      loyaltyRedeemValue: id == s.selectedCustomerId ? null : 0);
  if (id != null && id != s.selectedCustomerId) {
    next = next.copyWith(adhocCustomerName: null, adhocCustomerPhone: null);
  }
  return next;
}
