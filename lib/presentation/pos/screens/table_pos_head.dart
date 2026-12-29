part of 'pos_table_service_screen.dart';

// رأسُ الطلب: عددُ الضيوف والعميل يُحفظان على الطلب ساعةَ تغييرهما، فيبقيان بعد
// الرجوع ويراهما كلُّ جهاز.

mixin _TablePosHeadMixin on ConsumerState<TablePosScreen>, _TablePosDraftMixin {
  Future<void> _editGuests(TableSessionSnapshot session, int capacity) async {
    final guests = await showTableGuestsDialog(context,
        guests: session.guestCount, capacity: capacity);
    if (guests == null || guests == session.guestCount || !mounted) return;
    await _writeHead((desk, userId, userName) => desk.setGuestCount(
        orderId: session.orderId,
        guestCount: guests,
        userId: userId,
        userName: userName));
  }

  /// يحفظ عميلَ السلّة على الطلب. ما رُفض تعود السلّةُ إلى عميل الطلب.
  Future<void> _saveCustomer() async {
    final session = _session;
    if (session == null || !mounted) return;
    final cart = ref.read(cartControllerProvider);
    final id = cart.selectedCustomerId;
    final typed = cart.adhocCustomerName?.trim() ?? '';
    final name = id != null || typed.isEmpty ? null : typed;
    final same = id == session.customerId &&
        (id != null || name == session.customerName);
    if (same) return;
    final saved = await _writeHead((desk, userId, userName) => desk.setCustomer(
        orderId: session.orderId,
        customerId: id,
        customerName: name,
        userId: userId,
        userName: userName));
    if (saved || !mounted) return;
    ref.read(cartControllerProvider.notifier)
      ..setCustomer(session.customerId,
          session.customerId == null ? null : session.customerName)
      ..setAdhocCustomer(
          name: session.customerId == null ? session.customerName : null);
  }

  Future<bool> _writeHead(
      Future<void> Function(
              TableSessionMetaService desk, int? userId, String userName)
          write) async {
    final user = ref.read(authProvider).user;
    try {
      await write(ref.read(tableSessionMetaServiceProvider), user?.id,
          user?.displayName ?? tr('مجهول'));
      return true;
    } on TableTransitionException catch (e) {
      if (mounted) await showTableHostMessage(context, e.message);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر حفظ بيانات الجلسة: {e}', {'e': e}),
            type: ToastType.error);
      }
    }
    return false;
  }
}