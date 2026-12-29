// فصلُ سلّة الطاولة عن سلّة البيع السريع: المزوّدُ واحدٌ للشاشتين، فتُحفَظ سلّةُ
// البيع السريع عند دخول طلب الطاولة وتعود كما كانت عند الخروج منه بأيّ طريق.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cart_controller.dart';

class TableCartScope extends Notifier<int> {
  CartState? _till;

  /// عددُ شاشات الطلب المركّبة: شاشةٌ تُغلق بحركةٍ بينما فُتحت أخرى.
  @override
  int build() => 0;

  int _open = 0;

  void enter() {
    if (_open++ == 0) _till = ref.read(cartControllerProvider);
  }

  /// سلّةٌ جديدةٌ للطاولة: لا أصنافَ من البيع السريع ولا عميلَه ولا خصمَه.
  void startEmpty() {
    final cart = ref.read(cartControllerProvider.notifier);
    cart.state = CartState(
      taxEnabled: cart.state.taxEnabled,
      taxRate: cart.state.taxRate,
      pricesIncludeTax: cart.state.pricesIncludeTax,
      isTable: true,
    );
  }

  void leave() {
    // أُغلق نطاقُ المزوّدات مع الشاشة نفسِها: لا سلّةَ تُعاد.
    if (!ref.mounted) return;
    if (_open == 0 || --_open > 0) return;
    final cart = ref.read(cartControllerProvider.notifier)..clearCart();
    final till = _till;
    _till = null;
    if (till != null) {
      cart.state =
          till.copyWith(pricesIncludeTax: cart.state.pricesIncludeTax);
    }
  }
}

final tableCartScopeProvider =
    NotifierProvider<TableCartScope, int>(TableCartScope.new);
