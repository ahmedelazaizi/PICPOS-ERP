import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/settings/pairing_terminal_picker.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';

const _terminals = [
  PairingTerminalChoice(
    id: 4,
    name: 'Counter A',
    branchId: 1,
    printerId: 2,
    printerName: 'Counter A thermal',
  ),
  PairingTerminalChoice(id: 5, name: 'Counter B', branchId: 1),
];

Future<List<PairingTerminalChoice>> _load(int branchId) async {
  expect(branchId, 1);
  return _terminals;
}

void main() {
  testWidgets('lists the branch terminals with their printers; automatic by default', (tester) async {
    final picked = <int?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PairingTerminalPicker(branchId: 1, loader: _load, onChanged: picked.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Counter A'), findsOneWidget);
    expect(find.text('Counter B'), findsOneWidget);
    expect(find.textContaining('Counter A thermal'), findsOneWidget);
    expect(find.byKey(const Key('pairing_terminal_auto')), findsOneWidget);
    expect(picked, isEmpty);

    await tester.tap(find.byKey(const Key('pairing_terminal_5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_terminal_4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_terminal_auto')));
    await tester.pumpAndSettle();
    expect(picked, [5, 4, null]);
  });

  testWidgets('show: confirm returns the chosen terminal, cancel returns null', (tester) async {
    PairingTerminalPick? result;
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await PairingTerminalPicker.show(context, branchId: 1, loader: _load);
              done = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_terminal_4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_terminal_confirm')));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result?.terminalId, 4);

    done = false;
    result = null;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isNull);
  });

  testWidgets('show: a branch without terminals resolves to automatic with no dialog', (tester) async {
    PairingTerminalPick? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await PairingTerminalPicker.show(
                context,
                branchId: 1,
                loader: (_) async => const [],
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, isNotNull);
    expect(result!.terminalId, isNull);
  });
}
