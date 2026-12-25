// ضريبةُ سطر فاتورة المشتريات الحيّة: «صنف جديد» وتدقيقُ مخالفة النسبة، وسجلُّ
// الحفظ ورسالتُه.
//
// دوالُّ حرّةٌ لا أعضاءُ mixin: ملفُّ `purchases_picpos_crud.dart` تحت سقف حجمه،
// فلا يتّسع إلّا لاستدعاءٍ واحدٍ لكلٍّ منها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/tax/line_tax_rate_override.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/picpos_invoice_draft.dart';
import '../../../domain/models/purchase_edit_change.dart';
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

/// يسجّل نشاطَ الحفظ ويعيد رسالتَه. [edited] بـ`null` ⇒ فاتورةٌ جديدة.
///
/// حفظٌ لم يغيّر شيئاً لا يُسجَّل تعديلاً ولا يقول «تم الحفظ»: يقول إنّ الفاتورة
/// كما هي **بإجماليّها المخزَّن**، فقد يخالفه المعروضُ على فاتورةٍ قديمة.
Future<(String, ToastType)> recordPurchaseSaved(
  WidgetRef ref, {
  required int invoiceId,
  required PurchaseEditOutcome? edited,
  required double amount,
  required List<Map<String, dynamic>> items,
}) async {
  Future<String> storedTotal() async => ((await ref
                  .read(purchasesRepositoryProvider)
                  .getRawInvoiceById(invoiceId))
              ?.total ??
          0)
      .toStringAsFixed(AppConstants.decimalPlaces);

  if (edited == PurchaseEditOutcome.unchanged) {
    return (
      tr('لا تغيير: الفاتورة كما هي بإجمالي {p0}', {'p0': await storedTotal()}),
      ToastType.info,
    );
  }
  final user = ref.read(authProvider).user;
  await ref.read(activityLogRepositoryProvider).logActivity(
        userId: user?.id,
        userName: user?.displayName ?? 'Admin',
        action: edited != null ? 'edit_purchase' : 'create_purchase',
        entityType: 'purchase_invoice',
        description: edited != null
            ? tr('تعديل فاتورة مشتريات #{editInvoiceId}', {'editInvoiceId': invoiceId})
            : tr('إنشاء فاتورة مشتريات'),
        amount: amount,
      );
  if (edited == PurchaseEditOutcome.textOnly) {
    return (
      tr('حُفظت بيانات الفاتورة، ومبالغها كما هي بإجمالي {p0}', {'p0': await storedTotal()}),
      ToastType.success,
    );
  }
  await auditLineTaxes(ref, items, invoiceId);
  return (tr('تم الحفظ بنجاح'), ToastType.success);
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
