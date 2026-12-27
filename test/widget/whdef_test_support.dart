// Shared helpers for the WHDEF dialog tests (not a test file itself).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

/// A page with an «open» button, so the dialog is a real route that can pop.
Widget dialogHost(
  AppDatabase db,
  Future<Object?> Function(BuildContext) open, {
  List<Override> overrides = const [],
}) =>
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), ...overrides],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Future<void> saveDefaultWarehouse(WidgetTester tester, int id) async {
  final container =
      ProviderScope.containerOf(tester.element(find.text('open')));
  await tester.runAsync(() => container
      .read(settingsRepositoryProvider)
      .saveSetting('pos_default_warehouse_id', '$id'));
}

/// Lets real I/O (database, logger) finish between frames.
Future<void> settle(WidgetTester tester, {bool Function()? until}) async {
  for (var i = 0; i < (until == null ? 15 : 300); i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
    if (until != null && until()) return;
  }
}

bool dialogOpen<T extends Widget>() => find.byType(T).evaluate().isNotEmpty;

int? warehouseValue(WidgetTester tester) => tester
    .widget<DropdownButton<int?>>(find.byType(DropdownButton<int?>))
    .value;

/// Drains toast timers before the test ends.
Future<void> finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}
