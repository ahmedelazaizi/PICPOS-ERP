// التراجعُ عن حذف سطر — خارج cart_controller.dart (سقف الحجم).
part of 'cart_controller.dart';

mixin _CartUndo on Notifier<CartState> {
  void _tryAutoApplyOffers();
  void _logAction(
      String action, int entityId, String description, double amount);

  /// الموضعُ الذي حُذف منه كلُّ سطر، مفتاحُه السطرُ **بعينه**.
  final _removedFrom = Expando<int>();

  /// مكوّناتُ الوجبة المحذوفة، مفتاحُها سطرُها.
  final _removedPortions = Expando<List<CartItemEntity>>();

  /// «التراجع عن حذف سطر»: يعيد آخرَ سطرٍ محذوفٍ إلى موضعه ويعيد ذلك الموضع،
  /// أو `null` إن لم يبقَ ما يُستعاد (بعد الحفظ أو التعليق أو مسح الكلّ).
  int? restoreLastRemoved() {
    if (state.deletedItems.isEmpty) return null;
    final item = state.deletedItems.last;
    final index = _removedFrom[item] ?? state.items.length;
    final at = index.clamp(0, state.items.length);
    return restoreLine(at, item) ? at : null;
  }

  /// يعيد [item] إلى الموضع [index] كما حُذف (سعرُه وخصمُه ووحدتُه).
  ///
  /// لا يقبل إلّا سطراً ما زال في [CartState.deletedItems] **بعينه**، ويُخرجه
  /// منها: فلا يتكرّر السطرُ بضغطتين، ولا يعود بعد مسح السلّة. ويرجع `false`
  /// إن لم يُعِد شيئاً.
  bool restoreLine(int index, CartItemEntity item) {
    final at = state.deletedItems.indexWhere((d) => identical(d, item));
    if (at < 0) return false;
    state = state.copyWith(
      items: [...state.items]..insertAll(index.clamp(0, state.items.length),
          [item, ...?_removedPortions[item]]),
      deletedItems: [...state.deletedItems]..removeAt(at),
    );
    _tryAutoApplyOffers();
    _logAction(
      'cart_add',
      item.productId,
      tr('استعادة سطر محذوف: {p0} × {p1}',
          {'p0': item.productName, 'p1': item.quantity}),
      item.combo == null ? item.total : item.shownNet,
    );
    return true;
  }
}
