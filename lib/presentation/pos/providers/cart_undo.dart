// التراجعُ عن حذف سطر — خارج cart_controller.dart (سقف الحجم).
part of 'cart_controller.dart';

mixin _CartUndo on Notifier<CartState> {
  void _tryAutoApplyOffers();

  /// يعيد [item] إلى الموضع [index] كما حُذف (سعرُه وخصمُه ووحدتُه).
  ///
  /// لا يقبل إلّا سطراً ما زال في [CartState.deletedItems] **بعينه**، ويُخرجه
  /// منها: فلا يتكرّر السطرُ بضغطتين، ولا يعود بعد مسح السلّة. ويرجع `false`
  /// إن لم يُعِد شيئاً.
  bool restoreLine(int index, CartItemEntity item) {
    final at = state.deletedItems.indexWhere((d) => identical(d, item));
    if (at < 0) return false;
    state = state.copyWith(
      items: [...state.items]..insert(index.clamp(0, state.items.length), item),
      deletedItems: [...state.deletedItems]..removeAt(at),
    );
    _tryAutoApplyOffers();
    return true;
  }
}
