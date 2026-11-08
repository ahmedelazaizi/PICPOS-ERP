import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/shift_closing_snapshot.dart';

void main() {
  test('v1 snapshot round-trips the complete server report shape', () {
    final snapshot = ShiftClosingSnapshot(
      invoiceCount: 3,
      totalSales: 42,
      systemCash: 30,
      systemCard: 10,
      systemClick: 2,
      actualCash: 29,
      actualCard: 0,
      actualClick: 0,
      cashVariance: -1,
      cardVariance: 0,
      clickVariance: 0,
      totalVariance: -1,
      totalExpenses: 0,
      cashRefunds: 0,
      cashIncome: 0,
      creditSales: 0,
      creditSalesCount: 0,
      openingBalance: 5,
      employeeName: 'Cashier',
      companyName: 'PICPOS',
      closedAt: DateTime.utc(2026, 1, 2),
    );

    final encoded = snapshot.encode();
    final decoded = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
    expect(decoded['v'], 1);
    expect(
      ShiftClosingSnapshot.tryDecode(encoded)?.toJson(),
      snapshot.toJson(),
    );
    expect(ShiftClosingSnapshot.tryDecode('{broken'), isNull);
  });
}
