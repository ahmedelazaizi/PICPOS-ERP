// ضريبةُ سطر فاتورة المشتريات الحيّة: «صنف جديد» وتدقيقُ مخالفة النسبة.
//
// دوالُّ حرّةٌ لا أعضاءُ mixin: ملفُّ `purchases_picpos_crud.dart` تحت سقف حجمه،
// فلا يتّسع إلّا لاستدعاءٍ واحدٍ لكلٍّ منها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:picpos_erp/core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/tax/line_tax_rate_override.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/picpos_invoice_draft.dart';
import '../../../services/line_tax_rate_audit.dart';
import '../../../services/purchase_new_product_option.dart';
import '../../widgets/dialogs/add_product_dialog.dart';
import '../../widgets/permission_guard.dart';

/// «صنف جديد» من الفاتورة: صلاحيّةُ إضافة صنف (`products_add`) كما في شاشة
/// الأصناف، ثمّ حوارُ التسجيل الحيُّ المبسَّط، ثمّ الصنفُ بنسبة ضريبته.
Future<PicPosProductOption?> addNewProduct(
  WidgetRef ref,
  BuildContext formContext,
) async {
  if (!await ensurePermission(ref, formContext, PermissionCodes.productsAdd,
      actionName: tr('إضافة صنف'))) {
    return null;
  }
  if (!formContext.mounted) return null;
  final result = await AddProductDialog.show(formContext, simplified: true);
  if (result == null) return null;
  return purchaseOptionForNewProduct(
    ref.read(databaseProvider),
    productId: result.productId,
    costPrice: result.costPrice,
  );
}

/// يسجّل السطورَ التي خالفت نسبتُها نسبةَ صنفها في سجلّ النشاط القائم.
Future<void> auditLineTaxes(
  WidgetRef ref,
  List<Map<String, dynamic>> items,
  int invoiceId,
) async {
  if (invoiceId <= 0 || detectLineTaxRateOverrides(items).isEmpty) return;
  final user = ref.read(authProvider).user;
  final saved =
      await ref.read(purchasesRepositoryProvider).getRawInvoiceById(invoiceId);
  await logLineTaxRateOverrides(
    repo: ref.read(activityLogRepositoryProvider),
    userId: user?.id,
    userName: user?.displayName ?? 'Admin',
    entityType: 'purchase_invoice',
    entityId: invoiceId,
    invoiceRef: saved?.invoiceNumber ?? '#$invoiceId',
    items: items,
  );
}
