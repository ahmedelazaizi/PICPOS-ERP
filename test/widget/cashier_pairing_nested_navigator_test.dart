import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('cashier branch selection closes dialog and issues pos code',
      (tester) async {
    String? issuedKind;
    int? issuedBranch;
    await tester.pumpWidget(MaterialApp(
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (pageContext) => Scaffold(
            body: Builder(
              builder: (pageContext) => FilledButton(
                key: const Key('cd_pair'),
                onPressed: () async {
                  final branchId = await showDialog<int>(
                    context: pageContext,
                    builder: (dialogContext) => SimpleDialog(
                      title: const Text('Choose cashier branch'),
                      children: [
                        SimpleDialogOption(
                          key: const Key('cd_branch_7'),
                          onPressed: () => Navigator.pop(dialogContext, 7),
                          child: const Text('Main branch'),
                        ),
                      ],
                    ),
                  );
                  if (branchId == null) return;
                  issuedKind = 'pos';
                  issuedBranch = branchId;
                  await showDialog<void>(
                    context: pageContext,
                    builder: (_) => AlertDialog(
                      title: Text('Cashier pairing code for branch $branchId'),
                    ),
                  );
                },
                child: const Text('Pair cashier'),
              ),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('cd_pair')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cd_branch_7')), findsOneWidget);

    await tester.tap(find.byKey(const Key('cd_branch_7')));
    await tester.pumpAndSettle();

    expect(find.text('Choose cashier branch'), findsNothing);
    expect(find.byKey(const Key('cd_pair')), findsOneWidget);
    expect(issuedKind, 'pos');
    expect(issuedBranch, 7);
    expect(find.text('Cashier pairing code for branch 7'), findsOneWidget);
  });
}
