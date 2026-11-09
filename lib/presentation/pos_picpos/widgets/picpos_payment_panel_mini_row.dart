part of 'picpos_payment_panel.dart';

/// صفُّ الأفعال الثانويّة (فواتير · تعليق · معلقة · الدرج · مصاريف): أيقونةٌ
/// وتسميةٌ صغيرة، وكلُّ واحدٍ خلف إعداد إظهاره في «أزرار نقطة البيع».
class _MiniActionsRow extends ConsumerWidget {
  final double scale;
  final double btnHeight;
  final double btnFont;
  final bool isEmpty;
  final PosReturnMode? returnMode;
  final VoidCallback onPreviousInvoices;
  final VoidCallback onOpenDrawer;
  final VoidCallback onExpense;
  final VoidCallback onHold;
  final VoidCallback onHeldOrders;

  const _MiniActionsRow({
    required this.scale,
    required this.btnHeight,
    required this.btnFont,
    required this.isEmpty,
    required this.returnMode,
    required this.onPreviousInvoices,
    required this.onOpenDrawer,
    required this.onExpense,
    required this.onHold,
    required this.onHeldOrders,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showPreviousInvoices =
        ref.watch(showPreviousInvoicesButtonProvider).value ?? true;
    final showHold = ref.watch(showHoldButtonInPOSProvider).value ?? true;
    final showDrawer = ref.watch(showDrawerButtonInPOSProvider).value ?? true;
    final showExpense = ref.watch(showExpenseButtonInPOSProvider).value ?? true;
    return Row(
      children: [
        for (final (index, mini) in <Widget>[
          if (showPreviousInvoices)
            _MiniAction(
              label: tr('فواتير'),
              icon: PhosphorIconsBold.receipt,
              onTap: onPreviousInvoices,
              height: btnHeight,
              font: btnFont - 1,
            ),
          if (showHold)
            _MiniAction(
              label: tr('تعليق'),
              icon: PhosphorIconsBold.pauseCircle,
              onTap: isEmpty ? null : onHold,
              height: btnHeight,
              font: btnFont - 1,
            ),
          if (showHold)
            _MiniAction(
              label: tr('معلقة'),
              icon: PhosphorIconsBold.listChecks,
              // وضعُ المرتجع (جولةُ إصلاح ٢ — مانعٌ ١): استرجاعُ فاتورةٍ
              // معلَّقة يحذفها من القاعدة فوراً (`hold_order_usecase.
              // executeRetrieve`)، وحفظُ المرتجع بعدها يمحو السلّةَ
              // (`clearCart` في `_processQuickReturnSave`) فيضيع الطلبُ
              // المعلَّق نهائياً بلا بيعٍ ولا رسالة. `_showHeldOrders`
              // نفسُها محروسةٌ أيضاً (خطُّ دفاعٍ ثانٍ)، والتعطيلُ هنا
              // يمنع الكاشيرَ من الدخول أصلاً.
              onTap: returnMode != null ? null : onHeldOrders,
              height: btnHeight,
              font: btnFont - 1,
            ),
          if (showDrawer)
            _MiniAction(
              label: tr('الدرج'),
              icon: PhosphorIconsBold.money,
              onTap: onOpenDrawer,
              height: btnHeight,
              font: btnFont - 1,
            ),
          if (showExpense)
            _MiniAction(
              label: tr('مصاريف'),
              icon: PhosphorIconsBold.coins,
              onTap: onExpense,
              height: btnHeight,
              font: btnFont - 1,
            ),
        ].indexed) ...[
          if (index > 0) SizedBox(width: 4 * scale),
          Expanded(child: mini),
        ],
      ],
    );
  }
}
