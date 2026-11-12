import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/providers.dart' show Warehouse;
import '../providers/warehouse_locations_providers.dart';
import 'location_edit_dialog_picpos.dart';
import 'warehouse_edit_dialog_picpos.dart';
import 'warehouse_ui_common.dart';

/// كتابةُ المستودعات والمواقع: حوارٌ ثم الواجهةُ الرفيعة (الـDAO محلّياً).
/// تُرجِع المعرِّفَ الجديدَ/المعدَّل أو null عند الإلغاء أو الفشل.
Future<int?> addOrEditWarehouse(
  BuildContext context,
  WidgetRef ref, {
  Warehouse? existing,
}) async {
  final draft = await showWarehouseEditDialog(context, existing: existing);
  if (draft == null || !context.mounted) return null;
  try {
    final id = await ref
        .read(warehouseLocationsRepositoryProvider)
        .saveWarehouse(draft);
    refreshWarehouseData(ref, id);
    return id;
  } catch (e) {
    if (context.mounted) showWarehouseError(context, e);
    return null;
  }
}

Future<void> toggleWarehouseActive(
  BuildContext context,
  WidgetRef ref,
  Warehouse w,
) async {
  try {
    await ref
        .read(warehouseLocationsRepositoryProvider)
        .setWarehouseActive(w.id, !w.isActive);
    refreshWarehouseData(ref, w.id);
  } catch (e) {
    if (context.mounted) showWarehouseError(context, e);
  }
}

Future<void> addLocation(
  BuildContext context,
  WidgetRef ref,
  int warehouseId,
) async {
  final repo = ref.read(warehouseLocationsRepositoryProvider);
  final tree = await repo.locationTree(warehouseId);
  if (!context.mounted) return;
  final draft = await showLocationEditDialog(
    context,
    warehouseId: warehouseId,
    tree: tree,
  );
  if (draft == null || !context.mounted) return;
  try {
    await repo.saveLocation(draft);
    refreshWarehouseData(ref, warehouseId);
  } catch (e) {
    if (context.mounted) showWarehouseError(context, e);
  }
}
