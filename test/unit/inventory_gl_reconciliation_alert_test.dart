// ═══════════════════════════════════════════════════════════════════════════
// م-2 alert layer (Spec 153) — the pure decision behind
// ReconciliationService.scheduleInventoryGlReconciliationCheck(): given an
// InventoryGlReconciliation (or null), decide skipped / OK / ALERT and build the
// operator-facing message. Mirrors scheduleArReconciliationCheck, but the
// decision lives in a pure factory so it is unit-testable without a live service.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/reconciliation_service.dart';

InventoryGlReconciliation _recon({
  required double delta,
  int movementVsGlDeltaMinor = 0,
  List<String> unmeasurable = const [],
}) {
  return InventoryGlReconciliation(
    glBalance: 1000,
    reportValue: 1000 + delta,
    perpetualBalancesAtCostPrice: 0,
    perpetualBalancesAtAvgCost: 0,
    delta: delta,
    costBasisDivergence: 0,
    stockVsLedgerDivergence: 0,
    zeroCostItemCount: 0,
    zeroCostStockQty: 0,
    movementVsGlDeltaMinor: movementVsGlDeltaMinor,
    unmeasurableMovementTypes: unmeasurable,
    inventoryAccountCode: '1136',
    inventoryAccountName: 'مخزون',
  );
}

void main() {
  group('InventoryGlReconciliationCheckResult.evaluate', () {
    test('null reconciliation → skipped, no alert', () {
      final r = InventoryGlReconciliationCheckResult.evaluate(null);
      expect(r.reconciliation, isNull);
      expect(r.alertLogged, isFalse);
      expect(r.isBalanced, isTrue);
      expect(r.message.toLowerCase(), contains('skip'));
    });

    test('balanced (delta == 0 exactly) → OK, no alert', () {
      final r =
          InventoryGlReconciliationCheckResult.evaluate(_recon(delta: 0));
      expect(r.alertLogged, isFalse);
      expect(r.isBalanced, isTrue);
      expect(r.message, contains('OK'));
    });

    test('DEFECT-216: delta 0.005 (5 minor units) is NOT balanced → alert', () {
      // Before B-4 this was «balanced» via the 0.01 tolerance (the blindness).
      final r =
          InventoryGlReconciliationCheckResult.evaluate(_recon(delta: 0.005));
      expect(r.isBalanced, isFalse);
      expect(r.alertLogged, isTrue);
      expect(r.message, contains('ALERT'));
    });

    test('DEFECT-182: movement-book gap or unmeasurable type → alert', () {
      final r = InventoryGlReconciliationCheckResult.evaluate(
          _recon(delta: 0, movementVsGlDeltaMinor: -400000));
      expect(r.isBalanced, isFalse);
      expect(r.message, contains('movementVsGlMinor=-400000'));
      final u = InventoryGlReconciliationCheckResult.evaluate(
          _recon(delta: 0, unmeasurable: const ['legacy_sale']));
      expect(u.isBalanced, isFalse);
      expect(u.message, contains('legacy_sale'));
    });

    test('drift (|delta| >= 0.01) → alert, delta surfaced in message', () {
      final r =
          InventoryGlReconciliationCheckResult.evaluate(_recon(delta: 5.0));
      expect(r.alertLogged, isTrue);
      expect(r.isBalanced, isFalse);
      expect(r.message, contains('ALERT'));
      expect(r.message, contains('5.0'));
    });

    test('boundary: delta exactly 0.01 is NOT balanced → alert', () {
      // isBalanced is exact (0 minor units): 0.01 = 10 minor units trips the alert.
      final r =
          InventoryGlReconciliationCheckResult.evaluate(_recon(delta: 0.01));
      expect(r.isBalanced, isFalse);
      expect(r.alertLogged, isTrue);
    });
  });
}
