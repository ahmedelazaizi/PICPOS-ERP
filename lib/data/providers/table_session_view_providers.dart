// ما تعرضه شاشتا الطاولات: الجلساتُ الحيّة، ومحطّاتُ التحضير، وحالُ الطابعتين.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/printer_resolver.dart';
import '../../services/table_session_reader.dart';
import 'providers.dart';

export '../../services/table_session_reader.dart'
    show KitchenTicketInfo, TableSessionLine, TableSessionSnapshot;

/// `طاولة ← جلستُها الحيّة`.
final liveTableSessionsProvider =
    StreamProvider.autoDispose<Map<int, TableSessionSnapshot>>(
  (ref) => TableSessionReader(
    ref.watch(databaseProvider),
    ref.watch(tableSessionServiceProvider),
    ref.watch(tableKitchenDispatchProvider),
  ).watch(),
);

final activeRestaurantTablesProvider =
    StreamProvider.autoDispose<List<RestaurantTable>>(
        (ref) => ref.watch(restaurantRepositoryProvider).watchAllTables());

final restaurantSectionsProvider =
    StreamProvider.autoDispose<List<TableSection>>(
        (ref) => ref.watch(restaurantRepositoryProvider).watchAllSections());

/// `تصنيف ← اسمُ محطّة تحضيره`. تصنيفٌ بلا محطّةٍ مضبوطةٍ لا يظهر هنا.
final categoryStationNamesProvider =
    FutureProvider.autoDispose<Map<int, String>>((ref) async {
  final repo = ref.watch(kitchenRepositoryProvider);
  final stations = {
    for (final s in await repo.getActiveStations()) s.id: s.name,
  };
  return {
    for (final m in await repo.getAllCategoryStationMappings())
      m['categoryId'] as int: ?stations[m['stationId']],
  };
});

enum PrinterReadiness {
  /// لا طابعةَ مضبوطةٌ لهذا الغرض.
  notConfigured,

  /// مضبوطةٌ ولا يجدها ويندوز على هذا الجهاز.
  notFound,

  /// يجدها ويندوز ويقول إنها متوقّفةٌ أو مفصولة.
  offline,

  ready,
}

/// حالُ طابعةِ غرضٍ (`kitchen` · `pos_receipt`) كما يراها ويندوز، ويُعاد الفحصُ
/// كلَّ نصف دقيقة. على الجهاز الذي يطبع وحدَه: تذاكرُ الفرعي يطبعها الرئيسي.
final printerReadinessProvider = FutureProvider.autoDispose
    .family<PrinterReadiness, String>((ref, purpose) async {
  final again = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(again.cancel);
  final printer = await ref
      .watch(printersRepositoryProvider)
      .getActivePrinterByPurpose(purpose);
  if (printer == null) return PrinterReadiness.notConfigured;
  final system = await PrinterResolver.resolveByPrinter(printer);
  if (system == null) return PrinterReadiness.notFound;
  return system.isAvailable ? PrinterReadiness.ready : PrinterReadiness.offline;
});
