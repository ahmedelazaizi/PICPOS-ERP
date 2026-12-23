part of 'app_main_screen.dart';

extension _MainScreenChildTabs on _MainScreenState {
  Future<bool> _closeInvoiceFormForTab(
    int index,
    DirtyScreensRegistry registry,
  ) async {
    if (index != AppScreen.salesInvoiceCreate.value &&
        index != AppScreen.purchaseInvoiceCreate.value) return true;
    final navigator = appShellNestedNavigatorKey.currentState;
    if (navigator?.canPop() != true) return true;
    if (!await registry.confirmCloseScreen(kInvoiceFormDirtyScreenIndex) ||
        !mounted) return false;
    navigator?.popUntil((route) => route.isFirst);
    return true;
  }

  int? _listChildParentFor(int index) => switch (AppScreen.fromValue(index)) {
    AppScreen.salesInvoiceCreate => AppScreen.salesInvoices.value,
    AppScreen.purchaseInvoiceCreate => AppScreen.purchases.value,
    _ => null,
  };

  void _returnFromChild(int screenIndex) {
    if (_tabs.parentOf(screenIndex) == null) return;
    unawaited(_closeTab(screenIndex));
  }

  /// TABS-2 — أُغلق نموذجُ الشاشة الفرعيّة (رجوع · إلغاء · حفظ · أو تنقّلٌ أزاله)
  /// فلا يبقى تابُها يعرض القائمةَ تحت اسمِ «فاتورة …»: تعود القائمةُ نفسُها.
  ///
  /// ⚠️ ولا يُنتزَع التنشيطُ ممّن انتقل: التنقّلُ نفسُه هو ما أغلق النموذج.
  Future<void> _finishChild(int screenIndex) async {
    if (!mounted || !_tabs.contains(screenIndex)) return;
    final destination = _tabs.active == screenIndex ? null : _tabs.active;
    await _closeTab(screenIndex);
    if (destination != null && mounted) _activateScreen(destination);
  }
}
