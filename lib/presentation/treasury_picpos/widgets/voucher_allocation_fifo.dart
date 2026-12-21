import '../../../core/utils/financial_utils.dart';
import '../screens/voucher_form_picpos.dart' show VoucherInvoiceOption;
import '../screens/voucher_allocation_guard.dart' show VoucherAllocationGuardRow;

typedef VoucherFifoAllocation = ({
  List<VoucherAllocationGuardRow> rows,
  double unallocated,
});

VoucherFifoAllocation allocateVoucherFifo(
    List<VoucherInvoiceOption> invoices, double amount) {
  final ordered = invoices.where((invoice) =>
      (invoice.invoiceType == 'sales' || invoice.invoiceType == 'purchase') &&
      invoice.total > invoice.paid).toList()
    ..sort((left, right) {
      final dateOrder = left.date.compareTo(right.date);
      return dateOrder != 0 ? dateOrder : left.id.compareTo(right.id);
    });
  var remaining = FinancialUtils.toMinorUnits(amount);
  if (remaining < 0) remaining = 0;
  final rows = <VoucherAllocationGuardRow>[];
  for (final invoice in ordered) {
    final due = FinancialUtils.toMinorUnits(invoice.total - invoice.paid);
    final allocated = remaining < due ? remaining : due;
    if (allocated <= 0) continue;
    rows.add((invoiceType: invoice.invoiceType, invoiceId: invoice.id,
        amount: FinancialUtils.fromMinorUnits(allocated)));
    remaining -= allocated;
  }
  return (rows: rows, unallocated: FinancialUtils.fromMinorUnits(remaining));
}
