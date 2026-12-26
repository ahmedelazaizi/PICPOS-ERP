// ignore_for_file: library_private_types_in_public_api
// منسوخ أصلاً من screens/widgets/sales_invoices/sales_batch_action_bar.dart
// (حُذف في الموجة 3/B6) — فهذا الملف هو المصدر الآن ويُصلَح هنا مباشرةً.
part of 'sales_invoices_picpos_screen.dart';

class SalesBatchActionBar extends ConsumerStatefulWidget {
  const SalesBatchActionBar({super.key});

  @override
  ConsumerState<SalesBatchActionBar> createState() => _SalesBatchActionBarState();
}

class _SalesBatchActionBarState extends ConsumerState<SalesBatchActionBar> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final selectedInvoices = ref.watch(salesInvoicesControllerProvider.select((s) => s.selectedInvoices));
    if (selectedInvoices.isEmpty) return const SizedBox.shrink();

    final allInvoices = ref.watch(salesInvoicesControllerProvider.select((s) => s.allInvoices));
    // و-2: الحذفُ الجماعيّ معطَّلٌ تحت سياسة القفل (والمنعُ الفعليّ في الـDAO والمضيف).
    final policyLocked = ref.watch(invoiceEditLockedProvider).value ?? true;
    final controller = ref.read(salesInvoicesControllerProvider.notifier);

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(
          24, 12, kAssistantFabClearance, 12),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, -2),
          )
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            tr('تم تحديد {p0} فاتورة مسجلة', {'p0': selectedInvoices.length}),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: FontScale.title),
          ),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  controller.clearSelection();
                },
                icon: const Icon(PhosphorIconsBold.x, color: Colors.white70),
                label:  Text(tr('إلغاء التحديد'), style: const TextStyle(color: Colors.white70)),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                onPressed: () {
                  if (context.mounted) {
                    AppToast.show(context, tr('جاري تطوير طباعة الفواتير المجمعة'), type: ToastType.info);
                  }
                },
                icon: const Icon(PhosphorIconsBold.printer, size: IconScale.action),
                label:  Text(tr('طباعة المحددة')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: (_saving || policyLocked) ? null : () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => Directionality(
                      textDirection: ui.TextDirection.rtl,
                      child: AlertDialog(
                        title:  Row(
                          children: [
                            const Icon(PhosphorIconsBold.warning, color: AppColors.error),
                            const SizedBox(width: 8),
                            Text(tr('تأكيد الحذف المجمع')),
                          ],
                        ),
                        content: Text(tr('هل أنت متأكد من حذف {p0} فاتورة محددة؟', {'p0': selectedInvoices.length})),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child:  Text(tr('إلغاء')),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
                            child:  Text(tr('حذف الجميع')),
                          ),
                        ],
                      ),
                    ),
                  );

                  if (confirm == true) {
                    // 063 (D1-005): dual-approval gate (settings-flag gated;
                    // OFF by default = no dialog, no UX change).
                                        if (!context.mounted) return;
                    final approved = await DualApprovalService.requireApprovalForOp(
                      context,
                      ref,
                      operation: DualApprovalOperation.voidInvoice,
                      details: tr('حذف {p0} فاتورة', {'p0': selectedInvoices.length}),
                    );
                    if (!mounted) return;
                    if (!approved) {
                      if (context.mounted) {
                        AppToast.show(context, tr('الموافقة الثنائية مرفوضة — لم يتم الحذف'), type: ToastType.warning);
                      }
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      // عيب (2): رفضُ فاتورةٍ (لها مرتجع/مستند مرتجع) لا يوقف
                      // الباقي، ويُعرض سببُه العربي لكل فاتورة مرفوضة.
                      final refused = <String>[];
                      var waiting = 0; // sent; the main device has not answered
                      final selectedCount = selectedInvoices.length;
                      for (final invoiceId in selectedInvoices) {
                        final inv = allInvoices.firstWhere((element) => element.id == invoiceId);
                        try {
                          await controller.deleteInvoice(invoiceId, inv.invoiceNumber, inv.total);
                        } on VoidPendingException {
                          waiting++;
                        } catch (e, st) {
                          debugPrint('⚠️ batch delete ${inv.invoiceNumber}: $e\n$st');
                          final msg = e.toString().replaceFirst('Exception: ', '').trim();
                          final arabic = e is Exception && RegExp(r'[\u0600-\u06FF]').hasMatch(msg);
                          final translated = arabic ? tr(msg) : tr('تعذّر الحذف');
                          final reason = arabic && I18nCatalog.activeLocale.languageCode == 'en' && translated == msg
                              ? tr('تعذّر الحذف') : translated;
                          refused.add('${inv.invoiceNumber}: $reason');
                        }
                      }
                      controller.clearSelection();
                      if (!context.mounted) return;
                      final onHold = waiting == 0
                          ? ''
                          : tr('{p0} من الفواتير المحددة بانتظار الجهاز الرئيسي — تبقى قائمة حتى يقبل إلغاءها', {'p0': waiting});
                      if (refused.isEmpty) {
                        AppToast.show(context, waiting == 0 ? tr('تم حذف الفواتير المحددة بنجاح') : onHold,
                            type: waiting == 0 ? ToastType.success : ToastType.warning);
                      } else {
                        final shown = refused.take(3).join('\n');
                        final more = refused.length > 3 ? '\n… +${refused.length - 3}' : '';
                        AppToast.show(context, tr('حُذف {p0} ورُفض حذف {p1} من الفواتير المحددة:\n{p2}', {'p0': selectedCount - refused.length - waiting, 'p1': refused.length, 'p2': '$shown$more'}) + (waiting == 0 ? '' : '\n$onHold'), type: ToastType.error);
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  }
                },
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(PhosphorIconsBold.trash, size: IconScale.action),
                label:  Text(policyLocked ? tr('الحذف مقفل بسياسة الشركة') : tr('حذف المحددة')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          )
        ],
      ),
    );
  }
}
