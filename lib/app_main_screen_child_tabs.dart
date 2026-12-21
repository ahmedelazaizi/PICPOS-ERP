part of 'app_main_screen.dart';

extension _MainScreenChildTabs on _MainScreenState {
  int? _listChildParentFor(int index) => switch (AppScreen.fromValue(index)) {
    AppScreen.salesInvoiceCreate => AppScreen.salesInvoices.value,
    AppScreen.purchaseInvoiceCreate => AppScreen.purchases.value,
    _ => null,
  };

  void _returnFromChild(int screenIndex) {
    if (_tabs.parentOf(screenIndex) == null) return;
    unawaited(_closeTab(screenIndex));
  }
}
