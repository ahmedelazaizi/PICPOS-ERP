// perm-registry batch 2, risk R-6: the role-grant matrix fingerprint
// (`kRoleGrantMatrixFingerprint`, schema_v201.dart) must NOT change while the
// registry takes over. If it changed, every installation would re-grant the
// default roles on its next boot and trample operator removals.
//
// The golden values below are measured on the matrix as it was before batch 2
// (HEAD 5f40ac24): the SHA-256 of the canonical (role-sorted, code-sorted)
// JSON, plus the per-role grant counts. Update them only with an explicit
// decision to re-grant the fleet.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

// CON-U (owner decision 2026-12-16, binding: «كاشير للبيع فقط، وكاشير متقدم له
// المرتجع»): the «كاشير» role lost pos_return, pos_exchange, dashboard_access,
// mobile_admin_access and dashboard_alerts, so the fingerprint and that role's
// count changed ON PURPOSE (24 -> 19). Consequence on upgrade: nothing is removed
// from existing databases; grantMissingDefaultsOnce runs once more (grant-only).
const _goldenFingerprint =
    '2cc0cc156d882400f30b0bb52b1b3b7153608dc5b932099d2ee467d6aff8ba22';

const _goldenCounts = <String, int>{
  'مدير النظام': 72,
  'كاشير': 19, // was 24 before the 2026-12-16 sale-only decision
  'مخزني': 25,
  'موظف مخزن': 4,
  'مشرف مخزن': 11,
  'محاسب': 21,
  'مدير مالي': 26,
  'كاشير متقدم': 29,
  'مدير فرع': 63,
  'محاسب متقدم': 20,
  'مدير مخزون': 32,
};

void main() {
  test('role-grant matrix fingerprint equals the pre-batch-2 value', () {
    expect(computeRoleGrantMatrixFingerprint(), _goldenFingerprint);
  });

  test('the same 11 roles with the same grant counts', () {
    final now = {
      for (final e in RoleGrantMatrix.defaultGrants.entries)
        e.key: e.value.length,
    };
    expect(now, _goldenCounts);
  });
}
