part of 'pos_main_screen.dart';

/// Quotation / hold / reprint / kitchen-print / cash-drawer helpers split out of
/// [_PosMainOperationsMixin] (file-size ratchet). Same library via `part`.
mixin _PosMainPrintMixin on ConsumerState<PosScreenV2> {
  Future<void> _saveAsQuotation() async {
    final success = await ref
        .read(checkoutControllerProvider.notifier)
        .saveAsQuotation();
    if (mounted) {
      if (success) {
        showPosToast(
          context,
          ref,
          tr('تم حفظ عرض السعر بنجاح'),
          type: PosNotificationType.success,
        );
        (this as _PosScreenV2State)._barcodeController.clear();
        (this as _PosScreenV2State)._barcodeFocus.requestFocus();
      } else {
        final err =
            ref.read(checkoutControllerProvider).error ??
            tr('فشل حفظ عرض السعر');
        showPosToast(context, ref, err, type: PosNotificationType.error);
      }
    }
  }

  Future<void> _holdCurrentOrder() async {
    final cartState = ref.read(cartControllerProvider);
    final cartController = ref.read(cartControllerProvider.notifier);
    if (cartState.items.isEmpty) return;

    final customerName = await PosDialogs.showHoldOrderDialog(context);
    if (customerName == null) return;

    final holdNum = await cartController.holdOrder(
      customerName: customerName.isEmpty ? null : customerName,
    );

    if (mounted && holdNum != null) {
      cartController.clearCart();
      showPosToast(
        context,
        ref,
        tr('تم تعليق الفاتورة #{holdNum}{p0}', {
          'holdNum': holdNum,
          'p0': customerName.isNotEmpty ? ' - $customerName' : '',
        }),
        type: PosNotificationType.success,
      );
    }

    // Return focus if dialog was cancelled
    if (mounted) (this as _PosScreenV2State)._barcodeFocus.requestFocus();
  }

  Future<void> _reprintInvoice(int invoiceId) async {
    try {
      await ref.read(posControllerProvider.notifier).printInvoice(invoiceId);
      if (mounted) {
        showPrintDecisionIfAny(context);
        showPosToast(
          context,
          ref,
          tr('تم إعادة الطباعة رقم {invoiceId} بنجاح', {
            'invoiceId': invoiceId,
          }),
          type: PosNotificationType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showPosToast(
          context,
          ref,
          tr('خطأ طباعة الفاتورة: {e}', {'e': e}),
          type: PosNotificationType.error,
        );
      }
    }
  }

  Future<void> _printKitchenOrdersForInvoice(int invoiceId) async {
    if (!await ensurePosWorkOrderPermission(ref, context)) return;
    try {
      await ref
          .read(posControllerProvider.notifier)
          .printKitchenOrders(invoiceId);

      if (mounted) {
        showPosToast(
          context,
          ref,
          tr('تم إرسال الطلب للمطبخ'),
          type: PosNotificationType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showPosToast(
          context,
          ref,
          tr('خطأ طباعة أوامر المطبخ: {e}', {'e': e}),
          type: PosNotificationType.error,
        );
      }
    }
  }

  Future<String?> _getDrawerPrinterName() async {
    try {
      final settingsRepo = ref.read(settingsRepositoryProvider);
      // Read drawer-specific printer first, fallback to receipt printer
      final drawerPrinter = await settingsRepo.getSetting(
        'cash_drawer_printer',
      );
      if (drawerPrinter != null && drawerPrinter.isNotEmpty)
        return drawerPrinter;
      final receiptPrinter = await settingsRepo.getSetting('receipt_printer');
      return receiptPrinter?.isNotEmpty == true ? receiptPrinter : null;
    } catch (_) {
      return null;
    }
  }

  /// Helper to open the cash drawer and fail gracefully with logging
  Future<void> _openCashDrawerQuietly() async {
    if (kIsWeb) return;
    try {
      final printerName = await _getDrawerPrinterName();
      final opened = await CashDrawerService().openDrawer(
        printerName: printerName,
      );
      if (!opened) {
        debugPrint('[Drawer] Pulse returned false');
        if (mounted) {
          showPosToast(
            context,
            ref,
            tr('تعذّر فتح الدرج'),
            type: PosNotificationType.warning,
          );
        }
      }
    } catch (e) {
      debugPrint('[Drawer] Failed to trigger drawer sensor: $e');
      if (mounted) {
        showPosToast(
          context,
          ref,
          tr('تعذّر فتح الدرج'),
          type: PosNotificationType.warning,
        );
      }
      // If we're on Windows and specific setup fails, it might be due to a missing printer
    }
  }
}
