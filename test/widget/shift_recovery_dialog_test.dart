import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/shift_recovery_dialog.dart';

void main() {
  testWidgets(
    'DEFECT-086 force close requires explicit count, shift and written reason',
    (tester) async {
      final shift = ShiftData(
        id: 7,
        userId: 2,
        startTime: DateTime(2026),
        openingBalance: 0,
        status: 'needs_reconciliation',
      );
      final closed = <(int, double, String)>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            recoverableShiftsProvider.overrideWith((ref) async => [shift]),
            shiftRecoveryFiguresProvider.overrideWith(
              (ref, id) async => const ShiftRecoveryFigures(
                opening: 0,
                receipts: 0,
                payments: 0,
                expected: 0,
              ),
            ),
            shiftRecoveryCloseProvider.overrideWithValue((
              shift,
              cash,
              reason,
            ) async {
              closed.add((shift.id, cash, reason));
            }),
          ],
          child: const MaterialApp(home: Scaffold(body: ShiftRecoveryDialog())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
      await tester.pumpAndSettle();
      expect(closed, isEmpty);
      await tester.tap(find.byType(DropdownButtonFormField<ShiftData>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#7 — المستخدم #2').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Drawer counted after re-pairing',
      );
      await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
      await tester.pumpAndSettle();
      expect(closed, isEmpty, reason: 'blank is not an explicit zero cash count');
      await tester.enterText(find.byType(TextFormField).at(1), '');
      await tester.enterText(find.byType(TextFormField).at(0), '0');
      await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
      await tester.pumpAndSettle();
      expect(
        closed,
        isEmpty,
        reason: 'zero is a count, but reason is still mandatory',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Drawer counted after re-pairing',
      );
      await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
      await tester.pumpAndSettle();
      expect(closed, [(7, 0.0, 'Drawer counted after re-pairing')]);
    },
  );
}
