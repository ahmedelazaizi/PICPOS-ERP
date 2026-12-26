// LAN-1: on a network client every screen that takes or pays money shows the
// open invoices and sends their allocation to the main device. Real screens
// over a real database; the main is an HTTP server that records what arrives.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/treasury_picpos/screens/payment_voucher_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/screens/receipt_voucher_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/voucher_sources.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/pos_receipt_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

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

/// Runs [work] while the screens keep pumping. Awaiting it inside `runAsync`
/// never finishes when it waits for something left in the fake clock: a
/// transaction the screen holds, or, for the second database of this file, the
/// start-up queue the first one is still in.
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

typedef _Debt = ({Party party, (int, String) older, (int, String) newer});

class _Device {
  _Device(this.tester, this.world, this.main);
  final WidgetTester tester;
  final ScenarioWorld world;
  final RecordingMain main;
  ProviderContainer? _container;
  AppDatabase get db => world.db;

  static Future<_Device> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1700, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return _pumped(tester, () async {
      final main = RecordingMain();
      await main.start();
      final world = await ScenarioWorld.create();
      for (final code in [
        PermissionCodes.purchasesCostEdit,
        PermissionCodes.treasuryReceiptsCreate,
        PermissionCodes.treasuryPaymentsCreate,
        PermissionCodes.posCustomerReceipt,
      ]) {
        await world.grant(code);
      }
      await world.db.adjustSafeBalance(world.cashSafeId, 9000);
      return _Device(tester, world, main);
    });
  }

  Future<void> beat([int count = 25]) => _beat(tester, count);

  Future<T> onDb<T>(Future<T> Function() work) => _pumped(tester, work);

  /// Invoices of 300 and 400, the older first; then the device goes online.
  /// [currency] is the party's own.
  Future<_Debt> debt(
      {required bool supplier, String? currency, bool mirror = false}) async {
    final debt = await onDb(() async {
      final product =
          await world.addProduct('P', price: 100, cost: 60, stock: 50);
      final now = DateTime.now();
      final id = supplier
          ? await world.addSupplier('مورد الشمال')
          : await world.addCustomer('عميل الجنوب');
      Future<(int, String)> invoice(double units, int daysAgo) async {
        final invoiceId = supplier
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
                    customerId: id,
                    method: 'credit',
                    date: now.subtract(Duration(days: daysAgo))))
                .invoiceId!;
        final table = supplier ? 'purchase_invoices' : 'sales_invoices';
        if (supplier) {
          await db.customStatement('UPDATE $table SET invoice_date = '
              'invoice_date - ${daysAgo * 86400} WHERE id = $invoiceId');
        }
        final gid = (await db
                .customSelect('SELECT global_id FROM $table WHERE id = $invoiceId')
                .getSingle())
            .data['global_id'] as String;
        return (invoiceId, gid);
      }

      final older = await invoice(3, 3);
      final newer = await invoice(4, 1);
      if (currency != null) {
        await db.into(db.currencies).insert(CurrenciesCompanion.insert(
            code: currency, name: currency, symbol: currency));
        await db.customStatement('UPDATE parties SET currency_id = '
            "(SELECT id FROM currencies WHERE code = '$currency') "
            'WHERE id = $id');
      }
      return (party: (await db.getPartyById(id))!, older: older, newer: newer);
    });
    main.connect(db, mirror: mirror);
    return debt;
  }

  SafeData get safe => SafeData(
      id: world.cashSafeId,
      name: 'الصندوق',
      safeType: 'cash',
      balance: 9000,
      isDefault: true,
      isActive: true);

  Future<void> show(Widget screen) async {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith(
          (ref) => world.container.read(accountingServiceProvider)),
      accountingRepositoryProvider.overrideWithValue(_AccountingOptions()),
      authProvider.overrideWith(() => _SignedIn(world.userId)),
      isClientModeProvider.overrideWithValue(true),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      activeBranchIdProvider.overrideWith((ref) async => null),
      userAccessibleBranchesProvider.overrideWith((ref) async => const []),
      voucherAccountOptionsProvider.overrideWith((ref) async => const []),
      scopedSafesProvider.overrideWith((ref) => Stream.value([safe])),
      currentUserPermissionsProvider.overrideWith((ref) async => const [
            'treasury_view',
            PermissionCodes.treasuryReceiptsCreate,
            PermissionCodes.treasuryPaymentsCreate,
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

  Future<void> showDialogOf(Widget dialog) async {
    await show(Builder(
        builder: (context) => TextButton(
            onPressed: () =>
                showDialog<void>(context: context, builder: (_) => dialog),
            child: const Text('افتح'))));
    await tester.tap(find.text('افتح'));
    await beat();
  }

  Future<void> amount(String value) => fill('المبلغ', value);

  Future<void> fill(String label, String value) async {
    await tester.enterText(find.widgetWithText(TextField, label), value);
    await beat(40);
  }

  /// Taps save and waits for a message that contains [text].
  Future<void> saveAndRead(String text) async {
    await tester.ensureVisible(find.text('حفظ').last);
    await tester.tap(find.text('حفظ').last);
    var told = false;
    for (var i = 0; i < 100 && !told; i++) {
      await beat(1);
      told = find.textContaining(text).evaluate().isNotEmpty;
    }
    expect(told, isTrue, reason: text);
  }

  Future<void> tapText(String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await beat(80);
  }

  /// The request names both invoices by identity, oldest first, and the device
  /// itself settled nothing.
  Future<void> expectSent(String path, bool supplier, _Debt d,
      {double older = 300, double newer = 50}) async {
    final (sentTo, body) = main.allocated;
    expect(sentTo, path);
    final rows = (body['allocations'] as List).cast<Map<String, dynamic>>();
    expect([for (final r in rows) (r['invoiceGlobalId'], r['amount'])],
        [(d.older.$2, older), (d.newer.$2, newer)]);
    expect({for (final r in rows) r['invoiceType']},
        {supplier ? 'purchase' : 'sales'});
    expect(rows.first.containsKey('invoiceId'), isFalse);
    await onDb(() async {
      expect(await db.select(db.payments).get(), isEmpty);
      expect(
          await db.getInvoiceOpenRemaining(d.older.$1, supplier: supplier), 300);
    });
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
    _container?.dispose();
    RecordingMain.disconnect();
    await onDb(() async {
      await main.server.close(force: true);
      await world.dispose();
    });
  }
}

void main() {
  final scenarios = <String, Future<void> Function(_Device)>{};

  for (final supplier in [false, true]) {
    final side = supplier ? 'supplier' : 'customer';
    Widget dialog(_Debt d) => supplier
        ? PaymentVoucherDialogPicpos(initialParty: d.party)
        : ReceiptVoucherDialogPicpos(initialParty: d.party);
    final path = supplier ? '/api/expenses' : '/api/receipts';
    final discountLabel =
        'خصم معجل دفع (${supplier ? 'Discount Received' : 'Settlement Discount'})';

    scenarios['$side, dialog'] = (s) async {
      final d = await s.debt(supplier: supplier);
      await s.showDialogOf(dialog(d));
      await s.amount('350');
      expect(find.byKey(const Key('voucher_on_account_notice')), findsNothing);
      await s.tapText('حفظ');
      await s.expectSent(path, supplier, d);
      expect(s.main.allocated.$2['globalId'], isNotEmpty);
      if (supplier) {
        final own = await s.onDb(() => s.db.select(s.db.safeTransactions).get());
        expect(own.where((t) => t.category == 'supplier_payment'), isEmpty);
      }
    };

    scenarios['$side, dialog: the main settled less'] = (s) async {
      s.main.applies = 100;
      final d = await s.debt(supplier: supplier);
      await s.showDialogOf(dialog(d));
      await s.amount('350');
      await s.saveAndRead('وُزّع على الفواتير 100.000 من 350.000');
    };

    // The receipt's amount is what the drawer got; the supplier's voucher pays
    // the amount in full and the discount comes on top.
    scenarios['$side, dialog: discount and currency reach the main'] = (s) async {
      final d = await s.debt(supplier: supplier, currency: 'QAX');
      await s.showDialogOf(dialog(d));
      await s.amount('350');
      await s.fill(discountLabel, '50');
      await s.fill('المبلغ الأجنبي', '175');
      await s.fill('سعر الدفع', '2');
      await s.tapText('حفظ');
      final (sentTo, body) = s.main.allocated;
      expect(sentTo, path);
      expect((body['amount'], body['discount']), (supplier ? 350 : 300, 50));
      expect(
          (body['currencyCode'], body['exchangeRate'], body['foreignAmount']),
          ('QAX', 2, 175));
      expect([for (final a in body['allocations'] as List) (a as Map)['amount']],
          supplier ? [300, 50] : [300]);
    };

    Future<void> fillScreen(_Device s, _Debt d) async {
      await s.show(supplier
          ? const PaymentVoucherPicposScreen()
          : const ReceiptVoucherPicposScreen());
      await s.tester.tap(find.byKey(const Key('voucher_party')));
      await s.beat();
      await s.tester.tap(find.text(d.party.name).last);
      await s.beat();
      await s.tester.enterText(find.byKey(const Key('voucher_amount')), '350');
      await s.beat();
    }

    final screenPath = '/api/vouchers/${supplier ? 'payment' : 'receipt'}';

    scenarios['$side, full screen'] = (s) async {
      final d = await s.debt(supplier: supplier);
      await fillScreen(s, d);
      await s.tapText('مراجعة واعتماد');
      await s.expectSent(screenPath, supplier, d);
    };

    // A mirror has no outbox: the operator sees an error, while the main may
    // have written the voucher. The same voucher sent again is the same voucher.
    scenarios['$side, mirror: a lost reply, then save again'] = (s) async {
      final d = await s.debt(supplier: supplier, mirror: true);
      s.main.loses.addAll([path, screenPath]);
      await s.showDialogOf(dialog(d));
      await s.amount('350');
      await s.tapText('حفظ');
      expect(find.byType(supplier
              ? PaymentVoucherDialogPicpos
              : ReceiptVoucherDialogPicpos),
          findsOneWidget);
      await s.tapText('حفظ');
      expect(s.main.sentTo(path).length, greaterThan(1));
      expect({for (final v in s.main.sentTo(path)) v['globalId']}, hasLength(1),
          reason: 'dialog');

      await fillScreen(s, d);
      await s.tapText('مراجعة واعتماد');
      await s.tapText('مراجعة واعتماد');
      expect(s.main.sentTo(screenPath).length, greaterThan(1));
      expect({for (final v in s.main.sentTo(screenPath)) v['globalId']},
          hasLength(1),
          reason: 'full screen');
    };

    scenarios['$side, cheque from the dialog'] = (s) async {
      final d = await s.debt(supplier: supplier);
      await s.showDialogOf(dialog(d));
      await s.tester.tap(find.text('شيك').first);
      await s.beat();
      await s.tester.enterText(
          find.widgetWithText(TextField, 'رقم الشيك'), 'CH-9');
      await s.amount('350');
      await s.tapText('حفظ');
      await s.expectSent(
          supplier ? '/api/commercial-papers' : '/api/vouchers/cheque-receipt',
          supplier,
          d);
    };
  }

  scenarios['supplier, cheque from the dialog: a discount is refused'] =
      (s) async {
    final d = await s.debt(supplier: true);
    await s.showDialogOf(PaymentVoucherDialogPicpos(initialParty: d.party));
    await s.tester.tap(find.text('شيك').first);
    await s.beat();
    await s.fill('رقم الشيك', 'CH-9');
    await s.amount('350');
    await s.fill('خصم معجل دفع (Discount Received)', '50');
    await s.saveAndRead('لا يُحفظ خصم مع سند صرف بشيك');
    expect(s.main.posted, isEmpty);
    expect(find.byType(PaymentVoucherDialogPicpos), findsOneWidget);
    final papers =
        await s.onDb(() => s.db.select(s.db.commercialPapers).get());
    expect(papers, isEmpty);
  };

  scenarios['mirror: a lost reply, then other data: the operator decides'] =
      (s) async {
    final d = await s.debt(supplier: false, mirror: true);
    s.main.loses.add('/api/receipts');
    await s.showDialogOf(ReceiptVoucherDialogPicpos(initialParty: d.party));
    await s.amount('350');
    await s.tapText('حفظ');
    final before = s.main.sentTo('/api/receipts').length;
    await s.amount('360');
    await s.tapText('حفظ');
    expect(find.text('السند السابق ربما سُجِّل'), findsOneWidget);
    await s.tapText('إلغاء');
    expect(s.main.sentTo('/api/receipts'), hasLength(before));
    await s.tapText('حفظ');
    await s.tapText('احفظ سنداً آخر');
    expect({for (final v in s.main.sentTo('/api/receipts')) v['globalId']},
        hasLength(2));
  };

  scenarios['supplier, a saved cheque the main refuses to allocate'] =
      (s) async {
    final d = await s.debt(supplier: true);
    final paper = await s.onDb(() => s.db.createCommercialPaper(
        paperNumber: 'SAVED-1',
        type: 'cheque',
        direction: 'issued',
        partyId: d.party.id,
        amount: 300,
        issueDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 30)),
        globalId: const Uuid().v7()));
    s.main.posted.clear();
    s.main.refuses['/api/commercial-papers/$paper/status'] =
        'User #5 lacks permission: commercial_papers_manage';
    await s.showDialogOf(PaymentVoucherDialogPicpos(initialParty: d.party));
    await s.tester.tap(find.text('شيك').first);
    await s.beat();
    await s.tester.tap(find.text('اختر من الشيكات المحفوظة'));
    await s.beat();
    await s.tester.tap(find.textContaining('SAVED-1').last);
    await s.beat(40);
    await s.saveAndRead('حُفظ السند لكن تعذّر توزيع الفواتير');
    expect(find.textContaining('commercial_papers_manage'), findsWidgets);
    expect(find.textContaining('تم حفظ سند الصرف بنجاح'), findsNothing);
  };

  scenarios['supplier, full screen: the second cheque refused, then saved'] =
      (s) async {
    final d = await s.debt(supplier: true);
    var refusals = 1;
    s.main.refusesIf = (path, body) =>
        path == '/api/commercial-papers' &&
        body['paperNumber'] == 'CH-2' &&
        refusals-- > 0;
    await s.show(const PaymentVoucherPicposScreen());
    await s.tester.tap(find.byKey(const Key('voucher_party')));
    await s.beat();
    await s.tester.tap(find.text(d.party.name).last);
    await s.beat();
    await s.tester.tap(find.byKey(const Key('voucher_method_check')));
    await s.beat();
    await s.tester.tap(find.byKey(const Key('voucher_add_cheque')));
    await s.beat();
    for (final (i, (number, amount)) in [('CH-1', '300'), ('CH-2', '200')].indexed) {
      Future<void> type(String label, String value) => s.tester.enterText(
          find.widgetWithText(TextField, label).at(i), value);
      await type('رقم الشيك', number);
      await type('المبلغ', amount);
      await s.beat();
      final due = find.widgetWithText(InputDecorator, 'اختر التاريخ').first;
      await s.tester.ensureVisible(due);
      await s.tester.tap(due);
      await s.beat();
      await s.tester.tap(find
          .descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextButton))
          .last);
      await s.beat();
    }
    Future<List<String>> saved() async => [
          for (final p
              in await s.onDb(() => s.db.select(s.db.commercialPapers).get()))
            p.paperNumber,
        ];
    await s.tapText('مراجعة واعتماد');
    expect(await saved(), ['CH-1']);
    await s.tapText('مراجعة واعتماد');
    expect(await saved(), ['CH-1', 'CH-2']);
    final sent = s.main.sentTo('/api/commercial-papers');
    expect({for (final p in sent) p['globalId']}, hasLength(2));
  };

  scenarios['an invoice still on its way: its voucher and cheque wait'] =
      (s) async {
    final d = await s.debt(supplier: false);
    final p = await s.onDb(() => s.db.insertParty(PartiesCompanion.insert(
        name: 'مورد', isCustomer: const Value(false), isSupplier: const Value(true))));
    final sale = s.main.holds['/api/sales'] = Completer<void>();
    await s.onDb(() async {
      // A slow main: the sale is not in the outbox, and has no answer either.
      final sending = ClientWriteInterceptor.submitSale(
          {'globalId': d.older.$2, 'items': <Map<String, dynamic>>[]});
      while (s.main.sentTo('/api/sales').isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final sent = await ClientVoucherInterceptor.submit(
          isReceipt: true,
          transfer: false,
          dialog: true,
          globalId: 'lan2-behind-sale',
          amount: 300,
          category: 'customer_payment',
          partyId: d.party.id,
          safeId: s.world.cashSafeId,
          allocations: [
            (invoiceType: 'sales', invoiceId: d.older.$1, amount: 300.0)
          ]);
      expect(sent!.queued, isTrue);
      expect(s.main.sentTo('/api/receipts'), isEmpty);
      sale.complete();
      await sending;

      // An issued cheque behind a purchase that waits in the outbox.
      final purchase = await s.db.into(s.db.purchaseInvoices).insert(
          PurchaseInvoicesCompanion.insert(
              invoiceNumber: 'LAN2-P',
              supplierId: p,
              warehouseId: s.world.warehouseId,
              invoiceDate: DateTime.now(),
              total: const Value(300),
              globalId: const Value('lan2-queued-purchase')));
      await s.db.addToSyncOutbox(
          tableName: 'purchases',
          recordId: 'lan2-queued-purchase',
          operation: 'insert',
          payload: {'globalId': 'lan2-queued-purchase'});
      await ClientWriteInterceptor.createCommercialPaper(
          paperNumber: 'LAN2-CH',
          type: 'cheque',
          direction: 'issued',
          partyId: p,
          amount: 300,
          issueDate: DateTime.now(),
          dueDate: DateTime.now(),
          globalId: 'lan2-paper',
          allocations: [
            (invoiceType: 'purchase', invoiceId: purchase, amount: 300.0)
          ]);
      expect(s.main.sentTo('/api/commercial-papers'), isEmpty);
      final waiting = await s.db.getPendingSyncItems();
      expect({for (final w in waiting) w.targetTable},
          {'vouchers', 'purchases', 'commercial_papers'});
    });
  };

  scenarios['quick sale'] = (s) async {
    final d = await s.debt(supplier: false);
    await s.showDialogOf(ReceiptVoucherDialogPicpos(
        initialParty: d.party,
        pos: ReceiptPosMode(userId: s.world.userId, drawer: s.safe)));
    await s.amount('350');
    await s.tapText('حفظ');
    await s.expectSent('/api/receipts', false, d);
    expect(s.main.allocated.$2['posReceipt'], isTrue);
  };

  // One test for all of them, as in pay1_voucher_entries_test.dart.
  testWidgets('every entry on a network client sends its allocation',
      timeout: const Timeout(Duration(minutes: 12)), (tester) async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final failures = <String>[];
    for (final MapEntry(key: name, value: run) in scenarios.entries) {
      final s = await _Device.open(tester);
      try {
        await run(s);
      } catch (e) {
        failures.add('$name\n$e\nposted: ${[for (final p in s.main.posted) p.$1]}');
      }
      await s.close();
      final thrown = tester.takeException();
      if (thrown != null) failures.add('$name threw\n$thrown');
    }
    expect(failures, isEmpty, reason: failures.join('\n\n'));
  });
}