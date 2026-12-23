// HOME-1 (4) — الشاشةُ 0 اسمُها «الشاشة الرئيسية» (`Home`) حيثما يراها المستخدم،
// ومعرّفُها ورمزُ صلاحيتها كما هما.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/permission_categories.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/shell/screen_breadcrumbs.dart';

import '../helpers/library_source.dart';

const _name = 'الشاشة الرئيسية';

void main() {
  final home = ScreenId.dashboard.navigationIndex;

  test('القائمةُ الجانبيةُ ورأسُها ومسارُ التنقّل', () {
    final item = kAllNavItemDefs.singleWhere((i) => i.index == home);
    expect(item.label, _name);
    expect(item.permission, 'dashboard_access');
    expect(kNavGroupDefs.singleWhere((g) => g.key == 'home').label, _name);
    expect(resolveScreenPath(home)!.label, _name);
  });

  test('التبويبُ والبحثُ الشامل وعنوانُ الشاشة', () {
    final catalog = readLibrarySource('lib/app_main_screen.dart');
    expect(catalog, contains("label: tr('$_name')"));
    final omnibox = File(
      'lib/presentation/widgets/omnibox/global_search_omnibox.dart',
    ).readAsStringSync();
    expect(omnibox, contains("'title': tr('$_name')"));
    final screen = File(
      'lib/presentation/dashboard_picpos/screens/dashboard_picpos_screen.dart',
    ).readAsStringSync();
    expect(screen, contains("title: tr('$_name')"));
  });

  test('الأذوناتُ المعروضة، والرمزُ كما هو', () {
    const code = PermissionCodes.dashboardAccess;
    expect(code, 'dashboard_access');
    expect(PermissionCodes.categoryNames['dashboard'], _name);
    expect(permissionCategories['dashboard']!.name, _name);
    final entry = PermissionCodes.masterList.singleWhere(
      (p) => p['code'] == code,
    );
    expect(entry['name'], 'الوصول للشاشة الرئيسية');
    // القاعدةُ القائمةُ خزّنت الاسمَ القديم ولا هجرة: يُبدَّل عند العرض وحدَه.
    expect(
      permissionDisplayName(code, 'الوصول للوحة التحكم'),
      'الوصول للشاشة الرئيسية',
    );
    expect(permissionDisplayName('pos_access', 'اسمٌ'), 'اسمٌ');
  });

  test('الإنجليزية: Home', () {
    final en =
        jsonDecode(File('assets/i18n/en.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(en[_name], 'Home');
    expect(en['الوصول للشاشة الرئيسية'], 'Access Home');
    expect(en['داكن'], 'Dark');
  });
}
