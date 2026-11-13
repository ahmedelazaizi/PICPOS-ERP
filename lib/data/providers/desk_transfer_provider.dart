// Q10: the desktop transfer approval flow's gateway. A client / mirror machine
// talks to the main's desk routes; standalone / server use the local database.
// Kept out of the presentation layer (presentation_db_import_guard).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/api/m1_wh/wh_transfer_service.dart' show kStagedTransfersSetting;
import '../../services/inventory/desk_transfer_gateway.dart';
import '../../services/inventory/legacy_transfer_docs.dart';
import '../database/sync_interceptor.dart';
import 'providers.dart';

final deskTransferGatewayProvider = Provider<DeskTransferGateway>((ref) {
  final db = ref.watch(databaseProvider);
  return SyncInterceptor.isClientMode || SyncInterceptor.isMirrorMode
      ? RemoteDeskTransferGateway(db)
      : LocalDeskTransferGateway(db, () => ref.read(authProvider).user?.id ?? 0);
});

/// Whether new desktop transfers go through request -> approval -> ... (default ON).
final deskTransferApprovalEnabledProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(deskTransferGatewayProvider).approvalEnabled(),
);

/// «تفعيل التحويل المرحلي من تطبيق المستودع» - default ON; only an explicit
/// saved 'false' disables. null = not editable here (client / mirror machine:
/// the setting lives on the main device).
final stagedTransfersEnabledProvider = FutureProvider.autoDispose<bool?>((ref) async {
  if (SyncInterceptor.isClientMode || SyncInterceptor.isMirrorMode) return null;
  return await ref.watch(databaseProvider).getSettingValue(kStagedTransfersSetting) != 'false';
});

final setStagedTransfersEnabledProvider = Provider<Future<void> Function(bool)>(
  (ref) => (on) => ref.read(databaseProvider).setSetting(kStagedTransfersSetting, on ? 'true' : 'false'),
);

/// التحويلاتُ الفوريّة القديمة بشكل مستندات المكتب — تُدمج في «قائمة التحويلات».
final legacyTransferDocsProvider = Provider<
    Future<List<Map<String, Object?>>> Function({int? warehouseId, DateTime? from, DateTime? to})>((ref) {
  final db = ref.watch(databaseProvider);
  return ({int? warehouseId, DateTime? from, DateTime? to}) =>
      loadLegacyTransferDocs(db, warehouseId: warehouseId, from: from, to: to);
});

/// عدّادُ طلبات التحويل بانتظار الاعتماد (شارةُ التبويب) — لمن يملك الاعتماد.
final pendingTransferApprovalsProvider = FutureProvider.autoDispose<int>((ref) async {
  final docs = await ref.watch(deskTransferGatewayProvider).list(states: const ['requested']);
  return docs.length;
});

final transferLocationsProvider =
    FutureProvider.autoDispose.family<List<TransferLocationOption>, int>(
  (ref, warehouseId) => ref.watch(deskTransferGatewayProvider).locations(warehouseId),
);
