// مداخلُ شاشات المحاسبة المخفيّة في «لايت»: مركزُ التقارير + الإعدادات + بوابةُ
// الإقلاع. «الكاملة» بلا تغيير.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/edition_features.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/screen_access_resolver.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/screen_access_selectors.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

PicposReportEntry _e(String id) => PicposReportEntry(
    id: id, title: id, subtitle: id, action: () {});

List<PicposReportCategory> _cats() => [
      PicposReportCategory(
        id: 'taxes',
        title: 't',
        icon: Icons.add,
        color: Colors.red,
        mainReports: [_e('tx_main'), _e('tx_vat_recon')],
        shortcuts: [const PicposReportShortcut('tx_sales', 's', 'tx_main')],
      ),
      PicposReportCategory(
        id: 'analytics',
        title: 'a',
        icon: Icons.add,
        color: Colors.red,
        mainReports: [_e('an_sales'), _e('an_financial')],
      ),
    ];

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  test('lite: تُخفى القوائمُ الماليةُ وتسويةُ ض.ق.م وتبقى بقيّةُ التقارير', () {
    EffectiveEdition.debugOverride = 'lite';
    final out = hideLiteReportEntries(_cats());
    final ids = [for (final c in out) for (final e in c.mainReports) e.id];
    expect(ids, ['tx_main', 'an_sales']);
    expect(out.first.shortcuts, hasLength(1));
  });

  test('full: القائمةُ نفسُها بلا تغيير', () {
    EffectiveEdition.debugOverride = 'full';
    final cats = _cats();
    expect(identical(hideLiteReportEntries(cats), cats), isTrue);
  });

  test('المزوِّد الواحد يتبع الإصدار الفعلي', () {
    EffectiveEdition.debugOverride = 'lite';
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(isLiteEditionProvider), isTrue);
    for (final f in EditionFeature.values) {
      expect(editionAllows(f), isFalse, reason: f.name);
    }
    EffectiveEdition.debugOverride = 'full';
    for (final f in EditionFeature.values) {
      expect(editionAllows(f), isTrue, reason: f.name);
    }
  });

  test('مدخلا الإعدادات وبوابةُ الإقلاع محروسان بالمزوِّد (حارسُ مصدر)', () {
    final settings = File(
            'lib/presentation/settings_picpos/screens/settings_picpos_sections_security.dart')
        .readAsStringSync();
    expect(
        settings,
        contains(
            'if (editionAllows(EditionFeature.accountMapping))'));
    final life = File('lib/app_main_screen_lifecycle.dart').readAsStringSync();
    expect(life, contains('editionAllows(EditionFeature.fiscalYears)'));
  });

  // ── LITE-2a (قرارُ المالك): نطاقُ «لايت» من السجلّ ────────────────────────
  group('LITE-2a: نطاق lite في السجلّ والقوائم', () {
    final lite = ScreenRegistry.forProfile(BusinessProfile.lite).toSet();

    test('«الأداء المالي» خارج lite وداخل الكاملة؛ التصنيع والعروض داخل الاثنتين',
        () {
      expect(lite, isNot(contains(ScreenId.financePerformance)));
      expect(lite, contains(ScreenId.manufacturing));
      expect(lite, contains(ScreenId.quotations));
      expect(lite, contains(ScreenId.offers), reason: 'الخصومات والعروض');
      final full = ScreenRegistry.forProfile(BusinessProfile.unified).toSet();
      for (final id in [
        ScreenId.financePerformance,
        ScreenId.manufacturing,
        ScreenId.quotations,
        ScreenId.offers,
      ]) {
        expect(full, contains(id), reason: id.name);
      }
    });

    test('القائمةُ الجانبية وفهارسُ الشاشات (البحث والرئيسية) في lite', () {
      final menu = selectMenuItems(
        navItems: kAllNavItemDefs,
        permissions: const {},
        bypass: true,
        eInvoicePlatform: null,
        flavorAllowed: lite,
        brandVisible: (_) => true,
      ).map((e) => e.index).toSet();
      expect(menu, isNot(contains(ScreenId.financePerformance.navigationIndex)));
      expect(menu, contains(ScreenId.manufacturing.navigationIndex));
      expect(menu, contains(ScreenId.quotations.navigationIndex));
      expect(menu, contains(ScreenId.offers.navigationIndex));
      final allowed = selectAllowedScreenIndexes(
        navItems: kAllNavItemDefs,
        permissions: const {},
        bypass: true,
        eInvoicePlatform: null,
        flavorAllowed: lite,
      ).toSet();
      expect(
          allowed, isNot(contains(ScreenId.financePerformance.navigationIndex)));
      expect(allowed, contains(ScreenId.manufacturing.navigationIndex));
      expect(allowed, contains(ScreenId.quotations.navigationIndex));
    });

    test('الكاملة: الثلاثةُ في القائمة وفهارس الشاشات', () {
      final full = ScreenRegistry.forProfile(BusinessProfile.unified).toSet();
      final allowed = selectAllowedScreenIndexes(
        navItems: kAllNavItemDefs,
        permissions: const {},
        bypass: true,
        eInvoicePlatform: null,
        flavorAllowed: full,
      ).toSet();
      for (final id in [
        ScreenId.financePerformance,
        ScreenId.manufacturing,
        ScreenId.quotations,
      ]) {
        expect(allowed, contains(id.navigationIndex), reason: id.name);
      }
    });

    test('«الأدوار والصلاحيات» في lite: لمن يملك roles_manage فقط', () {
      expect(lite, contains(ScreenId.rolesAndPermissions));
      expect(strictPermissionScreens, contains(ScreenId.rolesAndPermissions));
      expect(
          canOpenScreen({PermissionCodes.rolesManage},
              ScreenId.rolesAndPermissions,
              primaryCode: PermissionCodes.rolesManage, bypass: false),
          isTrue);
      expect(
          canOpenScreen({PermissionCodes.usersManage, PermissionCodes.reportsView},
              ScreenId.rolesAndPermissions,
              primaryCode: PermissionCodes.rolesManage, bypass: false),
          isFalse);
    });

    test('مدخلُ الأدوار في الإعدادات محروسٌ بـroles_manage (حارسُ مصدر)', () {
      final tiles = File(
              'lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(
          tiles,
          contains('PermissionCodes.rolesManage,\n'
              "            tr('إدارة صلاحيات الأدوار'),"));
    });
  });
}