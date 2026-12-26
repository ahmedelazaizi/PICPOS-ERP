part of 'purchases_report_screen.dart';

extension _PurchasesReportScreenSectionsX on _PurchasesReportScreenState {
  Future<void> _printReport() async {
    if (_analytics == null || _filteredInvoices.isEmpty) {
      AppToast.show(context, tr('لا توجد بيانات للطباعة'), type: ToastType.error);
      return;
    }

    try {
      await InvoiceGenerator.printPurchasesReport(
        invoices: _filteredInvoices,
        openRemaining: _openRemaining,
        totalPurchases: _analytics!.totalPurchases,
        invoiceCount: _filteredInvoices.length,
        fromDate: _dateRange.start,
        toDate: _dateRange.end,
        printedBy: ref.read(authProvider).user?.displayName,
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('خطأ في الطباعة: {e}', {'e': e}), type: ToastType.error);
      }
    }
  }
}
