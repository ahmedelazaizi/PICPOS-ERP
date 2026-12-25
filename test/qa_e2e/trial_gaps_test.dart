// Trial trust-boundary regressions: incoming replication is not a create,
// whereas every outbox replay is a server-side create subject to the quota.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/invoice_integrity_service.dart';

import '../helpers/fleet_harness.dart';

void enableTrial() {
  TrialState.enforcementEnabled = true;
  TrialState.isActivatedCached = false;
  TrialState.activePolicy = TrialPolicy.defaultTrial;
}

Future<List<JournalLine>> journalLines(AppDatabase db) async {
  final accounts = await db.select(db.accounts).get();
  final leaves = accounts
      .where((a) => !accounts.any((child) => child.parentId == a.id))
      .toList();
  return [
    JournalLine(accountId: leaves[0].id, debit: 1, credit: 0),
    JournalLine(accountId: leaves[1].id, debit: 0, credit: 1),
  ];
}

Future<void> fillJournals(AppDatabase db) async {
  final lines = await journalLines(db);
  while ((await db.trialUsage()).journalEntries < 50) {
    await db.createJournalEntry(
      description: 'manual quota',
      date: DateTime.now(),
      lines: lines,
    );
  }
}

Future<void> fillProducts(AppDatabase db) async {
  while ((await db.trialUsage()).products < 50) {
    final n = (await db.trialUsage()).products;
    await db.insertProduct(
      ProductsCompanion.insert(
        code: 'GAP-$n',
        name: 'quota product $n',
        trackInventory: const Value(false),
      ),
    );
  }
}

Map<String, dynamic> journalPayload(List<JournalLine> lines) => {
  'description': 'client-authored journal',
  'date': DateTime.now().toIso8601String(),
  'lines': [
    for (final line in lines)
      {'accountId': line.accountId, 'debit': line.debit, 'credit': line.credit},
  ],
};

