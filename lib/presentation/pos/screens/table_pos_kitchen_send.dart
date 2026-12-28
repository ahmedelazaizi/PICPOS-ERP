part of 'pos_table_service_screen.dart';

/// إرسالُ الطاولة إلى المطبخ — **الجديدُ وحدَه**.
///
/// أمرٌ واحدٌ على كلّ جهاز ([RemoteTableKitchenDispatch.submitCart]): يطابق
/// الطلبَ بالسلّة وينشئ التذاكرَ في معاملةٍ واحدة، ثم يطبعها على الرئيسي. ما على
/// السلّة يُقارَن بما أُرسل فعلاً: تُطبع السطورُ الجديدةُ وزياداتُ الكمّيّات
/// («زيادة»)، وما نقص أو حُذف بعد إرساله يُطبع تذكرةَ إلغاء. وإعادةُ طباعة الطلب
/// كاملاً فعلٌ يدويٌّ صريحٌ في نافذة الطلب.
List<KitchenCartLine> _kitchenCartLinesOf(WidgetRef ref) => [
      for (final i in ref.read(cartControllerProvider).items)
        KitchenCartLine(
          productId: i.productId,
          productName: i.productName,
          quantity: i.quantity,
          unitPrice: i.effectivePrice,
          // نسبةُ الصنف تُثبَّت على البند ساعةَ الطلب — هي التي تجعل
          // حسابَ الطاولة يطابق حسابَ السلّة عند التحصيل.
          taxRate: i.taxRate,
          note: tableLineNote(i),
        ),
    ];

mixin _TablePosKitchenMixin on ConsumerState<TablePosScreen> {
  /// صنفٌ وصل المطبخَ ثم حُذف، ولم تصله تذكرةُ إلغائه.
  bool get _awaitsCorrection;

  /// ما على الشاشة صار هو المحفوظ على الطلب.
  void _markSaved();

  bool _sending = false;

  Future<void> _sendToKitchen() async {
    final cartState = ref.read(cartControllerProvider);
    if (cartState.items.isEmpty && !_awaitsCorrection) return;
    if (_sending) return;
    final orderId = ref.read(posControllerProvider).orderId;
    if (orderId == null) {
      AppToast.show(context, tr('لا يوجد طلب مفتوح لهذه الطاولة'),
          type: ToastType.warning);
      return;
    }
    final user = ref.read(authProvider).user;
    final userId = user?.id ?? 0;
    final userName = user?.displayName ?? tr('مجهول');
    final dispatch = ref.read(tableKitchenDispatchProvider);
    _sending = true;
    try {
      final result = await dispatch.submitCart(
        orderId: orderId,
        lines: _kitchenCartLinesOf(ref),
        sendToKitchen: true,
        orderType: cartState.orderType,
        orderNote: cartState.orderNote,
        userId: userId,
        userName: userName,
      );
      if (!mounted) return;
      if (result.tickets.isEmpty) {
        // لا جديدَ يُطبع، وما تغيّر في السعر حُفظ.
        _markSaved();
        AppToast.show(context, tr('لا توجد أصناف جديدة للإرسال إلى المطبخ'),
            type: ToastType.info);
        return;
      }
      ref.read(cartControllerProvider.notifier).clearCart();
      final failed = [
        for (final t in result.tickets)
          if (!t.printed) t,
      ];
      if (failed.isEmpty) {
        AppToast.show(context, tr('✅ تم إرسال الطلب للمطبخ'),
            type: ToastType.success);
      } else if (BranchTableGateway.isBranch) {
        await showUnprintedTickets(
          context,
          failed: failed,
          reprint: (gid) =>
              dispatch.reprint(gid, userId: userId, userName: userName),
        );
      } else {
        // محلٌّ بشاشة مطبخٍ بلا طابعة يرسل كلَّ طلبٍ هكذا: تنبيهٌ لا نافذة.
        AppToast.show(
            context,
            tr('وصل الطلب شاشة المطبخ ولم تُطبع تذكرته: {p0}',
                {'p0': failed.first.printError ?? ''}),
            type: ToastType.warning);
      }
      if (mounted) Navigator.pop(context);
    } on TableTransitionException catch (e) {
      if (mounted) await showTableHostMessage(context, e.message);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('فشل الإرسال: {e}', {'e': e}),
            type: ToastType.error);
      }
    } finally {
      _sending = false;
    }
  }
}
