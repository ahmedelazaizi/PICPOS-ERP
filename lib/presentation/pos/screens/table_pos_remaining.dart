part of 'pos_table_service_screen.dart';

// تحصيلُ ما بقي على طلبٍ دُفع منه جزء: ما يُعرَض قبل الدفع، وما تُملأ به السلّة.

mixin _TablePosRemainingMixin
    on ConsumerState<TablePosScreen>, _TablePosOperationsMixin {
  /// يعرض المدفوعَ والمتبقّي، ويعيد ما لم تصدر به فاتورةٌ من أسطر الطلب
  /// (`معرّفُ السطر → الكمية`). `null` = تراجَع الكاشيرُ أو رُفض التحصيل.
  @override
  Future<Map<int, double>?> _askRemaining(TableOrder order) async {
    final session = ref.read(tableSessionServiceProvider);
    final double total, due;
    final Map<int, double> unbilled;
    try {
      total = await session.effectiveTotal(order.id);
      due = await session.amountDue(order.id);
      if (due <= 0) {
        if (mounted) {
          AppToast.show(context, tr('حساب الطاولة مدفوع بالكامل'),
              type: ToastType.warning);
        }
        return null;
      }
      // فاتورةُ دفعةٍ من جهازٍ آخر: أسطرُها لا تأتي مع الطاولات.
      if (BranchTableGateway.isBranch) await TableReplicaSync.pullBilledLines();
      unbilled = await unbilledTableQuantities(
          ref.read(databaseProvider), session, order.id);
    } on TableTransitionException catch (e) {
      if (mounted) await showTableHostMessage(context, e.message);
      return null;
    }
    if (!mounted) return null;

    Widget line(String key, String label, double amount) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label),
              Text(amount.toStringAsFixed(AppConstants.decimalPlaces),
                  key: Key('table_remaining_$key'),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        );

    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('تحصيل المتبقي')),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                line('total', tr('الإجمالي'), total),
                line('paid', tr('المدفوع سابقاً'), order.paidAmount),
                line('due', tr('المتبقي'), due),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('table_remaining_cancel'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('إلغاء')),
            ),
            ElevatedButton(
              key: const Key('table_remaining_confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('تحصيل المتبقي')),
            ),
          ],
        ),
      ),
    );
    return sure == true ? unbilled : null;
  }
}
