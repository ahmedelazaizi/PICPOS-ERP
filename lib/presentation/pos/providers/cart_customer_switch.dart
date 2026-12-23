// S4.4 — اختيارُ عميلٍ في البيع السريع.
//
// الاسمُ/الهاتفُ الحرّان هويةُ «عميلٍ نقديّ» لا تلحق بفاتورة عميلٍ مسجَّل (وإلّا
// حُفظا عليها وطُبع الاسمُ الحرّ على تذكرة المطبخ بدل اسم المسجَّل). يُمسحان عند
// اختيار عميلٍ **مختلف**؛ والعودةُ إلى «بلا عميل» (id == null) أو إعادةُ اختيار
// العميل نفسه تُبقيهما. ملاحظةُ الطلب لا تُمسّ (ليست هويةَ عميل).
import '../../../domain/usecases/sales/hold_order_usecase.dart';
import 'cart_controller.dart';

/// طلب التعليق من السلّة الحيّة، بما فيه هوية العميل (المختار والحرّ).
HoldOrderRequest holdRequestFromCart(CartState s, {String? customerName}) =>
    HoldOrderRequest(
      items: s.items,
      subtotal: s.subtotal,
      discountPercent: s.discountPercent,
      discountAmount: s.invoiceDiscountAmount,
      customerId: s.selectedCustomerId,
      customerName: customerName ?? s.selectedCustomerName,
      oneTime: HeldOneTimeCustomer(
        name: s.adhocCustomerName,
        phone: s.adhocCustomerPhone,
        note: s.adhocCustomerNote,
      ),
    );

/// السلّة بعد استرجاع طلبٍ معلّق. حقول الاسم الحرّ تُكتب دائماً (ولو فارغة)
/// فلا يلحق اسمٌ كُتب للسلّة السابقة بالمسترجعة.
CartState cartFromHeldOrder(CartState s, RetrieveHeldOrderResponse r) =>
    s.copyWith(
      items: r.items,
      selectedCustomerId: r.customerId,
      selectedCustomerName: r.customerName,
      adhocCustomerName: r.oneTime.name,
      adhocCustomerPhone: r.oneTime.phone,
      adhocCustomerNote: r.oneTime.note,
      discountPercent: r.discountAmount != null ? 0 : r.discountPercent,
      invoiceDiscountAmount: r.discountAmount,
    );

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
