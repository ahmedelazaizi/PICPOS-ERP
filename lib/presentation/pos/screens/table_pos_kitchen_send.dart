part of 'pos_table_service_screen.dart';

/// إرسالُ الطاولة إلى المطبخ — **الجديدُ وحدَه**.
///
/// كان `_sendToKitchen` يرسل كلَّ بنود السلّة (وهي نسخةٌ كاملةٌ من الطلب)
/// ويطبعها، ثم يُضيف كمّيّاتها إلى البنود القائمة فتتضاعف. الآن يُقارَن ما
/// على السلّة بما أُرسل فعلاً (`TableKitchenDispatch`): تُطبع الأصنافُ الجديدةُ
/// وزياداتُ الكمّيّات («زيادة»)، وما نقص أو حُذف بعد إرساله يُطبع تذكرةَ
/// إلغاء. وإعادةُ طباعة الطلب كاملاً فعلٌ يدويٌّ صريحٌ في نافذة الطلب.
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
          note: i.note,
        ),
    ];

mixin _TablePosKitchenMixin on ConsumerState<TablePosScreen> {
  /// صنفٌ وصل المطبخَ ثم حُذف، ولم تصله تذكرةُ إلغائه.
  bool get _awaitsCorrection;

  bool _sendingFromBranch = false;

  /// الفرعي لا ينشئ تذاكرَ ولا يطبع: أمرٌ واحدٌ ينفّذه الرئيسي كلَّه.
  Future<void> _sendFromBranch() async {
    if (_sendingFromBranch) return;
    final orderId = ref.read(posControllerProvider).orderId;
    if (orderId == null) {
      AppToast.show(context, tr('لا يوجد طلب مفتوح لهذه الطاولة'),
          type: ToastType.warning);
      return;
    }
    final cartState = ref.read(cartControllerProvider);
    final user = ref.read(authProvider).user;
    final userId = user?.id ?? 0;
    final userName = user?.displayName ?? tr('مجهول');
    final dispatch = ref.read(tableKitchenDispatchProvider);
    _sendingFromBranch = true;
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
        AppToast.show(context, tr('لا توجد أصناف جديدة للإرسال إلى المطبخ'),
            type: ToastType.info);
        return;
      }
      ref.read(cartControllerProvider.notifier).clearCart();
      if (result.allPrinted) {
        AppToast.show(context, tr('✅ تم إرسال الطلب للمطبخ'),
            type: ToastType.success);
      } else {
        await showUnprintedTickets(
          context,
          failed: [
            for (final t in result.tickets)
              if (!t.printed) t,
          ],
          reprint: (gid) =>
              dispatch.reprint(gid, userId: userId, userName: userName),
        );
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
      _sendingFromBranch = false;
    }
  }

  Future<void> _sendToKitchen() async {
    final cartState = ref.read(cartControllerProvider);
    if (cartState.items.isEmpty && !_awaitsCorrection) return;
    if (BranchTableGateway.isBranch) return _sendFromBranch();

    try {
      final kitchenRepo = ref.read(kitchenRepositoryProvider);
      final restaurantRepo = ref.read(restaurantRepositoryProvider);
      final productRepo = ref.read(productRepositoryProvider);
      final dispatch = ref.read(tableKitchenDispatchProvider);
      final orderId = ref.read(posControllerProvider).orderId;
      final user = ref.read(authProvider).user;
      final lines = _kitchenCartLinesOf(ref);

      final plan = orderId == null
          ? KitchenPlan.compute(cart: lines, sent: const {})
          : await dispatch.plan(orderId, lines);

      if (plan.isEmpty) {
        // لا جديدَ يُطبع، لكن قد تكون السلّةُ تغيّرت في ما لا يمسّ المطبخ
        // (سعرٌ مثلاً) — يُحفظ كما هو.
        if (orderId != null) await dispatch.syncOrderToCart(orderId, lines);
        if (mounted) {
          AppToast.show(context, tr('لا توجد أصناف جديدة للإرسال إلى المطبخ'),
              type: ToastType.info);
        }
        return;
      }

      final categoryMap = <int, String>{};
      final cats = ref.read(visibleCategoriesProvider).value;
      if (cats != null) {
        for (final c in cats) {
          categoryMap[c.id] = c.name;
        }
      }
      final now = DateTime.now();
      final slipStamp =
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      var slipNo = 0;

      Future<void> dispatchGroup(
        List<KitchenDelta> deltas, {
        required bool cancel,
      }) async {
        final byCategory = <int?, List<KitchenDelta>>{};
        final names = <int, String>{};
        for (final d in deltas) {
          final product = await productRepo.getProductById(d.productId);
          names[d.productId] =
              d.productName.isNotEmpty ? d.productName : (product?.name ?? '');
          (byCategory[product?.categoryId] ??= []).add(d);
        }
        for (final entry in byCategory.entries) {
          final categoryId = entry.key;
          String station = 'kitchen';
          if (categoryId != null) {
            try {
              station = await kitchenRepo.getStationForCategory(categoryId);
            } catch (_) {}
          }
          final baseNumber = await kitchenRepo.generateWorkOrderNumber();
          final orderNumber =
              cancel ? '$kKitchenCancelPrefix$baseNumber' : baseNumber;
          String label(KitchenDelta d) => cancel
              ? tr('إلغاء')
              : d.isIncrease
                  ? tr('زيادة')
                  : '';
          String? noteOf(KitchenDelta d) {
            final parts = [
              if (label(d).isNotEmpty) label(d),
              if (d.note != null && d.note!.isNotEmpty) d.note!,
            ];
            return parts.isEmpty ? null : parts.join(' — ');
          }

          await kitchenRepo.createWorkOrder(
            orderNumber: orderNumber,
            items: [
              for (final d in entry.value)
                WorkOrderItemData(
                  productId: d.productId,
                  productName: names[d.productId]!,
                  quantity: d.quantity,
                  notes: noteOf(d),
                ),
            ],
            station: station,
            tableOrderId: orderId,
            customerName: widget.tableName,
            notes: cancel ? tr('إلغاء') : null,
            createdBy: user?.id,
          );

          try {
            await InvoiceGenerator.printWorkOrderReceipt(
              orderNumber: 'WO$slipStamp-${++slipNo}',
              date: now,
              categoryName: cancel
                  ? tr('إلغاء — {p0}', {
                      'p0': categoryId != null
                          ? (categoryMap[categoryId] ?? tr('غير مصنف'))
                          : tr('غير مصنف'),
                    })
                  : (categoryId != null
                      ? (categoryMap[categoryId] ?? tr('غير مصنف'))
                      : tr('غير مصنف')),
              items: [
                for (final d in entry.value)
                  InvoiceItem(
                    name: label(d).isEmpty
                        ? names[d.productId]!
                        : '${names[d.productId]} (${label(d)})',
                    quantity: d.quantity,
                    price: 0,
                    total: 0,
                    note: d.note,
                  ),
              ],
              orderType: cartState.orderType,
              orderNotes: cartState.orderNote,
              customerName: widget.tableName,
              db: ref.read(databaseProvider),
            );
          } catch (e) {
            AppLogger.instance.warning('Failed to print work order: $e');
          }
        }
      }

      await dispatchGroup(plan.toSend, cancel: false);
      await dispatchGroup(plan.toCancel, cancel: true);

      if (orderId != null) {
        await dispatch.syncOrderToCart(orderId, lines);
        await restaurantRepo.updateTableStatus(widget.tableId, 'occupied');
      }

      ref.read(cartControllerProvider.notifier).clearCart();

      try {
        await ref.read(activityLogRepositoryProvider).logActivity(
              userId: user?.id,
              userName: user?.displayName ?? tr('مجهول'),
              action: 'send_to_kitchen',
              entityType: 'table_order',
              entityId: widget.tableId,
              description: tr('إرسال طلب للمطبخ: {p0} ({p1} أصناف)',
                  {'p0': widget.tableName, 'p1': plan.toSend.length}),
            );
      } catch (_) {}

      if (mounted) {
        AppToast.show(context, tr('✅ تم إرسال الطلب للمطبخ'),
            type: ToastType.success);
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('فشل الإرسال: {e}', {'e': e}),
            type: ToastType.error);
      }
    }
  }
}
