import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';
import 'package:picpos_erp/domain/models/party_duplicates_report.dart';

PartyNameMatch party(int id, String name, {bool customer = true,
    bool supplier = false}) => PartyNameMatch(id: id, name: name,
    isCustomer: customer, isSupplier: supplier, accountCode: '$id',
    balance: id.toDouble(), phone: null);

void main() {
  test('009: report groups normalized names and lists legacy dual parties', () {
    final report = buildPartyDuplicatesReport([
      party(1, 'أحمد'), party(2, 'احمد', customer: false, supplier: true),
      party(3, 'مزدوج', supplier: true), party(4, 'آخر'),
    ]);
    expect(report.groups, hasLength(1));
    expect(report.groups.single.map((p) => p.id), [1, 2]);
    expect(report.dualParties.map((p) => p.id), [3]);
  });
}
