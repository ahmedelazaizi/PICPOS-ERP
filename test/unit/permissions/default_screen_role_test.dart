// HOME-1 (3) — الأدوارُ الافتراضيةُ بصلاحياتها الحقيقية: الشاشةُ الأولى تتبع ما
// تعرضه القائمةُ الجانبية.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/navigation/default_screen_resolver.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/screen_access_selectors.dart';

final _home = ScreenId.dashboard.navigationIndex;
final _pos = ScreenId.pos.navigationIndex;

AuthState _auth(String roleName) {
  final now = DateTime(2026);
  return AuthState(
    userWithRole: UserWithRole(
      user: User(
        id: 2,
        username: 'u',
        passwordHash: '',
        passwordSalt: '',
        displayName: roleName,
        roleId: 2,
        defaultScreen: 'pos',
        isLocked: false,
        isActive: true,
        discountLimitIsPercent: true,
        forcePasswordChange: false,
        createdAt: now,
        rowVersion: 1,
      ),
      role: Role(
        id: 2,
        name: roleName,
        isSystemRole: true,
        createdAt: now,
        rowVersion: 1,
      ),
    ),
    isAuthenticated: true,
  );
}

/// الشاشةُ الأولى، وهل تعرض القائمةُ الجانبيةُ الرئيسية.
(int?, bool) _landing(String roleName, Set<String> permissions) {
  final auth = _auth(roleName);
  final flavor = AppConfig.allowedScreenIds.toSet();
  final allowed = selectAllowedScreenIndexes(
    navItems: kAllNavItemDefs,
    permissions: permissions,
    bypass: false,
    eInvoicePlatform: null,
    flavorAllowed: flavor,
  );
  expect(allowed, contains(_home), reason: '$roleName يملك الصلاحية');
  final menu = selectMenuItems(
    navItems: kAllNavItemDefs,
    permissions: permissions,
    bypass: false,
    eInvoicePlatform: null,
    flavorAllowed: flavor,
    brandVisible: (_) => true,
    hideDashboard: auth.hidesHomeScreen,
  );
  return (
    resolveDefaultScreenIndex(allowed, homeHidden: auth.hidesHomeScreen),
    menu.any((i) => i.index == _home),
  );
}

void main() {
  setUpAll(() => AppConfig.updateProfile(BusinessProfile.unified));

  test('«كاشير متقدم» يملك الصلاحية ⇒ البيع السريع', () {
    final grants = RoleGrantMatrix.defaultGrants['كاشير متقدم']!;
    expect(_landing('كاشير متقدم', grants), (_pos, false));
  });

  test('«كاشير» في قاعدةٍ قديمةٍ تمنحه الصلاحية ⇒ البيع السريع', () {
    final grants = {
      ...RoleGrantMatrix.defaultGrants['كاشير']!,
      PermissionCodes.dashboardAccess,
    };
    expect(_landing('كاشير', grants), (_pos, false));
  });

  test('«محاسب» ⇒ الرئيسية', () {
    final grants = RoleGrantMatrix.defaultGrants['محاسب']!;
    expect(_landing('محاسب', grants), (_home, true));
  });
}