Future<void> expectLimit(Response response, String kind) async {
  final raw = await response.readAsString();
  expect(response.statusCode, 402, reason: raw);
  final body = jsonDecode(raw) as Map;
  expect(body['code'], 'trial_limit_reached');
  expect(body['error'], 'trial_limit_reached');
  expect(body['message'], contains('نسخة تجريبية'));
  expect(body['kind'], kind);
  expect(body['limit'], 50);
  expect((body['remaining'] as Map)[kind], 0);
  final parsed = ApiError.fromResponse(response.statusCode, raw);
  expect(parsed.code, 'trial_limit_reached');
  expect(parsed.message, body['message']);
  expect(parsed.retryable, isFalse);
  expect(parsed.desktopUnavailable, isFalse);
}

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  tearDown(() {
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
  });

  group('server trust boundary', () {
    late AppDatabase db;
    late int userId;
    late int warehouseId;
    late List<JournalLine> lines;

    setUp(() async {
      enableTrial();
      db = AppDatabase.forTesting();
      await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
      String? secret;
      await InvoiceIntegrityService.initialize(
        readSetting: (_) async => secret,
        writeSetting: (_, v) async => secret = v,
      );
      await db.syncDefaultAccounts();
      userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
      warehouseId = (await db.getDefaultWarehouse())!.id;
      lines = await journalLines(db);
    });
    tearDown(() => db.close());

    Request request(String path, Map<String, dynamic> body) => Request(
      'POST',
      Uri.parse('http://localhost$path'),
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
      context: {ApiUserCtx.userIdKey: userId},
    );

    // Boundaries: omitted/true/false flag; null/empty/manual/unknown/forged
    // system source. None establishes server-owned automatic provenance.
    for (final variant in <String, Map<String, dynamic>>{
      'omitted auto flag': {},
      'forged auto flag': {'isAutoPosted': true},
      'snake-case auto flag': {'is_auto_posted': true},
      'empty source': {'isAutoPosted': true, 'referenceType': ''},
      'manual daily source': {'isAutoPosted': true, 'referenceType': 'daily'},
      'invented source': {
        'isAutoPosted': true,
        'referenceType': 'not_a_system_source',
      },
      'forged system source': {
        'isAutoPosted': true,
        'referenceType': 'sale',
        'referenceId': 987654,
      },
      'forged opening source without id': {
        'isAutoPosted': true,
        'referenceType': 'opening_balance',
      },
    }.entries) {
      test(
        '51st journal via ${variant.key} is rejected without writes',
        () async {
          // القيد اليدوي عبر المضيف محجوب في «لايت» (LITE-1)؛ الحصة تُختبر في «الكاملة».
          EffectiveEdition.debugOverride = kEditionFull;
          addTearDown(() => EffectiveEdition.debugOverride = null);
          await fillJournals(db);
          final count = (await db.select(db.journalEntries).get()).length;
          await expectLimit(
            await ApiHandler(db).buildRouter().call(
              request('/api/journals', {
                ...journalPayload(lines),
                ...variant.value,
              }),
            ),
            'journalEntries',
          );
          expect((await db.trialUsage()).journalEntries, 50);
          expect(await db.select(db.journalEntries).get(), hasLength(count));
        },
      );
    }

    test('lite edition refuses a client manual journal (403) before the quota, without writes', () async {
      EffectiveEdition.debugOverride = kEditionLite;
      addTearDown(() => EffectiveEdition.debugOverride = null);
      final count = (await db.select(db.journalEntries).get()).length;
      final response = await ApiHandler(db)
          .buildRouter()
          .call(request('/api/journals', journalPayload(lines)));
      final raw = await response.readAsString();
      expect(response.statusCode, 403, reason: raw);
      expect((jsonDecode(raw) as Map)['code'], 'edition_not_enabled');
      expect(await db.select(db.journalEntries).get(), hasLength(count));
    });

    for (final type in ['daily', 'adjustment', 'salary']) {
      test(
        'desktop manual source $type is counted and its 51st is rejected',
        () async {
          Future<int> save() => db.createJournalEntry(
            description: 'desktop manual',
            date: DateTime.now(),
            lines: lines,
            referenceType: type,
            isAutoPosted: false,
          );
          final id = await save();
          expect((await db.trialUsage()).journalEntries, 1);
          final entry = await (db.select(
            db.journalEntries,
          )..where((j) => j.id.equals(id))).getSingle();
          expect(
            entry.referenceType,
            type,
            reason: 'preserve UI type/filter labels',
          );
          await fillJournals(db);
          await expectLater(save(), throwsA(isA<TrialLimitException>()));
          expect((await db.trialUsage()).journalEntries, 50);
        },
      );
    }

    test(
      'accepted client journal retains classification but counts as client authored',
      () async {
        final response = await ApiHandler(db).buildRouter().call(
          request('/api/journals', {
            ...journalPayload(lines),
            'isAutoPosted': true,
            'referenceType': 'daily',
            'globalId': 'gap-manual',
          }),
        );
        expect(response.statusCode, 200, reason: await response.readAsString());
        final entry = await (db.select(
          db.journalEntries,
        )..where((j) => j.globalId.equals('gap-manual'))).getSingle();
        expect(entry.isAutoPosted, isTrue);
        expect(entry.referenceType, 'daily');
        expect((await db.trialUsage()).journalEntries, 1);
      },
    );

    test('activated install preserves pushed classification beyond quota', () async {
      await fillJournals(db);
      TrialState.isActivatedCached = true;
      final response = await ApiHandler(db).buildRouter().call(
        request('/api/journals', {
          ...journalPayload(lines),
          'isAutoPosted': true,
          'referenceType': 'stock_adjustment',
          'referenceId': 987654,
          'globalId': 'activated-stock-adjustment',
        }),
      );
      expect(response.statusCode, 200, reason: await response.readAsString());
      final entry = await (db.select(db.journalEntries)
            ..where((j) => j.globalId.equals('activated-stock-adjustment')))
          .getSingle();
      expect(entry.isAutoPosted, isTrue);
      expect(entry.referenceType, 'stock_adjustment');
      expect(entry.referenceId, 987654);
      expect((await db.trialUsage()).journalEntries, 50);
    });

    test('activated reference alias dedup survives different financial lines', () async {
      TrialState.isActivatedCached = true;
      final id = await db.createJournalEntry(
        description: 'server sale', date: DateTime.now(), lines: lines,
        referenceType: 'sale', referenceId: 456, isAutoPosted: true,
      );
      final response = await ApiHandler(db).buildRouter().call(
        request('/api/journals', {
          ...journalPayload([
            for (final line in lines)
              JournalLine(accountId: line.accountId,
                debit: line.debit * 2, credit: line.credit * 2),
          ]),
          'isAutoPosted': true, 'referenceType': 'sales_invoice',
          'referenceId': 456, 'globalId': 'activated-alias-replay',
        }),
      );
      final raw = await response.readAsString();
      expect(response.statusCode, 200, reason: raw);
      expect((jsonDecode(raw) as Map)['serverId'], id);
      expect(await db.select(db.journalEntries).get(), hasLength(1));
    });

    test(
      'server sale posting remains automatic at the manual journal quota',
      () async {
        await fillJournals(db);
        final productId = await db.insertProduct(
          ProductsCompanion.insert(
            code: 'GAP-SYSTEM-SALE',
            name: 'system posting product',
            salePrice: const Value(10),
            trackInventory: const Value(false),
          ),
        );
        final response = await ApiSalesHandler(db, {}).postSale(
          request('/api/sales', {
            'globalId': 'gap-system-sale',
            'invoiceNumber': 'GAP-SYSTEM-SALE',
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': 10.0,
            'total': 10.0,
            'paid': 10.0,
            'paymentMethod': 'cash',
            'cashAmount': 10.0,
            'items': [
              {
                'productId': productId,
                'quantity': 1.0,
                'unitPrice': 10.0,
                'total': 10.0,
              },
            ],
          }),
        );
        final raw = await response.readAsString();
        expect(response.statusCode, 200, reason: raw);
        final id = (jsonDecode(raw) as Map)['serverId'] as int;
        final postings =
            await (db.select(db.journalEntries)..where(
                  (j) =>
                      j.referenceType.equals('sale') & j.referenceId.equals(id),
                ))
                .get();
        expect(postings, hasLength(1));
        expect(postings.single.isAutoPosted, isTrue);
        expect((await db.trialUsage()).journalEntries, 50);
      },
    );

    test(
      'server-generated system entry and its exact replay stay uncounted at quota',
      () async {
        await fillJournals(db);
        final id = await db.createJournalEntry(
          description: 'server opening',
          date: DateTime.now(),
          lines: lines,
          referenceType: 'opening_balance',
          isAutoPosted: true,
          globalId: 'gap-server-system',
        );
        final response = await ApiHandler(db).buildRouter().call(
          request('/api/journals', {
            ...journalPayload(lines),
            'globalId': 'gap-server-system',
            'referenceType': 'daily',
            'isAutoPosted': false,
          }),
        );
        final raw = await response.readAsString();
        expect(response.statusCode, 200, reason: raw);
        expect((jsonDecode(raw) as Map)['serverId'], id);
        expect((await db.trialUsage()).journalEntries, 50);
      },
    );

    test(
      'repeated system sources cannot acknowledge a different event as an old posting',
      () async {
        await fillJournals(db);
        await db.createJournalEntry(
          description: 'previous depreciation',
          date: DateTime.now(),
          lines: lines,
          referenceType: 'asset_depreciation',
          referenceId: 123,
          isAutoPosted: true,
          globalId: 'gap-old-event',
        );
        final payload = {
          ...journalPayload(lines),
          'referenceType': 'asset_depreciation',
          'referenceId': 123,
          'isAutoPosted': true,
          'globalId': 'gap-next-event',
        };
        await expectLimit(
          await ApiHandler(
            db,
          ).buildRouter().call(request('/api/journals', payload)),
          'journalEntries',
        );
        // Only the source's server path may author the next automatic event.
        final id = await db.createJournalEntry(
          description: 'next depreciation',
          date: DateTime.now(),
          lines: lines,
          referenceType: 'asset_depreciation',
          referenceId: 123,
          isAutoPosted: true,
          globalId: 'gap-next-event',
        );
        final replay = await ApiHandler(
          db,
        ).buildRouter().call(request('/api/journals', payload));
        final raw = await replay.readAsString();
        expect(replay.statusCode, 200, reason: raw);
        expect((jsonDecode(raw) as Map)['serverId'], id);
        expect((await db.trialUsage()).journalEntries, 50);
      },
    );

    for (final changedLines in [false, true]) {
      test(
        'different journal identity never acknowledges a numeric source collision (changed lines: $changedLines)',
        () async {
          await fillJournals(db);
          await db.createJournalEntry(
            description: 'server source',
            date: DateTime.now(),
            lines: lines,
            referenceType: 'opening_balance',
            referenceId: 123,
            isAutoPosted: true,
            globalId: 'gap-canonical-source',
          );
          final replayLines = changedLines
              ? [
                  for (final l in lines)
                    JournalLine(
                      accountId: l.accountId,
                      debit: l.debit * 2,
                      credit: l.credit * 2,
                    ),
                ]
              : lines;
          final response = await ApiHandler(db).buildRouter().call(
            request('/api/journals', {
              ...journalPayload(replayLines),
              'referenceType': 'opening_balance',
              'referenceId': 123,
              'isAutoPosted': false,
              'globalId': 'gap-new-client-id',
            }),
          );
          await expectLimit(response, 'journalEntries');
          expect((await db.trialUsage()).journalEntries, 50);
          expect(
            await (db.select(
              db.journalEntries,
            )..where((j) => j.globalId.equals('gap-new-client-id'))).get(),
            isEmpty,
          );
        },
      );
    }

    test('upgraded trial grandfathers historical desktop labels, not new entries', () async {
      for (var n = 0; n < 51; n++) {
        await db.into(db.journalEntries).insert(JournalEntriesCompanion.insert(
          entryNumber: 'HISTORICAL-$n', entryDate: DateTime(2025),
          referenceType: Value(['daily', 'adjustment', 'salary'][n % 3]),
        ));
      }
      expect((await db.trialUsage()).journalEntries, 0);
      final cutoff = await db.getSettingValue(trialManualGrandfatherSetting);
      expect(cutoff, '51');
      final settingsResponse = await ApiHandler(db).buildRouter().call(
        request('/api/settings', {trialManualGrandfatherSetting: '999999'}));
      final settingsBody = jsonDecode(await settingsResponse.readAsString()) as Map;
      expect(settingsResponse.statusCode, 200);
      expect(settingsBody['blocked'], contains(trialManualGrandfatherSetting));
      expect(await db.getSettingValue(trialManualGrandfatherSetting), cutoff);
      final id = await db.createJournalEntry(description: 'new desktop manual',
        date: DateTime.now(), lines: lines, referenceType: 'daily');
      expect((await db.trialUsage()).journalEntries, 1);
      final entry = await (db.select(db.journalEntries)
            ..where((j) => j.id.equals(id))).getSingle();
      expect(entry.referenceType, 'daily');
      await fillJournals(db);
      await expectLater(db.createJournalEntry(description: 'over quota',
        date: DateTime.now(), lines: lines, referenceType: 'salary'),
        throwsA(isA<TrialLimitException>()));
      expect(await db.select(db.journalEntries).get(), hasLength(101));
    });

    for (final activated in [false, true]) {
      for (final type in ['opening_balance', 'fiscal_open', 'fiscal_close']) {
        test('closed period $type exemption (activated: $activated)', () async {
          TrialState.isActivatedCached = activated;
          final yearId = await db.into(db.fiscalYears).insert(
            FiscalYearsCompanion.insert(name: 'closed test year',
              startDate: DateTime(2025), endDate: DateTime(2025, 12, 31)),
          );
          await db.into(db.accountingPeriods).insert(
            AccountingPeriodsCompanion.insert(fiscalYearId: yearId,
              name: 'closed January', month: 1, year: 2025,
              startDate: DateTime(2025), endDate: DateTime(2025, 1, 31),
              isClosed: const Value(true)),
          );
          final response = await ApiHandler(db).buildRouter().call(
            request('/api/journals', {
              ...journalPayload(lines), 'date': '2025-01-15',
              'referenceType': type, 'isAutoPosted': true,
              'globalId': 'period-$type',
            }),
          );
          final raw = await response.readAsString();
          expect(response.statusCode, 200, reason: raw);
          final entry = await (db.select(db.journalEntries)
                ..where((j) => j.globalId.equals('period-$type'))).getSingle();
          expect(entry.referenceType, type);
          expect(entry.isAutoPosted, isTrue);
          expect((await db.trialUsage()).journalEntries, activated ? 0 : 1);
        });
      }
    }

    for (final auto in [false, true]) {
      test('local source ID collision never discards new journal (auto: $auto)', () async {
        final id = await db.createJournalEntry(
          description: 'another server document', date: DateTime.now(),
          lines: lines, referenceType: 'opening_balance', referenceId: 123,
          isAutoPosted: true, globalId: 'other-document',
        );
        final response = await ApiHandler(db).buildRouter().call(
          request('/api/journals', {
            ...journalPayload(lines), 'referenceType': 'opening_balance',
            'referenceId': 123, 'isAutoPosted': auto, 'globalId': 'own-document',
          }),
        );
        final raw = await response.readAsString();
        expect(response.statusCode, auto ? 409 : 200, reason: raw);
        final body = jsonDecode(raw) as Map;
        if (auto) {
          expect(body['code'], 'journal_source_identity_required');
          expect(await db.select(db.journalEntries).get(), hasLength(1));
        } else {
          expect(body['serverId'], isNot(id));
          expect(await db.select(db.journalEntries).get(), hasLength(2));
          expect((await db.trialUsage()).journalEntries, 1);
        }
      });
    }

    for (final type in ['receipt_voucher', 'payment_voucher', 'purchase_return']) {
      test('globalId replay of standard non-transfer $type stays uncounted at quota', () async {
        await fillJournals(db);
        final id = await db.createJournalEntry(
          description: 'server voucher', date: DateTime.now(), lines: lines,
          referenceType: type, referenceId: 234, isAutoPosted: false,
          globalId: 'voucher-$type',
        );
        final response = await ApiHandler(db).buildRouter().call(
          request('/api/journals', {
            ...journalPayload([
              for (final line in lines)
                JournalLine(accountId: line.accountId + 10000,
                  debit: line.debit + 0.0000000001, credit: line.credit),
            ]),
            'referenceType': type, 'referenceId': 999999,
            'globalId': 'voucher-$type',
          }),
        );
        final raw = await response.readAsString();
        expect(response.statusCode, 200, reason: raw);
        expect((jsonDecode(raw) as Map)['serverId'], id);
        expect((await db.trialUsage()).journalEntries, 50);
        expect(await db.select(db.journalEntries).get(), hasLength(51));
      });
    }

    test(
      '51st placeholder product via sale is rejected with product quota',
      () async {
        await fillProducts(db);
        final response = await ApiSalesHandler(db, {}).postSale(
          request('/api/sales', {
            'globalId': 'gap-placeholder-sale',
            'invoiceNumber': 'GAP-PLACEHOLDER',
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': 0.0,
            'total': 0.0,
            'paid': 0.0,
            'paymentMethod': 'cash',
            'items': [
              {
                'productGlobalId': 'gap-missing-product',
                'productCode': 'GAP-NEW',
                'productName': 'replacement',
                'quantity': 1.0,
                'unitPrice': 0.0,
                'total': 0.0,
              },
            ],
          }),
        );
        await expectLimit(response, 'products');
        expect((await db.trialUsage()).products, 50);
        expect(
          await (db.select(
            db.salesInvoices,
          )..where((s) => s.globalId.equals('gap-placeholder-sale'))).get(),
          isEmpty,
        );
      },
    );

    test(
      'placeholder 50 is accepted; resolving it again does not consume quota',
      () async {
        while ((await db.trialUsage()).products < 49) {
          final n = (await db.trialUsage()).products;
          await db.insertProduct(
            ProductsCompanion.insert(code: 'GAP-P-$n', name: 'p'),
          );
        }
        final handler = ApiSalesHandler(db, {});
        final id = await handler.resolveProductId(
          productGlobalId: 'gap-placeholder-50',
          fallbackCode: 'GAP-LAST',
        );
        expect(id, isNotNull);
        expect((await db.trialUsage()).products, 50);
        expect(
          await handler.resolveProductId(productGlobalId: 'gap-placeholder-50'),
          id,
        );
        await expectLater(
          handler.resolveProductId(productGlobalId: 'gap-placeholder-51'),
          throwsA(isA<TrialLimitException>()),
        );
        expect((await db.trialUsage()).products, 50);
      },
    );

    for (final surface in ['phone', 'desk']) {
      test(
        'warehouse $surface preserves invoice quota as a final 402',
        () async {
          for (var n = 0; n < 50; n++) {
            await db
                .into(db.salesInvoices)
                .insert(
                  SalesInvoicesCompanion.insert(
                    invoiceNumber: 'WH-QUOTA-$n',
                    warehouseId: warehouseId,
                    userId: userId,
                    invoiceDate: DateTime.now(),
                  ),
                );
          }
          Future<Response> write() async {
            await db.createSalesInvoice(
              invoiceNumber: 'WH-EXTRA',
              warehouseId: warehouseId,
              userId: userId,
              subtotal: 0,
              discount: 0,
              tax: 0,
              total: 0,
              paid: 0,
              paymentMethod: 'cash',
              items: [],
            );
            return Response.ok('{}');
          }

          final req = Request(
            'POST',
            Uri.parse('http://localhost/api/m1/wh/write'),
            context: {
              ApiUserCtx.userIdKey: userId,
              'lanDeviceKind': 'warehouse',
              'lanDeviceBranchId': 1,
              'lanDeviceId': 'gap-warehouse',
            },
          );
          final http = WhHttp(db);
          final response = surface == 'phone'
              ? await http.run(req, [], (_) => write())
              : await http.runDesk(
                  request('/api/m1/wh/desk/write', {}),
                  'accounting_journal',
                  (_, _, _) => write(),
                );
          await expectLimit(response, 'invoices');
          expect((await db.trialUsage()).invoices, 50);
        },
      );
    }

    test(
      'delta pull accepts already-approved rows above local quota and counts them',
      () async {
        await fillProducts(db);
        await fillJournals(db);
        for (var n = 0; n < 50; n++) {
          await db
              .into(db.salesInvoices)
              .insert(
                SalesInvoicesCompanion.insert(
                  invoiceNumber: 'PULL-SEED-$n',
                  warehouseId: warehouseId,
                  userId: userId,
                  invoiceDate: DateTime.now(),
                ),
              );
        }
        final supplierId = await db
            .into(db.parties)
            .insert(
              PartiesCompanion.insert(
                name: 'pull supplier',
                isSupplier: const Value(true),
              ),
            );
        DeltaPullService.instance.initialize(db);
        await DeltaPullService.instance.upsertRowForTest('sales_invoices', {
          'id': 9001,
          'global_id': 'gap-pulled-sale',
          'invoice_number': 'GAP-PULL-S',
          'warehouse_id': warehouseId,
          'user_id': userId,
          'invoice_date': 1794873600,
        });
        await DeltaPullService.instance.upsertRowForTest('purchase_invoices', {
          'id': 9001,
          'global_id': 'gap-pulled-purchase',
          'invoice_number': 'GAP-PULL-P',
          'warehouse_id': warehouseId,
          'supplier_id': supplierId,
          'invoice_date': 1794873600,
        });
        await DeltaPullService.instance.upsertRowForTest('products', {
          'id': 9001,
          'global_id': 'gap-pulled-product',
          'code': 'GAP-PULL',
          'name': 'accepted by activated server',
        });
        await DeltaPullService.instance.upsertRowForTest('journal_entries', {
          'id': 9001,
          'global_id': 'gap-pulled-journal',
          'entry_number': 'GAP-PULL-J',
          'description': 'accepted by server',
          'entry_date': 1794873600,
          'is_auto_posted': 0,
        });
        expect((await db.trialUsage()).products, 51);
        expect((await db.trialUsage()).journalEntries, 51);
        expect((await db.trialUsage()).invoices, 52);
        await expectLater(
          db.insertProduct(
            ProductsCompanion.insert(code: 'LOCAL-EXTRA', name: 'extra'),
          ),
          throwsA(isA<TrialLimitException>()),
        );
      },
    );
  });

  test(
    'outbox replay cannot push a 51st sale, product or forged automatic journal',
    () async {
      // Provisioning creates users and setup documents before enabling quotas.
      TrialState.enforcementEnabled = false;
      final fleet = await Fleet.build(
        shim: false,
        mirror: false,
        accountant: false,
      );
      addTearDown(fleet.dispose);
      await fleet.useMain();
      await Fleet.grantPermissions(fleet.main.db, 'كاشير', [
        'accounting_journal',
        'purchases_create',
        'products_add',
      ]);
      final serverDb = fleet.main.db;
      await serverDb.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
      final serverLines = await journalLines(serverDb);
      // Raw rows are fixture data, not a production bypass: quotas are derived
      // from these same tables. Replay below runs the real worker/router/DAOs.
      final wh = (await serverDb.getDefaultWarehouse())!.id;
      for (var n = 0; n < 50; n++) {
        await serverDb
            .into(serverDb.salesInvoices)
            .insert(
              SalesInvoicesCompanion.insert(
                invoiceNumber: 'GAP-SEED-$n',
                warehouseId: wh,
                userId: fleet.userIds['cashier']!,
                invoiceDate: DateTime.now(),
              ),
            );
      }
      final supplierId = await serverDb
          .into(serverDb.parties)
          .insert(
            PartiesCompanion.insert(
              name: 'queued supplier',
              isSupplier: const Value(true),
              globalId: const Value('gap-queued-supplier'),
            ),
          );
      enableTrial();
      await fillJournals(serverDb);
      await fillProducts(serverDb);
      expect(await fleet.login(fleet.cashier, 'cashier', kCashPw), isNotNull);
      final local = fleet.cashier.db;
      await local.addToSyncOutbox(
        tableName: 'journal_entries',
        recordId: '9001',
        operation: 'insert',
        payload: {
          ...journalPayload(serverLines),
          'isAutoPosted': true,
          'globalId': 'gap-queued-journal',
        },
      );
      await local.addToSyncOutbox(
        tableName: 'products',
        recordId: '9002',
        operation: 'insert',
        payload: {
          'code': 'GAP-QUEUED',
          'name': 'queued',
          'globalId': 'gap-queued-product',
        },
      );
      await local.addToSyncOutbox(
        tableName: 'sales',
        recordId: '9003',
        operation: 'insert',
        payload: {
          'globalId': 'gap-queued-sale',
          'invoiceNumber': 'GAP-QUEUED-S',
          'warehouseId': wh,
          'userId': fleet.userIds['cashier'],
          'subtotal': 1.0,
          'total': 1.0,
          'paid': 1.0,
          'paymentMethod': 'cash',
          'items': [
            {
              'productId': fleet.saleProductId,
              'productGlobalId': fleet.saleProductGid,
              'quantity': 1.0,
              'unitPrice': 1.0,
              'total': 1.0,
            },
          ],
        },
      );
      await local.addToSyncOutbox(
        tableName: 'journals',
        recordId: '9004',
        operation: 'insert',
        payload: {
          ...journalPayload(serverLines),
          'globalId': 'gap-queued-legacy-journal',
        },
      );
      await local.addToSyncOutbox(
        tableName: 'purchases',
        recordId: '9005',
        operation: 'insert',
        payload: {
          'globalId': 'gap-queued-purchase',
          'invoiceNumber': 'GAP-QUEUED-P',
          'supplierId': supplierId,
          'supplierGlobalId': 'gap-queued-supplier',
          'warehouseId': wh,
          'userId': fleet.userIds['cashier'],
          'paid': 0.0,
          'paymentMethod': 'credit',
          'items': [
            {
              'productId': fleet.saleProductId,
              'productGlobalId': fleet.saleProductGid,
              'quantity': 1.0,
              'unitCost': 0.0,
              'total': 0.0,
              'taxRate': 0.0,
              'taxAmount': 0.0,
            },
          ],
        },
      );
      await fleet.startWorker(fleet.cashier);
      await fleet.drain(fleet.cashier);
      final queued = await local.select(local.syncOutbox).get();
      expect(queued, hasLength(5));
      for (final row in queued) {
        expect(
          row.status,
          'dead_letter',
          reason: '${row.targetTable}: ${row.lastError}',
        );
        expect(row.lastError, contains('trial_limit_reached'));
        expect(row.lastError, contains('402'));
        expect(row.attempts, lessThanOrEqualTo(1));
      }
      final usage = await serverDb.trialUsage();
      expect(
        [usage.invoices, usage.products, usage.journalEntries],
        [50, 50, 50],
      );
    },
  );
}
