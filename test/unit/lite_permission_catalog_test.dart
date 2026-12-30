// CON-Z (الدفعة 3): قائمةُ الصلاحيات المعروضة في «لايت» خاليةٌ من بادئات
// الوحدات الخارجة عنه؛ «الكاملة» تعرض الفهرسَ كاملاً بلا حجب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_categories.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/widgets/lite_permission_filter.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/widgets/permission_code_list.dart';

import '../helpers/lite_accounting_terms.dart';

const _prefixes = ['accounting_', 'fixed_assets_', 'assets_', 'hr_', 'einvoice_'];

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  test('لايت: لا رمزَ يبدأ بإحدى البادئات، والفهرسُ غيرُ فارغ', () {
    EffectiveEdition.debugOverride = 'lite';
    final codes = [for (final e in buildPermissionCatalog()) e.code];
    expect(codes, isNotEmpty);
    for (final p in _prefixes) {
      expect(codes.where((c) => c.startsWith(p)), isEmpty, reason: p);
    }
    // ما لا يتبع الوحدات المحجوبة يبقى.
    expect(codes, contains(PermissionCodes.reportsView));
  });

  test('الكاملة: الفهرسُ كاملٌ وفيه كلُّ البادئات', () {
    EffectiveEdition.debugOverride = 'full';
    final codes = [for (final e in buildPermissionCatalog()) e.code];
    expect(codes.length, PermissionCodes.masterList.length);
    for (final p in _prefixes.where((p) => p != 'fixed_assets_')) {
      expect(codes.where((c) => c.startsWith(p)), isNotEmpty, reason: p);
    }
  });

  test('لايت: لا رمزَ محاسبيّاً بلا بادئة، ولا اسمَ يذكر المحاسبة', () {
    EffectiveEdition.debugOverride = 'lite';
    final catalog = buildPermissionCatalog();
    final codes = [for (final e in catalog) e.code];
    expect(codes.toSet().intersection(kLiteHiddenPermissionCodes), isEmpty);
    for (final e in catalog) {
      expect(accountingTerms.hasMatch(e.name), isFalse, reason: e.name);
      expect(accountingTerms.hasMatch(PermissionCodes.categoryNames[e.category] ?? ''),
          isFalse, reason: e.category);
    }
    // إلغاءُ مرتجع المبيعات يطلب هذا الرمز: حجبُه يمنع منحَه فيتوقّف الإلغاء.
    expect(codes, contains(PermissionCodes.accountingJournalApprove));
    expect(permissionDisplayName(PermissionCodes.accountingJournalApprove,
        'اعتماد القيود اليومية'), 'اعتماد إلغاء مرتجع المبيعات');
    // وأعمالُ المتجر والخزينة كلُّها قابلةٌ للمنح.
    expect(codes, containsAll([
      PermissionCodes.treasuryReceiptsCreate,
      PermissionCodes.treasuryPaymentsCreate,
      PermissionCodes.reportsProfit,
      PermissionCodes.reportsTaxes,
      PermissionCodes.reportsTreasury,
      PermissionCodes.modifyLockedInvoice,
    ]));

    EffectiveEdition.debugOverride = 'full';
    expect([for (final e in buildPermissionCatalog()) e.code],
        containsAll(kLiteHiddenPermissionCodes));
    expect(permissionDisplayName(PermissionCodes.accountingJournalApprove,
        'اعتماد القيود اليومية'), 'اعتماد القيود اليومية');
  });

  test('الحجبُ مشتقٌّ من وحدات بوابة الإصدار لا من قائمةٍ ثانية', () {
    expect(liteHiddenPermissionPrefixes,
        containsAll(['accounting_', 'fixed_assets_', 'hr_', 'einvoice_']));
    EffectiveEdition.debugOverride = 'full';
    expect(isHiddenFromEdition('hr_view'), isFalse);
    EffectiveEdition.debugOverride = 'lite';
    expect(isHiddenFromEdition('hr_view'), isTrue);
    expect(isHiddenFromEdition('sales_view'), isFalse);
  });

  test('مصفوفة الأدوار تمرّر الرمزَ على المرشِّح نفسِه (حارسُ مصدر)', () {
    final src = File(
            'lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart')
        .readAsStringSync();
    expect(src, contains('!isHiddenFromEdition(p.code)'));
  });
}
