import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/trial/trial_state.dart';
import '../../../data/providers/providers.dart';
import '../../widgets/dialogs/add_product_dialog.dart';
import '../../widgets/dialogs/import_result_feedback.dart';
import '../../widgets/dialogs/product_import_progress_dialog.dart';
import '../../widgets/enhanced_components.dart';
import '../../widgets/permission_guard.dart';
import '../../widgets/trial_usage_banner.dart';

class PosEmptyCatalog extends ConsumerWidget {
  const PosEmptyCatalog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(posGridProductsProvider((search: '', selectedCategoryId: null)));
    if (catalog.value?.isNotEmpty != false) {
      // قابلٌ للتمرير: في كتالوجٍ قصير (‎1100×700) كانت الحالةُ الفارغة تفيض.
      return Center(child: SingleChildScrollView(child: EmptyStateWidget(
        icon: PhosphorIconsBold.package, message: tr('لا توجد منتجات'))));
    }
    final usage = TrialState.limitsActive ? ref.watch(trialUsageProvider).value : null;
    final limit = TrialState.activePolicy.maxProducts;
    return Center(child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tr('لا توجد منتجات')),
        if (usage != null && limit != null)
          Text(tr('المتبقي {remaining} من {limit} صنفاً', {
            'remaining': (limit - usage.products).clamp(0, limit), 'limit': limit,
          })),
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          PermissionGuard(
            permission: PermissionCodes.productsAdd,
            allowManagerOverride: true,
            actionName: tr('إضافة صنف'),
            child: FilledButton(
              onPressed: () async {
                final added = await AddProductDialog.show(context);
                if (!context.mounted) return;
                if (added != null) ref.invalidate(posGridProductsProvider);
              },
              child: Text(tr('أضف صنفك الأول')),
            ),
          ),
          PermissionGuard(
            permission: PermissionCodes.productsImport,
            allowManagerOverride: true,
            actionName: tr('استيراد أصناف'),
            child: OutlinedButton(
              onPressed: () async {
                final result = await showProductImportProgress(context, ref.read(excelServiceProvider) as Object);
                if (!context.mounted || result == null) return;
                await showImportResultFeedback(context, result);
                if (!context.mounted) return;
                if (result.success) ref.invalidate(posGridProductsProvider);
              },
              child: Text(tr('استيراد أصناف')),
            ),
          ),
        ]),
      ],
    )));
  }
}
