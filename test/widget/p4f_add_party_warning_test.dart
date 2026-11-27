import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/party_name_search_provider.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart';
import 'package:picpos_erp/presentation/screens/parties/providers/party_groups_controller.dart';

class _Parties implements IPartiesRepository {
  int inserts = 0;
  @override
  Future<int> insertParty(PartiesCompanion party) async => ++inserts;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Accounts implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('008: duplicate confirmation saves, cancellation does not', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parties = _Parties();
    final db = AppDatabase.forTesting();
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    await tester.pumpWidget(ProviderScope(overrides: [
      databaseProvider.overrideWithValue(db),
      partiesRepositoryProvider.overrideWithValue(parties),
      accountingRepositoryProvider.overrideWithValue(_Accounts()),
      allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
      activePartyGroupsProvider.overrideWith((ref) => Stream.value(const [])),
      partyNameMatchesProvider.overrideWith((ref, name) async => [
        const PartyNameMatch(id: 1, name: 'أحمد', isCustomer: false,
          isSupplier: true, accountCode: '2111-00001', balance: 1, phone: null),
      ]),
    ], child: MaterialApp(home: Consumer(builder: (context, ref, _) => Scaffold(
      body: TextButton(onPressed: () => showAddPartyDialogPicpos(context, ref,
          initialName: 'احمد'), child: const Text('open')),
    )))));
    await tester.tap(find.text('open'));
    for (var i = 0; i < 6; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
    await _frames(tester);
    expect(find.text('حفظ كطرف جديد'), findsOneWidget);
    await tester.tap(find.text('إلغاء').last);
    await _frames(tester);
    expect(parties.inserts, 0);
    await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
    await _frames(tester);
    await tester.tap(find.text('حفظ كطرف جديد'));
    await _frames(tester);
    expect(parties.inserts, 1);
    // Drain timers owned by the in-memory DB/streams before invariants run.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
    await tester.pump(const Duration(seconds: 5));
  });
}
