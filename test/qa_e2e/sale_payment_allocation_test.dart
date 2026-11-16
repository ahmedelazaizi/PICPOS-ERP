// Regression: receipts select payment accounts, not the invoice paid amount.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/sale_receiving_safe_accounts.dart';

void main() {
  const cash = 1;
  const bank = 2;
  const receivingBank = 3;
  final legacy = [
    JournalLine(accountId: cash, debit: 30),
    JournalLine(accountId: bank, debit: 70),
  ];
  for (final scenario in [
    (name: 'partial bank receipt retains cash and bank shortfall', receipt: 40.0,
      account: bank, cash: 30.0, bank: 30.0),
    (name: 'different receiving bank retains legacy shortfall', receipt: 40.0,
      account: receivingBank, cash: 0.0, bank: 60.0),
    (name: 'sub-cent shortfall remains on the legacy bank leg', receipt: 99.996,
      account: receivingBank, cash: 0.0, bank: 0.004),
    (name: 'stale excess receipt is capped at paid', receipt: 150.0,
      account: receivingBank, cash: 0.0, bank: 0.0),
  ]) {
    test(scenario.name, () {
      final lines = receivingSafeDebitLines([
        {'accountId': scenario.account, 'amount': scenario.receipt, 'safeName': 'Bank'},
      ], paid: 100, fallbackLines: legacy);
      double debitFor(int account) => lines.where((line) => line.accountId == account)
          .fold(0.0, (sum, line) => sum + line.debit);
      expect(lines.fold(0.0, (sum, line) => sum + line.debit), closeTo(100, 1e-9));
      expect(debitFor(cash), closeTo(scenario.cash, 1e-9));
      expect(debitFor(bank), closeTo(scenario.bank +
          (scenario.account == bank ? scenario.receipt : 0), 1e-9));
      expect(debitFor(receivingBank), closeTo(
          scenario.account == receivingBank ? scenario.receipt.clamp(0, 100) : 0, 1e-9));
    });
  }

  test('stale legacy split is normalized to current paid without receipts', () {
    final lines = receivingSafeDebitLines([], paid: 60, fallbackLines: legacy);
    expect(lines.map((line) => line.accountId), [cash, bank]);
    expect(lines[0].debit, closeTo(18, 1e-9));
    expect(lines[1].debit, closeTo(42, 1e-9));
  });
}
