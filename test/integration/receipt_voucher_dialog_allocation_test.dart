import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';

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
  AuthState build() => AuthState(isAuthenticated: true, userWithRole: UserWithRole(
    user: User(id: userId, username: 'scenario_user', passwordHash: '',
      passwordSalt: '', displayName: 'كاشير', defaultScreen: '0',
      isLocked: false, isActive: true, discountLimitIsPercent: true,
      forcePasswordChange: false, createdAt: DateTime(2026), rowVersion: 1),
  ));
}

void main() {
  testWidgets('defect 392: dialog receipt pays invoice with one cash/customer journal', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ScenarioWorld world;
    late int customerId;
    late int invoiceId;
    late Party customer;
    late int journalsBefore;
    late int safeTransactionsBefore;
    late int olderInvoiceId;
    late int newerInvoiceId;
    await tester.runAsync(() async {
      world = await ScenarioWorld.create();
      customerId = await world.addCustomer('Allocation customer');
      final product = await world.addProduct('Allocation product', price: 5, cost: 1, stock: 4);
      final sale = await world.sell([world.line(product, 1, 5)], customerId: customerId, method: 'credit');
      invoiceId = sale.invoiceId!;
      customer = (await world.db.getPartyById(customerId))!;
      journalsBefore = (await world.db.select(world.db.journalEntries).get()).length;
      safeTransactionsBefore = (await world.db.select(world.db.safeTransactions).get()).length;
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(world.db),
      accountingServiceProvider.overrideWith((ref) => world.container.read(accountingServiceProvider)),
      accountingRepositoryProvider.overrideWithValue(_AccountingOptions()),
      authProvider.overrideWith(() => _SignedIn(world.userId)),
      isClientModeProvider.overrideWithValue(false),
      allPartiesProvider.overrideWith((ref) => Stream.value([customer])),
      scopedSafesProvider.overrideWith((ref) => Stream.value([
        SafeData(id: world.cashSafeId, name: 'الصندوق', safeType: 'cash',
            balance: 0, isDefault: true, isActive: true),
      ])),
      currentUserPermissionsProvider.overrideWith((ref) async => const ['treasury_view']),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate],
        supportedLocales: const [Locale('ar')], locale: const Locale('ar'),
        home: Builder(builder: (context) => Scaffold(body: TextButton(
          onPressed: () => showDialog<void>(context: context,
            builder: (_) => ReceiptVoucherDialogPicpos(initialParty: customer)),
          child: const Text('افتح'),
        ))),
      ),
    ));
    Future<void> beat([int count = 20]) async {
      for (var i = 0; i < count; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }
    await beat();
    await tester.tap(find.text('افتح'));
    await beat();
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '5');
    await beat(40);
    expect(find.byKey(Key('voucher_alloc_sales#$invoiceId')), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(Key('voucher_alloc_sales#$invoiceId'))).controller!.text, '5.000');
    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await beat();
    await tester.tap(find.text('الصندوق').last);
    await beat();
    await tester.tap(find.text('حفظ'));
    await beat(100);
    expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
    await tester.runAsync(() async {
      final invoice = (await world.db.getSalesInvoiceById(invoiceId))!;
      expect(invoice.paid, closeTo(5, 0.0001));
      expect(invoice.status, 'paid');
      final summary = await world.db.getSalesInvoiceSummary(
          from: DateTime.now().subtract(const Duration(days: 1)),
          to: DateTime.now().add(const Duration(days: 1)));
      expect(summary.totalRemaining, closeTo(0, 0.0001));
      final journals = await world.db.select(world.db.journalEntries).get();
      final safeTransactions = await world.db.select(world.db.safeTransactions).get();
      expect(journals.length - journalsBefore, 1);
      expect(safeTransactions.length - safeTransactionsBefore, 1);
      final receipt = safeTransactions.last;
      final lines = await world.linesOf('receipt_voucher', receipt.id);
      final cashSafe = (await world.db.getSafeById(world.cashSafeId))!;
      final cashAccount = (await world.db.getAccountById(cashSafe.linkedAccountId!))!;
      final customerAccount = (await world.db.getAccountById(customer.accountId!))!;
      expect(lines.where((line) => line['code'] == cashAccount.code && (line['debit'] as num) == 5), hasLength(1));
      expect(lines.where((line) => line['code'] == customerAccount.code && (line['credit'] as num) == 5), hasLength(1));
      expect(lines, hasLength(2));
      expect(await world.partyBalance(customerId), closeTo(0, 0.0001));
      final olderProduct = await world.addProduct('Manual allocation old', price: 3, cost: 1, stock: 2);
      final newerProduct = await world.addProduct('Manual allocation new', price: 4, cost: 1, stock: 2);
      olderInvoiceId = (await world.sell([world.line(olderProduct, 1, 3)], customerId: customerId, method: 'credit')).invoiceId!;
      newerInvoiceId = (await world.sell([world.line(newerProduct, 1, 4)], customerId: customerId, method: 'credit')).invoiceId!;
    });
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(find.text('افتح'));
    await beat();
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '5');
    await beat(40);
    await tester.enterText(find.byKey(Key('voucher_alloc_sales#$olderInvoiceId')), '1');
    await tester.enterText(find.byKey(Key('voucher_alloc_sales#$newerInvoiceId')), '4');
    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await beat();
    await tester.tap(find.text('الصندوق').last);
    await beat();
    await tester.tap(find.text('حفظ'));
    await beat(100);
    expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
    await tester.runAsync(() async {
      expect((await world.db.getSalesInvoiceById(olderInvoiceId))!.paid, closeTo(1, 0.0001));
      expect((await world.db.getSalesInvoiceById(newerInvoiceId))!.paid, closeTo(4, 0.0001));
      expect(await world.partyBalance(customerId), closeTo(2, 0.0001));
      expect((await world.db.select(world.db.safeTransactions).get()).length - safeTransactionsBefore, 2);
      await world.dispose();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
