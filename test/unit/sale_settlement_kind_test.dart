// N2 / DEFECT-021 — ONE cash-vs-credit rule shared by creation, repair, edit.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/sale_settlement_kind.dart';

void main() {
  SaleSettlementKind k(double paid, double total,
          {double rounding = 0, String? method}) =>
      classifySettlement(
          paid: paid, total: total, roundingAdjustment: rounding, paymentMethod: method);

  test('cash: fully paid', () => expect(k(100, 100), SaleSettlementKind.cash));

  test('credit: nothing paid, an amount remains', () {
    expect(k(0, 100), SaleSettlementKind.credit);
    expect(k(0, 100, method: 'credit'), SaleSettlementKind.credit);
  });

  test('mixed: part paid, rest on account', () {
    expect(k(40, 100), SaleSettlementKind.mixed);
    expect(k(40, 100, method: 'card'), SaleSettlementKind.mixed);
  });

  test('explicit credit method with a part payment stays credit (old rule kept)', () {
    expect(k(40, 100, method: 'credit'), SaleSettlementKind.credit);
  });

  test('overpay / change given ⇒ cash', () {
    expect(k(150, 100), SaleSettlementKind.cash);
    expect(k(100.004, 100), SaleSettlementKind.cash);
  });

  test('zero total ⇒ cash, whatever the method (nothing is owed)', () {
    expect(k(0, 0), SaleSettlementKind.cash);
    expect(k(0, 0, method: 'credit'), SaleSettlementKind.cash);
  });

  test('rounding dust is not a debt', () {
    // collected 99, total 99.30, rounding adjustment 0.30 ⇒ remaining 0
    expect(k(99, 99.30, rounding: 0.30), SaleSettlementKind.cash);
    // dust below one cent
    expect(k(99.995, 100), SaleSettlementKind.cash);
    // without the recorded adjustment the same numbers read as mixed
    expect(k(99, 99.30), SaleSettlementKind.mixed);
  });

  test('credit helper', () {
    expect(usesCreditPosting(SaleSettlementKind.credit), isTrue);
    expect(usesCreditPosting(SaleSettlementKind.cash), isFalse);
    expect(usesCreditPosting(SaleSettlementKind.mixed), isFalse);
  });
}
