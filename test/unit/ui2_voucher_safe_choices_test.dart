import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/treasury_picpos/voucher_safe_choices.dart';

void main() {
  const safes = [
    (id: 1, type: 'cash'),
    (id: 2, type: 'bank'),
    (id: 3, type: 'click'),
  ];
  test('cash, bank, cheque and empty safe choices', () {
    List<int> ids(String method, List<({int id, String type})> available) =>
        voucherSafesForMethod(method, available, (s) => s.type)
            .map((s) => s.id).toList();
    expect(ids('cash', safes), [1]);
    expect(ids('bank', safes), [2, 3]);
    expect(ids('check', safes), [1, 2, 3]);
    expect(ids('cash', safes.sublist(1)), isEmpty);
    expect(ids('bank', safes.take(1).toList()), isEmpty);
  });
}
