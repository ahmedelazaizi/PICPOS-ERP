// Q10: the desktop transfer approval flow's gateway. A client / mirror machine
// talks to the main's desk routes; standalone / server use the local database.
// Kept out of the presentation layer (presentation_db_import_guard).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/inventory/desk_transfer_gateway.dart';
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

final transferLocationsProvider =
    FutureProvider.autoDispose.family<List<TransferLocationOption>, int>(
  (ref, warehouseId) => ref.watch(deskTransferGatewayProvider).locations(warehouseId),
);
