// Permanent permission-audit invariants, driven by tool/permission_audit.dart.
//
// Complements permission_enforcement_coverage_test (every registered code has
// an enforcement reference): this one fails on registration drift, unregistered
// permission literals, and NEW codes that are UI-gated only for a mutating
// action (no API/data/service reference). Regenerate the human report with
//   dart run tool/permission_audit.dart   ->  .agents/permission_audit/report.md
import 'package:flutter_test/flutter_test.dart';

import '../../tool/permission_audit.dart';

/// UI-gated-only mutating codes known at audit time (2026-11-12). The list may
/// only SHRINK: add the server/DAO check and delete the entry. A new code that
/// is UI-only must be justified here in review.
const _uiOnlyBaseline = <String>{
  'pos_restore_held',
  'pos_deleted_items',
  'pos_edit_invoice',
  'pos_customer_add',
  'pos_note_add',
  'pos_quantity_edit',
  'pos_remove_item',
  'pos_clear_cart',
  'pos_quick_pay',
  'pos_payment_cash',
  'pos_payment_card',
  'pos_payment_credit',
  'pos_payment_transfer',
  'pos_payment_multiple',
  'pos_add_product',
  'products_import',
  'products_lock',
  'sales_return_delete',
  'offers_create',
  'offers_edit',
  'offers_delete',
  'delivery_manage',
  'delivery_courier_manage',
  'tables_add_items',
  'tables_transfer',
  'tables_cancel',
  'kitchen_manage',
  'settings_pos_edit',
  'users_manage_cross_branch',
  'loyalty_manage',
  'distribution_manage',
  'einvoice_submit',
  'einvoice_cancel',
  'expenses_manage',
  'expenses_approve',
  'landed_cost_apply',
  'modifiers_manage',
  'modify_closed_period',
  'bookings_services_manage',
  'bookings_resources_manage',
};

void main() {
  late final AuditResult r;
  setUpAll(() => r = runAudit());

  test('every defined code is registered exactly once with label+category', () {
    expect(r.duplicateRegistrations, isEmpty);
    expect(r.registeredNotDefined, isEmpty);
    for (final c in r.codes.values) {
      expect(c.registrations, 1, reason: '${c.code} registrations');
      expect(c.label.trim(), isNotEmpty, reason: '${c.code} has no label');
      expect(c.category.trim(), isNotEmpty, reason: '${c.code} no category');
    }
  });

  test('no permission literal is used in code without being registered', () {
    expect(r.unregisteredLiterals, isEmpty);
  });

  test('no dead code: each is enforced, nonToggleable, or knownUnenforced', () {
    expect([for (final c in r.dead) c.code], isEmpty);
  });

  test('nonToggleable only lists defined codes', () {
    expect(r.nonToggleableNotRegistered, isEmpty);
  });

  test('UI-only mutating codes never grow beyond the audited baseline', () {
    final now = {for (final c in r.uiOnlyMutating) c.code};
    expect(now.difference(_uiOnlyBaseline), isEmpty,
        reason: 'new code gated only in UI: add a server/DAO check '
            '(requirePermission) or justify in baseline');
    expect(_uiOnlyBaseline.difference(now), isEmpty,
        reason: 'now server-enforced: delete from _uiOnlyBaseline');
  });
}