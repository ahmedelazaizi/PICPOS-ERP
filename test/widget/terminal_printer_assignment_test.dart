import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart'
    show hasPermissionProvider;
import 'package:picpos_erp/data/providers/branch_scope_provider.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart'
    show branchListProvider;
import 'package:picpos_erp/data/providers/providers.dart' show databaseProvider;
import 'package:picpos_erp/presentation/settings_picpos/widgets/terminal_printer_assignment_dialog.dart';
import 'package:picpos_erp/services/printing/terminal_printer_assignment.dart';

void main() {
  testWidgets('assigns a branch terminal and clears it to branch default', (
    tester,
  ) async {
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();
    }

    final db = AppDatabase.forTesting();
    addTearDown(() => tester.runAsync(db.close));
    late List<Branche> branches;
    late int terminal;
    late int printer;
    await tester.runAsync(() async {
      branches = await db.select(db.branches).get();
      terminal = await db
          .into(db.posTerminals)
          .insert(
            PosTerminalsCompanion.insert(
              name: 'Counter A',
              deviceId: 'counter-a',
              branchId: branches.first.id,
            ),
          );
      printer = await db.insertPrinter(name: 'Labels', printerType: 'usb');
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          hasPermissionProvider.overrideWith((ref, code) async => true),
          branchScopeProvider.overrideWith(
            (ref) async => const BranchScope.fullAccess(),
          ),
          branchListProvider.overrideWith((ref) async => branches),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TerminalPrinterAssignmentDialog()),
        ),
      ),
    );
    await settle();
    expect(find.text('Counter A'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('terminal-printer-$terminal-null')));
    await settle();
    await tester.tap(find.text('Labels').last);
    await settle();
    expect(
      await tester.runAsync(() => db.terminalReceiptPrinterId(terminal)),
      printer,
    );
    await tester.tap(
      find.byKey(ValueKey('terminal-printer-$terminal-$printer')),
    );
    await settle();
    await tester.tap(find.text('افتراضي الفرع').last);
    await settle();
    expect(
      await tester.runAsync(() => db.terminalReceiptPrinterId(terminal)),
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}