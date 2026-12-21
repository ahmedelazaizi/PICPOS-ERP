import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/voucher_allocation_fifo.dart';

void main() {
  final oldest = (invoiceType: 'sales', id: 1, number: '1',
      date: DateTime(2026, 1, 1), total: 3.0, paid: 0.0);
  final newest = (invoiceType: 'sales', id: 2, number: '2',
      date: DateTime(2026, 1, 2), total: 4.0, paid: 0.0);

  test('defect 392: oldest invoices receive the receipt first', () {
    final allocation = allocateVoucherFifo([newest, oldest], 5);
    expect(allocation.rows.map((row) => (row.invoiceId, row.amount)).toList(),
        [(1, 3.0), (2, 2.0)]);
    expect(allocation.unallocated, 0);
  });

  test('excess stays unallocated and closed invoices are excluded', () {
    final closed = (invoiceType: 'sales', id: 3, number: '3',
        date: DateTime(2025), total: 2.0, paid: 2.0);
    final allocation = allocateVoucherFifo([closed, oldest, newest], 10);
    expect(allocation.rows.map((row) => row.invoiceId).toList(), [1, 2]);
    expect(allocation.unallocated, 3);
  });

}
