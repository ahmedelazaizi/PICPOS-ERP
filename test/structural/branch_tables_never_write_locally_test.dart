// A branch device owns no table row: every write goes to the main.
//
// The branch classes extend the local ones, so a writer added to a local class
// and forgotten in its branch class would silently write the replica. No
// behavioural test can see a method that does not exist yet; this one does.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _net = 'lib/services/tables_net';

/// local class file -> (branch class file, methods that only read).
const _pairs = <String, (String, Set<String>)>{
  'lib/services/table_session_service.dart': (
    '$_net/remote_table_session_service.dart',
    {
      'previewMergeDiscount', 'totalsFor', 'effectiveTotal',
      'effectiveLineTotals', 'lineShares', 'amountDue', 'pendingReservations',
      'paymentsFor',
      // Writes only through [reservePayments], which the branch overrides.
      'reservePayment',
    },
  ),
  'lib/services/table_session_meta_service.dart': (
    '$_net/remote_table_desk_services.dart',
    <String>{},
  ),
  'lib/services/table_booking_service.dart': (
    '$_net/remote_table_desk_services.dart',
    <String>{},
  ),
  'lib/services/table_kitchen_dispatch.dart': (
    '$_net/remote_table_kitchen_dispatch.dart',
    {
      'familiesOf', 'sentQuantities', 'sentQuantitiesOf', 'sentLinesOf',
      'savedLines', 'plan',
    },
  ),
  'lib/data/repositories/restaurant_repository_impl.dart': (
    '$_net/remote_restaurant_repository.dart',
    {
      'getAllSections', 'getAllTables', 'getFloorPlanLayout',
      'getFloorPlanSectionBoxes', 'getActiveOrderForTable',
      'getTableOrderItems', 'getTableOrdersForReport',
      // `table_sections` is not one of the six tables.
      'createSection', 'updateSection', 'deleteSection',
      // Sends the plan to the main itself before saving its copy.
      'saveFloorPlanLayout',
    },
  ),
  'lib/data/repositories/kitchen_repository_impl.dart': (
    '$_net/remote_kitchen_repository.dart',
    {
      'areAllItemsReady', 'getAveragePrepTime', 'getTodayOrderStats',
      'getOrdersPerStation', 'getSlowestItems', 'getOrdersByHour',
      'getQueueDepth', 'estimateWaitTime', 'getActiveStations',
      'getStationForCategory', 'getAllCategoryStationMappings',
      // Station settings, not one of the six tables.
      'setCategoryStationMapping', 'removeCategoryStationMapping',
      'createStation', 'deleteStation',
    },
  ),
};

final _method = RegExp(r'^  Future<[^(\n]*>\s+([a-z]\w*)\(', multiLine: true);

Set<String> _methods(String path) => {
      for (final m in _method.allMatches(File(path).readAsStringSync())) m[1]!,
    };

String _read(String path) => File(path).readAsStringSync();

void main() {
  for (final MapEntry(key: local, value: (branch, readers)) in _pairs.entries) {
    test('every writer of $local is routed on a branch', () {
      final methods = _methods(local);
      expect(methods, containsAll(readers), reason: 'stale list');
      final overridden = RegExp(r'@override\s+Future<[^(\n]*>\s+([a-z]\w*)\(')
          .allMatches(_read(branch))
          .map((m) => m[1]!)
          .toSet();
      expect(methods.difference(readers).difference(overridden), isEmpty);
    });
  }

  test('no screen builds a local table writer past the providers', () {
    final writers = RegExp(r'\b(Guarded)?TableSessionService\(|'
        r'\bTableBookingService\(|\bTableSessionMetaService\(|'
        r'\bTableKitchenDispatch\(|\bRestaurantRepositoryImpl\(|'
        r'\bKitchenRepositoryImpl\(');
    final offenders = [
      for (final dir in const ['lib/presentation', 'lib/data/providers'])
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('.dart') &&
              writers.hasMatch(f.readAsStringSync()))
            f.path,
    ];
    expect(offenders, isEmpty);
  });

  test('every table checkout sells as a table sale and carries its holds', () {
    for (final path in const [
      'lib/presentation/pos/screens/table_pos_operations.dart',
      'lib/presentation/screens/tables/split_table_dialog.dart',
      'lib/presentation/screens/tables/split_bill_persons_dialog.dart',
    ]) {
      final source = _read(path);
      final call = source.indexOf('.processPayment(');
      expect(call, greaterThan(0), reason: path);
      expect(source.substring(call, call + 900), contains("saleType: 'table'"),
          reason: path);
    }
    expect(_read('lib/presentation/pos/providers/checkout_controller.dart'),
        contains('takeHeldPaymentGids(saleType)'));
  });
}
