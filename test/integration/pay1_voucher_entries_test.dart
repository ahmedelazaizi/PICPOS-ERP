// PAY-1: every screen that takes money from a customer or pays a supplier
// settles invoices. Real screens over a real in-memory database.
import 'dart:async';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/parties_picpos/screens/parties_picpos_screen.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/screens/payment_voucher_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/screens/receipt_voucher_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/voucher_sources.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';

import '../helpers/recording_main.dart';
import '../scenarios/scenario_world.dart';

class _AccountingOptions implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  Future<List<Account>> getAllAccounts() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true,
      userWithRole: UserWithRole(
        user: User(
            id: userId,
            username: 'scenario_user',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026),
            rowVersion: 1),
      ));
}

Future<void> _beat(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

/// Runs [work] on the database while the screens keep pumping: a query that
/// waits for a transaction the screen holds would otherwise never finish.
Future<T> _pumped<T>(WidgetTester tester, Future<T> Function() work) async {
  T? result;
  Object? failure;
  var done = false;
  await tester.runAsync(() async {
    unawaited(work()
        .then<void>((v) => result = v, onError: (Object e) => failure = e)
        .whenComplete(() => done = true));
  });
  for (var i = 0; i < 1500 && !done; i++) {
    await _beat(tester, 1);
  }
  expect(done, isTrue, reason: 'the database did not answer');
  if (failure != null) throw failure!;
  return result as T;
}

/// A party with an older invoice of 300 and a newer one of 400.
typedef _Debt = ({Party party, int older, int newer});

class _Shop {
  _Shop(this.tester, this.world);
  final WidgetTester tester;
  final ScenarioWorld world;
  ProviderContainer? _container;
  AppDatabase get db => world.db;

  static Future<_Shop> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1700, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return _pumped(tester, () async {
      final world = await ScenarioWorld.create();
      await world.grant(PermissionCodes.purchasesCostEdit);
      await world.grant(PermissionCodes.treasuryReceiptsCreate);
      await world.grant(PermissionCodes.treasuryPaymentsCreate);
      await world.db.adjustSafeBalance(world.cashSafeId, 9000);
      return _Shop(tester, world);
    });
  }

  Future<void> beat([int count = 25]) => _beat(tester, count);

  Future<T> onDb<T>(Future<T> Function() work) => _pumped(tester, work);

  Future<_Debt> debt({required bool supplier}) => onDb(() async {
      final product = await world.addProduct('P', price: 100, cost: 60, stock: 50);
      final now = DateTime.now();
      final id = supplier
          ? await world.addSupplier('مورد الشمال')
          : await world.addCustomer('عميل الجنوب');
      Future<int> invoice(double units, DateTime at) async => supplier
          ? await world.container
              .read(purchasesRepositoryProvider)
              .createInvoice(CreatePurchaseInvoiceParams(
                supplierId: id,
                warehouseId: world.warehouseId,
                paid: 0,
                paymentMethod: 'credit',
                userId: world.userId,
                items: [
                  PurchaseItemParams(
                      productId: product,
                      quantity: units,
                      unitCost: 100,
                      salePrice: 0,
                      taxRate: 0,
                      taxAmount: 0),
                ],
              ))
          : (await world.sell([world.line(product, units, 100)],
                  customerId: id, method: 'credit', date: at))
              .invoiceId!;
      final older = await invoice(3, now.subtract(const Duration(days: 3)));
      final newer = await invoice(4, now.subtract(const Duration(days: 1)));
      if (supplier) {
        await db.customStatement(
            'UPDATE purchase_invoices SET invoice_date = invoice_date - 259200 '
            'WHERE id = $older');
      }
      return (party: (await db.getPartyById(id))!, older: older, newer: newer);
    });

  Future<void> show(Widget screen, {bool client = false}) async {
    await tester.pumpWidget(const SizedBox.shrink());
    _container?.dispose();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith(
          (ref) => world.container.read(accountingServiceProvider)),
      accountingRepositoryProvider.overrideWithValue(_AccountingOptions()),
      authProvider.overrideWith(() => _SignedIn(world.userId)),
      isClientModeProvider.overrideWithValue(client),
      branchScopeProvider.overrideWith((ref) async => const BranchScope.fullAccess()),
      activeBranchIdProvider.overrideWith((ref) async => null),
      userAccessibleBranchesProvider.overrideWith((ref) async => const []),
      voucherAccountOptionsProvider.overrideWith((ref) async => const []),
      scopedSafesProvider.overrideWith((ref) => Stream.value([
            SafeData(
                id: world.cashSafeId,
                name: 'الصندوق',
                safeType: 'cash',
                balance: 9000,
                isDefault: true,
                isActive: true),
          ])),
      currentUserPermissionsProvider.overrideWith((ref) async => const [
            'treasury_view',
            PermissionCodes.treasuryReceiptsCreate,
            PermissionCodes.treasuryPaymentsCreate,
            PermissionCodes.customersView,
            PermissionCodes.suppliersView,
          ]),
    ]);
    _container = container;
    container.listen(scopedSafesProvider, (_, _) {});
    container.listen(currentUserPermissionsProvider, (_, _) {});
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('ar')],
        locale: const Locale('ar'),
        home: Scaffold(body: screen),
      ),
    ));
    await beat();
  }

  /// A button that opens [dialog], the way the treasury screen does.
  Future<void> showDialogOf(Widget dialog, {bool client = false}) async {
    await show(
        Builder(
            builder: (context) => TextButton(
                onPressed: () =>
                    showDialog<void>(context: context, builder: (_) => dialog),
                child: const Text('افتح'))),
        client: client);
    await tester.tap(find.text('افتح'));
    await beat();
  }

  Finder field(bool supplier, int invoiceId) => find.byKey(
      Key('voucher_alloc_${supplier ? 'purchase' : 'sales'}#$invoiceId'));

  double allocated(bool supplier, int invoiceId) =>
      double.tryParse(tester
          .widget<TextField>(field(supplier, invoiceId))
          .controller!
          .text) ??
      0;

  Future<void> amountInDialog(String amount) async {
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), amount);
    await beat(40);
  }

  Future<void> tapText(String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await beat(70);
  }

  Future<(double, String)> invoice(bool supplier, int id) => onDb(() async {
        final r = await db.customSelect(
            'SELECT paid, status FROM '
            '${supplier ? 'purchase_invoices' : 'sales_invoices'} WHERE id = ?',
            variables: [Variable<int>(id)]).getSingle();
        return ((r.data['paid'] as num).toDouble(), r.data['status'] as String);
      });

  Future<void> expectPaid(bool supplier, _Debt d,
      {required (double, String) older,
      required (double, String) newer,
      required double balance}) async {
    expect(await invoice(supplier, d.older), older, reason: 'older invoice');
    expect(await invoice(supplier, d.newer), newer, reason: 'newer invoice');
    expect(await onDb(() => world.partyBalance(d.party.id)),
        closeTo(balance, 0.001));
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    _container?.dispose();
    await onDb(world.dispose);
  }
}

