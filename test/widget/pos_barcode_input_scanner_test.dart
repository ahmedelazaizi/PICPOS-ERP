import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/data/providers/barcode_index_provider.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_barcode_input.dart';

class _StaticPos extends PosController {
  @override
  PosState build() => const PosState();
}

Future<void> _burst(WidgetTester tester, String barcode) async {
  for (final character in barcode.split('')) {
    final key = LogicalKeyboardKey.findKeyByKeyId(character.codeUnitAt(0))!;
    await tester.sendKeyEvent(key, character: character);
    await tester.pump(const Duration(milliseconds: 5));
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
}

void main() {
  late TextEditingController scannerText;
  late FocusNode scannerFocus;
  late FocusNode neutralFocus;
  late FocusNode otherFocus;
  late List<String> scans;

  setUp(() {
    scannerText = TextEditingController();
    scannerFocus = FocusNode();
    neutralFocus = FocusNode();
    otherFocus = FocusNode();
    scans = [];
  });

  tearDown(() {
    scannerText.dispose();
    scannerFocus.dispose();
    neutralFocus.dispose();
    otherFocus.dispose();
  });

  Future<void> mount(
    WidgetTester tester, {
    Future<void> Function(String)? lookup,
    bool Function(String)? isName,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          posControllerProvider.overrideWith(_StaticPos.new),
          productBarcodeIndexProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PosBarcodeInput(
                  controller: scannerText,
                  focusNode: scannerFocus,
                  isName: isName,
                  onSubmitted:
                      lookup ??
                      (String barcode) {
                        scans.add(barcode);
                      },
                ),
                TextField(focusNode: otherFocus),
                Focus(focusNode: neutralFocus, child: const Text('neutral')),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('close'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('dialog'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    neutralFocus.requestFocus();
    await tester.pump();
  }

  testWidgets(
    'neutral-focus HID bursts resolve correct products once per scan',
    (tester) async {
      final catalog = ProductBarcodeIndex<int>()
        ..refresh([1, 2], (id) => ['123$id']);
      final quantities = <int, int>{};
      await mount(
        tester,
        lookup: (barcode) async {
          final id = catalog.lookup(barcode)!;
          quantities.update(id, (quantity) => quantity + 1, ifAbsent: () => 1);
        },
      );
      await _burst(tester, '1231');
      await _burst(tester, '1231');
      await _burst(tester, '1232');
      await tester.pump();
      expect(quantities, {1: 2, 2: 1});
      expect(scannerText.text, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'slow lookup cannot swallow ten new bursts or clear their prefixes',
    (tester) async {
      final firstLookup = Completer<void>();
      await mount(
        tester,
        lookup: (barcode) async {
          await firstLookup.future;
          scans.add(barcode);
        },
      );
      for (var i = 0; i < 10; i++) {
        await _burst(tester, '${1000 + i}');
      }
      expect(scans, isEmpty);
      scannerText.text = 'next-prefix';
      firstLookup.complete();
      await tester.pump();
      expect(scans, List.generate(10, (i) => '${1000 + i}'));
      expect(scannerText.text, 'next-prefix');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'other text input and open dialogs are not hijacked; close restores capture',
    (tester) async {
      await mount(tester);
      otherFocus.requestFocus();
      await tester.pump();
      await _burst(tester, '1234');
      expect(scans, isEmpty);
      expect(otherFocus.hasFocus, isTrue);
      await tester.tap(find.text('dialog'));
      await tester.pumpAndSettle();
      await _burst(tester, '5678');
      expect(scans, isEmpty);
      await tester.tap(find.text('close'));
      await tester.pumpAndSettle();
      neutralFocus.requestFocus();
      await tester.pump();
      await _burst(tester, '9012');
      await tester.pump();
      expect(scans, ['9012']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final gapMs in [5, 200]) {
    testWidgets(
      'idle capture distinguishes ${gapMs}ms key timing from human typing',
      (tester) async {
        await mount(tester);
        const barcode = '1234567890123';
        for (final character in barcode.split('')) {
          await tester.sendKeyEvent(
            LogicalKeyboardKey.findKeyByKeyId(character.codeUnitAt(0))!,
            character: character,
          );
          await tester.pump(Duration(milliseconds: gapMs));
        }
        await tester.pump(const Duration(milliseconds: 100));
        expect(scans, gapMs == 5 ? [barcode] : isEmpty);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('a busy frame preserves the next burst after an expired gap', (
    tester,
  ) async {
    await mount(tester);
    void send(String character, int milliseconds) {
      final key = LogicalKeyboardKey.findKeyByKeyId(character.codeUnitAt(0))!;
      final stamp = Duration(milliseconds: milliseconds);
      HardwareKeyboard.instance.handleKeyEvent(
        KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.digit1,
          logicalKey: key,
          character: character,
          timeStamp: stamp,
        ),
      );
      HardwareKeyboard.instance.handleKeyEvent(
        KeyUpEvent(
          physicalKey: PhysicalKeyboardKey.digit1,
          logicalKey: key,
          timeStamp: stamp,
        ),
      );
    }

    for (var i = 0; i < 4; i++) {
      send('1234'[i], i * 5);
    }
    // Deliberately deliver the next keys before allowing the idle timer to run.
    for (var i = 0; i < 4; i++) {
      send('5678'[i], 100 + i * 5);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(scans, ['1234', '5678']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('focused Tab suffix submits without moving to another field', (
    tester,
  ) async {
    await mount(tester);
    scannerFocus.requestFocus();
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '1234567890123');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(scans, ['1234567890123']);
    expect(scannerFocus.hasFocus, isTrue);
    expect(scannerText.text, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('platform submit clears once and leaves the next prefix intact', (
    tester,
  ) async {
    await mount(tester);
    final field = find.byType(TextField).first;
    await tester.enterText(field, '001234');
    final platformSubmit = tester.widget<TextField>(field).onSubmitted!;
    await tester.testTextInput.receiveAction(TextInputAction.done);
    platformSubmit('001234');
    await tester.pump();
    expect(scans, ['001234']);
    expect(scannerText.text, isEmpty);
    await tester.enterText(field, 'next');
    platformSubmit('001234');
    await tester.pump();
    expect(scans, ['001234']);
    expect(scannerText.text, 'next');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a typed name keeps its spaces, a code loses them', (
    tester,
  ) async {
    await mount(tester, isName: (text) => text.contains('A'));
    final field = find.byType(TextField).first;
    for (final text in ['item A2', '12 34']) {
      await tester.enterText(field, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }
    expect(scans, ['item A2', '1234']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'embedded CR LF Tab separates scans and retains unfinished input',
    (tester) async {
      await mount(tester);
      scannerFocus.requestFocus();
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, '1234\r\n5678\t90');
      await tester.pump();
      expect(scans, ['1234', '5678']);
      expect(scannerText.text, '90');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
