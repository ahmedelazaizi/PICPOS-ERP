part of 'e_invoice_dashboard_screen.dart';

extension _EInvoiceDashboardScreenSectionsX on _EInvoiceDashboardScreenState {
  Future<void> _bulkGenerateCodes() async {
    final repo = ref.read(eInvoiceRepositoryProvider);

    final count = await repo.bulkGenerateEgsCodes();

    if (!mounted) return;
    AppToast.show(context, tr('تم توليد أكواد لـ {count} منتج ✅', {'count': count}));
  }
}
