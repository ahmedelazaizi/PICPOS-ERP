import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart';
import '../../../services/write_router.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../widgets/permission_guard.dart';

/// بديلُ الحارس عند غياب صلاحيّة العرض.
class PermissionDeniedView extends StatelessWidget {
  const PermissionDeniedView({super.key});

  @override
  Widget build(BuildContext context) => PicPosEmptyState(
    icon: PhosphorIconsBold.lockKey,
    title: tr('لا تملك صلاحية عرض المستودعات'),
    hint: tr('اطلب من المسؤول منحك صلاحية «عرض المستودعات»'),
  );
}

/// هل يملك المستخدمُ `warehouses_manage` **وهذا الجهازُ يكتب محلّياً**؟
///
/// في وضع العميل/المرآة تُقفَل الكتابةُ إلى أن يُركَّب معترِضُ الـAPI على
/// `warehouseLocationsRepositoryProvider` (P2b): كتابةٌ محلّيةٌ هناك لا تصل
/// الخادمَ أبداً.
bool canManageWarehouses(WidgetRef ref) {
  final perms = ref.watch(currentUserPermissionsProvider).value ?? const [];
  return hasPermissionWithAdminBypass(
        perms,
        PermissionCodes.warehousesManage,
      ) &&
      !isWarehouseWebReadOnly();
}

/// The web client reads a remote database only (same rule as the interceptor's
/// WriteRouter.isWebClient): no writes from it.
bool isWarehouseWebReadOnly() => WriteRouter.isWebClient;

String locationTypeLabel(String? type) {
  // Built per call (a switch/case body is flagged by i18n_runtime_safety_test).
  final labels = <String, String>{
    'zone': tr('منطقة'),
    'aisle': tr('ممر'),
    'rack': tr('رف'),
    'area': tr('حيّز'),
  };
  return labels[type] ?? tr('خانة');
}
const kLocationTypeOrder = <String>['zone', 'aisle', 'rack', 'bin', 'area'];

String warehouseTypeLabel(String type) {
  final labels = <String, String>{
    'raw_materials': tr('خامات'),
    'finished_goods': tr('منتج تام'),
    'retail': tr('بيع'),
  };
  return labels[type] ?? tr('عام');
}
const kWarehouseTypeOrder = <String>[
  'general',
  'raw_materials',
  'finished_goods',
  'retail',
];

void showWarehouseError(BuildContext context, Object error) {
  final text = error is StateError ? error.message : '$error';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
