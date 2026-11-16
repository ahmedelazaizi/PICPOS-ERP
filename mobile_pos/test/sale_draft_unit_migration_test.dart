// DEFECT-076: restoring old phone drafts must not revive line-total factors.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_pos/store/sale_cart_draft.dart';

void main() {
  for (final factor in [1.0, 12.0]) {
    test('DEFECT-076 v1 factor=$factor migrates once across save and reload', () async {
      final holds = PosHoldsStore.memory();
      final draft = SaleCartDraft(holds);
      const key = 'old-phone-cart';
      await holds.store.setKv(key, jsonEncode({'v': 1, 'lines': [
        {'productId': 11, 'quantity': 5, 'quantityInBase': factor * 5, 'unitPrice': 10 * factor},
      ]}));
      final restored = await draft.load(key);
      expect(restored.single['quantity'], 5);
      expect(restored.single['quantityInBase'], factor);
      await draft.save(key, restored);
      final reopened = await SaleCartDraft(holds).load(key);
      expect(reopened.single['quantityInBase'], factor);
      expect(reopened.single['quantity'], 5);
    });
  }
  test('DEFECT-076 old draft without a base quantity restores base-unit factor', () async {
    final holds = PosHoldsStore.memory();
    await holds.store.setKv('old', jsonEncode({'v': 1, 'lines': [
      {'productId': 11, 'quantity': 5, 'unitPrice': 10},
    ]}));
    expect((await SaleCartDraft(holds).load('old')).single['quantityInBase'], 1);
  });
}
