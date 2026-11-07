import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('branch selection closes root dialog and continues pairing',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (pageContext) => Scaffold(
            body: Builder(
              builder: (pageContext) => FilledButton(
                key: const Key('wd_pair'),
                onPressed: () async {
                  final branchId = await showDialog<int>(
                    context: pageContext,
                    builder: (dialogContext) => SimpleDialog(
                      children: [
                        SimpleDialogOption(
                          key: const Key('wd_branch_7'),
                          onPressed: () => Navigator.pop(dialogContext, 7),
                          child: const Text('Main branch'),
                        ),
                      ],
                    ),
                  );
                  if (branchId == null) return;
                  await showDialog<void>(
                    context: pageContext,
                    builder: (_) => AlertDialog(
                      title: Text('Pairing offer for branch $branchId'),
                    ),
                  );
                },
                child: const Text('Pair'),
              ),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('wd_pair')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wd_branch_7')), findsOneWidget);

    await tester.tap(find.byKey(const Key('wd_branch_7')));
    await tester.pumpAndSettle();

    expect(find.text('Main branch'), findsNothing);
    expect(find.byKey(const Key('wd_pair')), findsOneWidget);
    expect(find.text('Pairing offer for branch 7'), findsOneWidget);
  });
}
