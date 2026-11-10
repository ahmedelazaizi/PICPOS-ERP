// `showPrintDecisionIfAny` — the ONE helper every print entry point calls
// after `await print…`: shows the decision note once (non-blocking AppToast),
// then clears it; nothing when there is no note.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/print_decision_toast.dart';
import 'package:picpos_erp/services/printing/print_decision.dart';

PrintDecisionNote _note() => PrintDecisionNote.of(
  kind: PrintDecisionKind.paginatedBound,
  boundTemplateName: 'ثرمال ٨٠',
  usedTemplateName: 'ثرمال ٨٠',
  explicitBinding: true,
  target: 'sheet(297mm)',
);

Future<void> _pumpPrintButton(
  WidgetTester tester, {
  required Future<void> Function() fakePrint,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              await fakePrint(); // the awaited print call
              if (context.mounted) showPrintDecisionIfAny(context);
            },
            child: const Text('print'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(PrintDecisions.clear);
  tearDown(PrintDecisions.clear);

  testWidgets('shows the decision message once, then clears it', (
    tester,
  ) async {
    final note = _note();
    var prints = 0;
    await _pumpPrintButton(
      tester,
      // only the FIRST print takes a decision; the second one takes none
      fakePrint: () async {
        if (prints++ == 0) PrintDecisions.publish(note);
      },
    );

    await tester.tap(find.text('print'));
    await tester.pump(); // overlay inserted
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text(note.message), findsOneWidget);
    expect(PrintDecisions.last, isNull, reason: 'cleared after showing');

    // a second print with no new decision must not show it again
    await tester.pump(const Duration(seconds: 4)); // toast self-dismisses
    await tester.pumpAndSettle();
    expect(find.text(note.message), findsNothing);
    await tester.tap(find.text('print'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text(note.message), findsNothing);
  });

  testWidgets('no decision → no toast', (tester) async {
    await _pumpPrintButton(tester, fakePrint: () async {});
    await tester.tap(find.text('print'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byIcon(Icons.info_rounded), findsNothing);
    expect(PrintDecisions.last, isNull);
  });

  testWidgets('a stale note is still cleared when the screen is gone', (
    tester,
  ) async {
    PrintDecisions.publish(_note());
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            captured = c;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox()); // unmount
    showPrintDecisionIfAny(captured);
    expect(PrintDecisions.last, isNull);
    expect(tester.takeException(), isNull);
  });
}
