// LAN-1: on a network client every screen that takes or pays money shows the
// open invoices and sends their allocation to the main device. Real screens
// over a real database; the main is an HTTP server that records what arrives.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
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
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/pos_receipt_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// The main device: accepts everything and settles [applies] of each request
/// (all of it by default).
class _Main {
  late HttpServer server;
  final posted = <(String path, Map<String, dynamic> body)>[];
  double? applies;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (req.method != 'POST') {
        req.response.statusCode = 404;
        return req.response.close();
      }
      final body = jsonDecode(text) as Map<String, dynamic>;
      posted.add((req.uri.path, body));
      final asked = [
        for (final a in body['allocations'] as List? ?? const [])
          ((a as Map)['amount'] as num).toDouble(),
      ].fold(0.0, (s, a) => s + a);
      final applied = applies ?? asked;
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'success': true,
          'serverId': 1,
          if (body['allocations'] != null)
            'allocation': {
              'requested': asked,
              'applied': applied,
              'onAccount': asked - applied,
              'skipped': const [],
            },
        }));
      await req.response.close();
    }));
  }

  /// The one request that carried invoices.
  (String, Map<String, dynamic>) get allocated =>
      posted.singleWhere((r) => r.$2['allocations'] != null);
}

typedef _Debt = ({Party party, (int, String) older, (int, String) newer});

class _Device {
  _Device(this.tester, this.world, this.main);
  final WidgetTester tester;
  final ScenarioWorld world;
  final _Main main;
  ProviderContainer? _container;
  AppDatabase get db => world.db;

  static Future<_Device> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1700, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final main = _Main();
    late ScenarioWorld world;
    await tester.runAsync(() async {
      await main.start();
      world = await ScenarioWorld.create();
      for (final code in [
        PermissionCodes.purchasesCostEdit,
        PermissionCodes.treasuryReceiptsCreate,
        PermissionCodes.treasuryPaymentsCreate,
        PermissionCodes.posCustomerReceipt,
      ]) {
        await world.grant(code);
      }
      await world.db.adjustSafeBalance(world.cashSafeId, 9000);
    });
    return _Device(tester, world, main);
  }

  Future<void> beat([int count = 25]) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 25));
    }
  }

  /// Runs [work] while the screens keep pumping: a query that waits for a
  /// transaction the screen holds would otherwise never finish.
  Future<T> onDb<T>(Future<T> Function() work) async {
    T? result;
    Object? failure;
    var done = false;
    await tester.runAsync(() async {
      unawaited(work()
          .then<void>((v) => result = v, onError: (Object e) => failure = e)
          .whenComplete(() => done = true));
    });
    for (var i = 0; i < 1500 && !done; i++) {
      await beat(1);
    }
    expect(done, isTrue, reason: 'the database did not answer');
    if (failure != null) throw failure!;
    return result as T;
  }

  /// Invoices of 300 and 400, the older first; then the device goes online.
  Future<_Debt> debt({required bool supplier}) async {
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
      return (party: (await db.getPartyById(id))!, older: older, newer: newer);
    });
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance
        .setServerAddress('http://127.0.0.1:${main.server.port}');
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

  Future<void> amount(String value) async {
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), value);
    await beat(40);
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
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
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
      await s.tester.ensureVisible(find.text('حفظ').last);
      await s.tester.tap(find.text('حفظ').last);
      var told = false;
      for (var i = 0; i < 100 && !told; i++) {
        await s.beat(1);
        told = find
            .textContaining('وُزّع على الفواتير 100.000 من 350.000')
            .evaluate()
            .isNotEmpty;
      }
      expect(told, isTrue);
    };

    scenarios['$side, full screen'] = (s) async {
      final d = await s.debt(supplier: supplier);
      await s.show(supplier
          ? const PaymentVoucherPicposScreen()
          : const ReceiptVoucherPicposScreen());
      await s.tester.tap(find.byKey(const Key('voucher_party')));
      await s.beat();
      await s.tester.tap(find.text(d.party.name).last);
      await s.beat();
      await s.tester.enterText(find.byKey(const Key('voucher_amount')), '350');
      await s.beat();
      await s.tapText('مراجعة واعتماد');
      await s.expectSent(
          '/api/vouchers/${supplier ? 'payment' : 'receipt'}', supplier, d);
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
      timeout: const Timeout(Duration(minutes: 5)), (tester) async {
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