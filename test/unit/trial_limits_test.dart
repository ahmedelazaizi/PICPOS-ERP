// Trial build limits (owner decision 2026-11-15): 50 journal entries,
// 50 invoices (sales + purchases together), 50 items. Each limit rejects the
// 51st row through the DAO AND the API route; activation lifts it; system
// entries are not counted; counters are derived from the database.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/invoice_integrity_service.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  late int accA;
  late int accB;
  var seq = 0;

  tearDown(() => EffectiveEdition.debugOverride = null);

  setUp(() async {
    // المسارُ المختبَر (القيد اليدوي) خاصٌّ بالإصدار الكامل؛ في «لايت» يُحجب في الخادم.
    EffectiveEdition.debugOverride = 'full';
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    db = AppDatabase.forTesting();
    String? secret;
    await InvoiceIntegrityService.initialize(
      readSetting: (_) async => secret,
      writeSetting: (_, v) async => secret = v,
    );
    await db.syncDefaultAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
    final accounts = await db.select(db.accounts).get();
    final leaves = accounts
        .where((a) => !accounts.any((c) => c.parentId == a.id))
        .toList();
    accA = leaves[0].id;
    accB = leaves[1].id;
  });

  tearDown(() async {
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    await db.close();
  });

  Future<int> product() => db.insertProduct(ProductsCompanion.insert(
        code: 'TRL-${seq++}-${DateTime.now().microsecondsSinceEpoch}',
        name: 'trial product',
        salePrice: const Value(10),
        costPrice: const Value(5),
        trackInventory: const Value(false),
      ));

  Future<int> sale(int productId, {String saleType = 'default'}) =>
      db.createSalesInvoice(
        invoiceNumber: 'TRL-S-${seq++}-${DateTime.now().microsecondsSinceEpoch}',
        warehouseId: warehouseId,
        userId: userId,
        subtotal: 10,
        discount: 0,
        tax: 0,
        total: 10,
        paid: 10,
        paymentMethod: 'cash',
        saleType: saleType,
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: 10,
            total: 10,
            costPrice: const Value(5),
          ),
        ],
      );

  Future<int> supplier() => db.into(db.parties).insert(
        PartiesCompanion.insert(
            name: 'trial supplier ${seq++}', isSupplier: const Value(true)),
      );

  Future<int> purchase(int productId) async => db.createPurchaseInvoice(
        supplierId: await supplier(),
        warehouseId: warehouseId,
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitCost: 5,
            total: 5,
          ),
        ],
        paid: 0,
        paymentMethod: 'credit',
      );

  Future<int> manualEntry() => db.createJournalEntry(
        description: 'manual ${seq++}',
        date: DateTime.now(),
        lines: [
          JournalLine(accountId: accA, debit: 1, credit: 0),
          JournalLine(accountId: accB, debit: 0, credit: 1),
        ],
      );

  Future<void> fillProductsTo(int n) async {
    var u = (await db.trialUsage()).products;
    while (u < n) {
      await product();
      u++;
    }
  }

  Future<void> fillManualEntriesTo(int n) async {
    var u = (await db.trialUsage()).journalEntries;
    while (u < n) {
      await manualEntry();
      u++;
    }
  }

  Request req(String method, String path, Map<String, dynamic> body) =>
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: jsonEncode(body),
        headers: {'Content-Type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId},
      );

  Map<String, dynamic> salePayload(int productId) => {
        'invoiceNumber': 'TRL-API-${seq++}',
        'globalId': 'trl-gid-${seq++}',
        'subtotal': 10.0,
        'discount': 0.0,
        'tax': 0.0,
        'total': 10.0,
        'paid': 10.0,
        'paymentMethod': 'cash',
        'cashAmount': 10.0,
        'warehouseId': warehouseId,
        'userId': userId,
        'items': [
          {
            'productId': productId,
            'quantity': 1.0,
            'unitPrice': 10.0,
            'total': 10.0,
            'costPrice': 5.0,
          },
        ],
      };

  test('policy defaults are the agreed 50/50/50', () {
    const p = TrialPolicy.defaultTrial;
    expect([p.maxJournalEntries, p.maxInvoices, p.maxProducts], [50, 50, 50]);
    expect([p.maxCustomers, p.maxSuppliers, p.maxUsers, p.trialDays],
        [50, 50, 2, 30]);
    // encode/decode round-trips the new field; an old 9-field string falls back.
    expect(TrialPolicy.decode(p.encode()).maxJournalEntries, 50);
    expect(TrialPolicy.decode('3|30|200|50|50|50|2|1|').maxJournalEntries, 50);
    expect(TrialBuild.logLine(), '[TRIAL] mode=trial limits=50/50/50');
  });

  group('products (items)', () {
    test('the 51st product is rejected through the DAO with a typed Arabic error',
        () async {
      await fillProductsTo(50);
      expect((await db.trialUsage()).products, 50);
      try {
        await product();
        fail('expected TrialLimitException');
      } on TrialLimitException catch (e) {
        expect(e.kind, TrialLimitKind.products);
        expect(e.limit, 50);
        expect(e.message, contains('نسخة تجريبية'));
        expect(e.message, contains('50'));
        expect(e.message, contains('المتبقي'));
        expect(e.message, contains('فعّل النظام'));
      }
      expect((await db.trialUsage()).products, 50, reason: 'nothing written');
    });

    test('the UI hook fires once per refusal (dialog trigger)', () async {
      await fillProductsTo(50);
      final seen = <TrialLimitKind>[];
      TrialEnforcer.onLimitReached = (e) => seen.add(e.kind);
      addTearDown(() => TrialEnforcer.onLimitReached = null);
      await expectLater(product(), throwsA(isA<TrialLimitException>()));
      expect(seen, [TrialLimitKind.products]);
    });

    test('activation lifts the product limit', () async {
      await fillProductsTo(50);
      TrialState.isActivatedCached = true;
      TrialState.activePolicy = TrialPolicy.fullVersion;
      await product();
      expect((await db.trialUsage()).products, 51);
    });
  });

  group('invoices (sales + purchases together)', () {
    test('51st invoice (mixed sales/purchases) is rejected; returns never are',
        () async {
      final p = await product();
      for (var i = 0; i < 25; i++) {
        await sale(p);
        await purchase(p);
      }
      expect((await db.trialUsage()).invoices, 50);
      await expectLater(sale(p), throwsA(isA<TrialLimitException>()));
      await expectLater(purchase(p), throwsA(isA<TrialLimitException>()));
      expect((await db.trialUsage()).invoices, 50);
      // A sales RETURN is not blocked and not counted.
      await sale(p, saleType: 'return');
      expect((await db.trialUsage()).invoices, 50);
    });

    test('API sale + purchase routes reject the 51st (402 trial_limit_reached)',
        () async {
      final p = await product();
      for (var i = 0; i < 48; i++) {
        await sale(p);
      }
      final sales = ApiSalesHandler(db, {});
      final ok = await sales.postSale(req('POST', '/api/sales', salePayload(p)));
      expect(ok.statusCode, 200, reason: await ok.readAsString());
      expect((await db.trialUsage()).invoices, 49);
      final sup = await supplier();
      Map<String, dynamic> purchasePayload() => {
            'invoiceNumber': 'TRL-P-${seq++}',
            'globalId': 'trl-pgid-${seq++}',
            'supplierId': sup,
            'warehouseId': warehouseId,
            'paid': 0.0,
            'paymentMethod': 'credit',
            'items': [
              {
                'productId': p,
                'quantity': 1.0,
                'unitCost': 5.0,
                'total': 5.0,
                'taxRate': 0.0,
                'taxAmount': 0.0,
              },
            ],
          };
      final purchases = ApiPurchaseHandler(db, {});
      final ok2 = await purchases
          .postPurchase(req('POST', '/api/purchases', purchasePayload()));
      expect(ok2.statusCode, 200, reason: await ok2.readAsString());
      expect((await db.trialUsage()).invoices, 50);

      final r1 = await sales.postSale(req('POST', '/api/sales', salePayload(p)));
      final b1 = jsonDecode(await r1.readAsString()) as Map<String, dynamic>;
      expect(r1.statusCode, 402);
      expect(b1['code'], 'trial_limit_reached');
      expect(b1['kind'], 'invoices');
      expect(b1['limit'], 50);
      expect(b1['error'], 'trial_limit_reached');
      expect(b1['message'], contains('نسخة تجريبية'));
      expect((b1['remaining'] as Map)['invoices'], 0);

      final r2 = await purchases
          .postPurchase(req('POST', '/api/purchases', purchasePayload()));
      expect(r2.statusCode, 402);
      expect((jsonDecode(await r2.readAsString()) as Map)['code'],
          'trial_limit_reached');
      expect((await db.trialUsage()).invoices, 50);
    });

    test('activation lifts the invoice limit (sales + purchases)', () async {
      final p = await product();
      for (var i = 0; i < 25; i++) {
        await sale(p);
        await purchase(p);
      }
      TrialState.isActivatedCached = true;
      TrialState.activePolicy = TrialPolicy.fullVersion;
      await sale(p);
      await purchase(p);
      expect((await db.trialUsage()).invoices, 52);
    });
  });

  group('journal entries', () {
    test('the 51st manual entry is rejected; system entries are not counted',
        () async {
      final p = await product();
      // Automatic entries (invoice posting etc.) must not consume the quota.
      await sale(p);
      await purchase(p);
      final before = (await db.trialUsage()).journalEntries;
      await db.createJournalEntry(
        description: 'system',
        date: DateTime.now(),
        lines: [
          JournalLine(accountId: accA, debit: 1, credit: 0),
          JournalLine(accountId: accB, debit: 0, credit: 1),
        ],
        referenceType: 'opening_balance',
        isAutoPosted: true,
      );
      expect((await db.trialUsage()).journalEntries, before);

      await fillManualEntriesTo(50);
      expect((await db.trialUsage()).journalEntries, 50);
      try {
        await manualEntry();
        fail('expected TrialLimitException');
      } on TrialLimitException catch (e) {
        expect(e.kind, TrialLimitKind.journalEntries);
        expect(e.limit, 50);
      }
      // System entries still post at the limit (never blocked).
      await db.createJournalEntry(
        description: 'system 2',
        date: DateTime.now(),
        lines: [
          JournalLine(accountId: accA, debit: 2, credit: 0),
          JournalLine(accountId: accB, debit: 0, credit: 2),
        ],
        referenceType: 'opening_balance',
        isAutoPosted: true,
      );
      expect((await db.trialUsage()).journalEntries, 50);
    });

    test('API manual journal route rejects the 51st (402)', () async {
      await fillManualEntriesTo(50);
      final router = ApiHandler(db).buildRouter();
      final res = await router.call(req('POST', '/api/journals', {
        'description': 'api manual',
        'date': DateTime.now().toIso8601String(),
        'isAutoPosted': false,
        'lines': [
          {'accountId': accA, 'debit': 1.0, 'credit': 0.0},
          {'accountId': accB, 'debit': 0.0, 'credit': 1.0},
        ],
      }));
      final raw = await res.readAsString();
      expect(res.statusCode, 402, reason: raw);
      final body = jsonDecode(raw) as Map;
      expect(body['code'], 'trial_limit_reached');
      expect(body['kind'], 'journalEntries');
    });

    test('activation lifts the journal limit', () async {
      await fillManualEntriesTo(50);
      TrialState.isActivatedCached = true;
      TrialState.activePolicy = TrialPolicy.fullVersion;
      await manualEntry();
      expect((await db.trialUsage()).journalEntries, 51);
    });
  });

  test('counters survive a reopened database (derived from rows, not memory)',
      () async {
    final dir = Directory.systemTemp.createTempSync('trial_reopen_');
    final file = File('${dir.path}${Platform.pathSeparator}t.sqlite');
    try {
      var d = AppDatabase.withExecutor(NativeDatabase(file));
      await d.syncDefaultAccounts();
      for (var i = 0; i < 50; i++) {
        await d.insertProduct(ProductsCompanion.insert(
            code: 'RO-$i', name: 'ro $i', trackInventory: const Value(false)));
      }
      expect((await d.trialUsage()).products, 50);
      await d.close();

      d = AppDatabase.withExecutor(NativeDatabase(file));
      expect((await d.trialUsage()).products, 50,
          reason: 'a restart must not reset the counter');
      await expectLater(
        d.insertProduct(ProductsCompanion.insert(
            code: 'RO-51', name: 'ro 51', trackInventory: const Value(false))),
        throwsA(isA<TrialLimitException>()),
      );
      await d.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('not enforced (tests / full build) ⇒ no limit and no query needed',
      () async {
    TrialState.enforcementEnabled = false;
    await fillProductsTo(60);
    expect((await db.trialUsage()).products, 60);
  });
}
