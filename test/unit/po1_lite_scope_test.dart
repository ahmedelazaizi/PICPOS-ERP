// PO-1 (owner decision 27-12): «أمر الشراء» is part of the PicPos «لايت»
// edition — it and nothing else. UralCash's frozen `lite` list is untouched.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';

void main() {
  test('PicPos lite gains purchase orders and nothing else', () {
    expect(ScreenRegistry.litePicpos.toSet(), {
      ...ScreenRegistry.lite,
      ScreenId.scalePlu,
      ScreenId.offers,
      ScreenId.purchaseOrders,
    });
    final shown = ScreenRegistry.forProfile(BusinessProfile.lite);
    expect(shown.where((s) => s == ScreenId.purchaseOrders), hasLength(1));
    // Still deferred or outside lite.
    for (final out in const [
      ScreenId.salesOrders,
      ScreenId.importPurchases,
      ScreenId.landedCost,
      ScreenId.stockRequisitions,
      ScreenId.chartOfAccounts,
    ]) {
      expect(shown, isNot(contains(out)), reason: '$out');
    }
  });

  test('the frozen UralCash lite list does not carry it', () {
    expect(ScreenRegistry.lite, isNot(contains(ScreenId.purchaseOrders)));
  });
}
