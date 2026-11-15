import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

void main() {
  test('DEFECT-064 device series persists across store reopen and isolates terminals', () async {
    final first = PosHoldsStore.memory();
    expect(await first.allocateInvoiceNumber(branchCode: 'B1', terminalId: 7), 'B1-T7-POS-1');
    final reopened = PosHoldsStore(first.store);
    expect(await reopened.allocateInvoiceNumber(branchCode: 'B1', terminalId: 7), 'B1-T7-POS-2');
    expect(await reopened.allocateInvoiceNumber(branchCode: 'B1', terminalId: 8), 'B1-T8-POS-1');
    expect(await reopened.allocateInvoiceNumber(branchCode: 'B2', terminalId: 7), 'B2-T7-POS-1');
  });
}
