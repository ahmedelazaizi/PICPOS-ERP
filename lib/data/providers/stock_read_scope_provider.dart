// SEC-4: حراسةُ شاشات المخزون المحلية — الصلاحيةُ ونطاقُ المستودع.
// المنطقُ في `core/permissions/stock_read_access.dart` (مطابقٌ لمضيف SEC-3).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/stock_read_access.dart';
import '../../services/network_service.dart';
import '../../services/admin_commands/remote_command_changes.dart';
import 'providers.dart';

/// هل يملك المستخدمُ الحاليُّ `inventory_view` (أرصدةَ المخزون)؟
/// بلا صلاحياتٍ محمَّلةٍ بعدُ ⇒ لا (يفشل مقفولاً).
final canViewStockBalancesProvider = Provider<bool>(
  (ref) => StockReadAccess.canViewBalances(
    ref.watch(currentUserPermissionsProvider).value ?? const <String>[],
  ),
);

/// هل يملك المستخدمُ الحاليُّ `stock_view` (حركاتِ المخزون)؟
final canViewStockMovementsProvider = Provider<bool>(
  (ref) => StockReadAccess.canViewMovements(
    ref.watch(currentUserPermissionsProvider).value ?? const <String>[],
  ),
);

/// مستودعاتُ المستخدم الحاليّ المسموحةُ لقراءة الأرصدة والحركات.
/// `null` = كلُّها (مدير النظام وصاحبُ النطاق الكلّيّ)، وفارغةٌ = لا شيء.
final readableStockWarehouseIdsProvider =
    FutureProvider.autoDispose<Set<int>?>((ref) async {
      final scope = await ref.watch(branchScopeProvider.future);
      final userId = ref.watch(authProvider.select((s) => s.user?.id));
      final db = ref.read(databaseProvider);

      final branches = scope.allowedBranchIds;
      final warehouseBranch = <int, int?>{};
      if (branches != null) {
        for (final w in await db.select(db.warehouses).get()) {
          warehouseBranch[w.id] = w.branchId;
        }
      }
      final userScope =
          userId == null ? null : await db.getWarehouseScopeForUser(userId);
      return StockReadAccess.readableWarehouses(
        allowedBranchIds: branches,
        warehouseBranch: warehouseBranch,
        userWarehouseScope: userScope,
        closeOnNoGrant: NetworkService.instance.isBranchScopedDevice,
      );
    });

/// أرصدةُ الأصناف ضمن النطاق: صنف ← كميةٌ مجموعةٌ على [warehouseId] (إن عُيِّن
/// ودخل النطاقَ) أو على كلّ المستودعات المسموحة. `null` = بلا حصر (يُستعمل
/// رصيدُ الصنف الإجماليُّ كما كان). مستودعٌ خارج النطاق ⇒ خريطةٌ فارغة.
final scopedStockMapProvider = FutureProvider.autoDispose
    .family<Map<int, double>?, int?>((ref, warehouseId) async {
      ref.watch(remoteCommandsEpochProvider);
      final readable = await ref.watch(readableStockWarehouseIdsProvider.future);
      if (warehouseId != null) {
        if (!StockReadAccess.inScope(readable, warehouseId)) {
          return const <int, double>{};
        }
        return ref.watch(warehouseStockMapProvider(warehouseId).future);
      }
      if (readable == null) return null;
      final db = ref.read(databaseProvider);
      return db.getWarehouseStockMapForWarehouses(readable.toList());
    });
