import '../../core/permissions/permission_codes.dart';
import '../repositories/ambient_permission_gate.dart';
// Native-only providers (for desktop platforms)
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/database.dart';
import '../services/excel_service.dart';
import '../services/product_location_import.dart';
import 'default_item_warehouse_provider.dart';
import 'providers.dart' show databaseProvider;
import 'repository_providers.dart';

/// Native database provider (desktop only)
final nativeDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  // DO NOT CALL db.close() here for the singleton instance.
  return db;
});

/// Excel service provider (desktop only)
final nativeExcelServiceProvider = Provider<ExcelService>((ref) {
  final productRepo = ref.watch(productRepositoryProvider);
  final partyRepo = ref.watch(partiesRepositoryProvider);
  final branchRepo = ref.watch(branchRepositoryProvider);
  final purchasesRepo = ref.watch(purchasesRepositoryProvider);
  final modifierRepo = ref.watch(modifierRepositoryProvider);
  final inventoryRepo = ref.watch(inventoryRepositoryProvider);
  return ExcelService(
    productRepo,
    partyRepo,
    branchRepo,
    purchasesRepo,
    modifierRepo: modifierRepo,
    inventoryRepo: inventoryRepo,
    locationLinker: DriftProductLocationLinker(ref.watch(databaseProvider)),
    defaultWarehouseId: () async =>
        (await ref.read(defaultItemWarehouseProvider)()).warehouseId,
    importGate: () => ref.read(databaseProvider).requireAmbientPermission(
      PermissionCodes.productsImport,
      'استيراد أصناف',
    ),
  );
});