typedef _Scenario = Future<void> Function(WidgetTester tester, _Shop s);

void main() {
  final scenarios = <String, _Scenario>{};
  void scenario(String name, _Scenario run) => scenarios[name] = run;

  for (final supplier in [false, true]) {
    final side = supplier ? 'supplier' : 'customer';

    scenario('$side, treasury dialog: oldest first, excess is announced', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      await s.showDialogOf(supplier
          ? PaymentVoucherDialogPicpos(initialParty: d.party)
          : ReceiptVoucherDialogPicpos(initialParty: d.party));
      await s.amountInDialog('350');
      expect(s.field(supplier, d.older), findsOneWidget);
      expect((s.allocated(supplier, d.older), s.allocated(supplier, d.newer)),
          (300, 50));
      expect(find.byKey(const Key('voucher_allocation_on_account')), findsNothing);
      await s.amountInDialog('900');
      expect(find.text('غير مخصَّص: 200.000'), findsOneWidget);
      expect(find.byKey(const Key('voucher_allocation_on_account')), findsOneWidget);
      await s.tapText('حفظ');
      await s.expectPaid(supplier, d,
          older: (300, 'paid'), newer: (400, 'paid'), balance: -200);
    });

    scenario('$side, statement: the row button settles its own invoice', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      await s.show(PartyStatementPicposScreen(
          partyId: d.party.id, partyName: d.party.name, isSupplier: supplier));
      await s.tapText(supplier ? 'المستحق والاستحقاق' : 'أعمار الدين');
      final button = find.text(supplier ? 'سداد' : 'تحصيل');
      expect(button, findsNWidgets(2));
      // Rows are ordered by due date: the last one is the newer invoice.
      await tester.ensureVisible(button.last);
      await tester.tap(button.last);
      await s.beat();
      await s.amountInDialog('400');
      await s.tapText('حفظ');
      await s.expectPaid(supplier, d,
          older: (0, 'pending'), newer: (400, 'paid'), balance: 300);
      expect(button, findsOneWidget, reason: 'the open tab dropped the row');

      // A voucher saved elsewhere reaches the open statement too.
      await s.onDb(() => supplier
          ? s.db.addPurchasePayment(
              invoiceId: d.older, amount: 300, userId: s.world.userId)
          : s.db.addSalesPayment(
              invoiceId: d.older, amount: 300, userId: s.world.userId));
      await s.beat(40);
      expect(button, findsNothing, reason: 'nothing is open any more');
    });

    scenario('$side, parties list: the voucher button allocates', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      await s.show(supplier
          ? const PartiesPicposScreen.suppliers()
          : const PartiesPicposScreen.customers());
      final card = find.ancestor(
          of: find.text(d.party.name), matching: find.byType(Column));
      final more = find.descendant(
          of: card, matching: find.byKey(const Key('party-more')));
      await tester.tap(more.first);
      await s.beat();
      await tester.tap(find.text('سند مالي'));
      await s.beat();
      await s.amountInDialog('300');
      expect(s.field(supplier, d.older), findsOneWidget);
      await s.tapText('حفظ');
      await s.expectPaid(supplier, d,
          older: (300, 'paid'), newer: (0, 'pending'), balance: 400);
    });

    scenario('$side, full voucher screen: allocated without being asked', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      await s.show(supplier
          ? const PaymentVoucherPicposScreen()
          : const ReceiptVoucherPicposScreen());
      await tester.tap(find.byKey(const Key('voucher_party')));
      await s.beat();
      await tester.tap(find.text(d.party.name).last);
      await s.beat();
      await tester.enterText(find.byKey(const Key('voucher_amount')), '500');
      await s.beat();
      await s.tapText('مراجعة واعتماد');
      await s.expectPaid(supplier, d,
          older: (300, 'paid'), newer: (200, 'partial'), balance: 200);
    });

    scenario('$side, saved but not allocated: the voucher is still in the activity log', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      final action = supplier ? 'expense' : 'receipt';
      Future<int> logged() => s.onDb(() async => (await (s.db
                  .select(s.db.activityLogs)
                ..where((l) => l.action.equals(action)))
              .get())
          .length);
      expect(await logged(), 0);
      // Another device settles the invoices between the check and the write.
      await s.onDb(() => s.db.customStatement(
          'CREATE TRIGGER fix40_refuse BEFORE INSERT ON payment_allocations '
          "BEGIN SELECT RAISE(ABORT, 'settled elsewhere'); END"));
      await s.showDialogOf(supplier
          ? PaymentVoucherDialogPicpos(initialParty: d.party)
          : ReceiptVoucherDialogPicpos(initialParty: d.party));
      await s.amountInDialog('300');
      await s.tapText('حفظ');
      expect(find.textContaining('حُفظ السند لكن تعذّر توزيع الفواتير'),
          findsOneWidget);
      await s.expectPaid(supplier, d,
          older: (0, 'pending'), newer: (0, 'pending'), balance: 400);
      expect(await logged(), 1);
    });

    // LAN-1: the main settles; this device shows the allocation and sends it.
    scenario('$side, network client: the main is asked to settle, nothing is settled here', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      final main = RecordingMain();
      await s.onDb(main.start);
      HttpOverrides.global = null;
      main.connect(s.db);
      Future<void> expectSentOnly(String path) async {
        final (sentTo, body) = main.allocated;
        expect((sentTo, body['amount']), (path, 300));
        final row = (body['allocations'] as List).single as Map;
        final gid = await s.onDb(() async => supplier
            ? (await s.db.getPurchaseInvoiceById(d.older))!.globalId
            : (await s.db.getSalesInvoiceById(d.older))!.globalId);
        expect((row['invoiceGlobalId'], row['amount']), (gid, 300));
        expect(row.containsKey('invoiceId'), isFalse);
        await s.expectPaid(supplier, d,
            older: (0, 'pending'), newer: (0, 'pending'), balance: 700);
        expect(await s.onDb(() => s.db.select(s.db.payments).get()), isEmpty);
        expect(await s.onDb(() => s.db.select(s.db.paymentAllocations).get()),
            isEmpty);
        main.posted.clear();
      }

      try {
        await s.showDialogOf(
            supplier
                ? PaymentVoucherDialogPicpos(initialParty: d.party)
                : ReceiptVoucherDialogPicpos(initialParty: d.party),
            client: true);
        await s.amountInDialog('300');
        expect((s.allocated(supplier, d.older), s.allocated(supplier, d.newer)),
            (300, 0));
        expect(find.byKey(const Key('voucher_on_account_notice')), findsNothing);
        await s.tapText('حفظ');
        await expectSentOnly(supplier ? '/api/expenses' : '/api/receipts');

        await s.show(
            supplier
                ? const PaymentVoucherPicposScreen()
                : const ReceiptVoucherPicposScreen(),
            client: true);
        await tester.tap(find.byKey(const Key('voucher_party')));
        await s.beat();
        await tester.tap(find.text(d.party.name).last);
        await s.beat();
        await tester.enterText(find.byKey(const Key('voucher_amount')), '300');
        await s.beat();
        expect(find.byKey(const Key('voucher_on_account_notice')), findsNothing);
        await s.tapText('مراجعة واعتماد');
        await expectSentOnly(
            '/api/vouchers/${supplier ? 'payment' : 'receipt'}');
      } finally {
        RecordingMain.disconnect();
        await s.onDb(() => main.server.close(force: true));
      }
    });

    scenario('$side, cheque from the dialog: returning it reopens the debt', (tester, s) async {
      final d = await s.debt(supplier: supplier);
      await s.showDialogOf(supplier
          ? PaymentVoucherDialogPicpos(initialParty: d.party)
          : ReceiptVoucherDialogPicpos(initialParty: d.party));
      await tester.tap(find.text('شيك').first);
      await s.beat();
      await tester.enterText(
          find.widgetWithText(TextField, 'رقم الشيك'), 'CH-9');
      await s.amountInDialog('300');
      await s.tapText('حفظ');
      await s.expectPaid(supplier, d,
          older: (300, 'paid'), newer: (0, 'pending'), balance: 400);
      await s.onDb(() async {
        final paper = await s.db.select(s.db.commercialPapers).getSingle();
        await s.db.changePaperStatus(
            paperId: paper.id,
            newStatus: 'bounced',
            changedBy: s.world.userId);
      });
      await s.expectPaid(supplier, d,
          older: (0, 'pending'), newer: (0, 'pending'), balance: 700);
    });
  }

  // One test for all of them: a database booted by a second testWidgets of the
  // same file waits for futures left in the first one's fake clock, for ever.
  testWidgets('every entry that takes or pays money settles invoices',
      timeout: const Timeout(Duration(minutes: 12)), (tester) async {
    final failures = <String>[];
    for (final MapEntry(key: name, value: run) in scenarios.entries) {
      final s = await _Shop.open(tester);
      try {
        await run(tester, s);
      } catch (e) {
        failures.add('$name\n$e');
      }
      await s.close();
      final thrown = tester.takeException();
      if (thrown != null) failures.add('$name threw\n$thrown');
    }
    expect(failures, isEmpty, reason: failures.join('\n\n'));
  });
}
