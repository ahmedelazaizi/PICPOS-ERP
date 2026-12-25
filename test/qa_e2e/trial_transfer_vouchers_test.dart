// F7 owner decision 2026-11-17: account transfers consume one manual slot.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import '../helpers/fleet_harness.dart';
import 'trial_gaps_test.dart' show enableTrial, journalLines, fillJournals, expectLimit, journalPayload;

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  tearDown(() {
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
  });

  group('transfer voucher quota', () {
    late AppDatabase db;
    late List<JournalLine> lines;
    late int userId;
    var sequence = 0;

    setUp(() async {
      enableTrial();
      db = AppDatabase.forTesting();
      await db.syncDefaultAccounts();
      userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
      lines = await journalLines(db);
    });
    tearDown(() => db.close());

    Future<int> transfer(bool receipt) => db.createAccountTransferVoucher(
      isReceipt: receipt, amount: 1, treasuryAccountId: lines[0].accountId,
      beneficiaryAccountId: lines[1].accountId, category: 'other',
      globalId: 'f7-dao-${sequence++}',
    );

    Future<Response> api(bool receipt, String gid) async {
      final payload = await ClientVoucherInterceptor.buildPayload(
        db, isReceipt: receipt, transfer: true, globalId: gid,
        amount: 1, category: 'other', treasuryAccountId: lines[0].accountId,
        beneficiaryAccountId: lines[1].accountId,
      );
      return ApiHandler(db).buildRouter().call(Request(
        'POST', Uri.parse('http://localhost/api/vouchers/${receipt ? 'receipt' : 'payment'}'),
        body: jsonEncode(payload), headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId},
      ));
    }

    // Boundaries: zero/one/50/51, both voucher directions, DAO/API, activation,
    // historical cutoff, mixed sources, and a marked journal counted only once.
    for (final receipt in [true, false]) {
      final type = receipt ? 'transfer_receipt' : 'transfer_payment';
      test('$type counts exactly one entry, not its two lines', () async {
        await transfer(receipt);
        expect((await db.trialUsage()).journalEntries, 1);
        expect(await db.select(db.journalEntries).get(), hasLength(1));
        expect(await db.select(db.journalEntryLines).get(), hasLength(2));
      });

      test('$type DAO refuses 51st with typed counts; activation accepts unchanged classification', () async {
        for (var n = 0; n < 50; n++) {
          await transfer(receipt);
        }
        expect((await db.trialUsage()).journalEntries, 50);
        final before = await db.select(db.safeTransactions).get();
        await expectLater(transfer(receipt), throwsA(isA<TrialLimitException>()
          .having((e) => e.kind, 'kind', TrialLimitKind.journalEntries)
          .having((e) => e.toJson()['remaining'], 'remaining', containsPair('journalEntries', 0))));
        expect(await db.select(db.safeTransactions).get(), hasLength(before.length));
        expect(await db.select(db.journalEntries).get(), hasLength(50));
        expect(await db.select(db.journalEntryLines).get(), hasLength(100));
        TrialState.isActivatedCached = true;
        await transfer(receipt);
        final entry = (await db.select(db.journalEntries).get()).last;
        expect(entry.referenceType, receipt ? 'receipt_voucher' : 'payment_voucher');
        expect(entry.isAutoPosted, isFalse);
        expect(entry.idempotencyKey, isNull);
        expect(await db.select(db.journalEntries).get(), hasLength(51));
      });

      test('$type API refuses 51st with 402; activation accepts same payload', () async {
        for (var n = 0; n < 50; n++) {
          final accepted = await api(receipt, 'f7-api-$type-$n');
          expect(accepted.statusCode, 200, reason: await accepted.readAsString());
        }
        expect((await db.trialUsage()).journalEntries, 50);
        await expectLimit(await api(receipt, 'f7-api-$type'), 'journalEntries');
        expect(await db.select(db.safeTransactions).get(), hasLength(50));
        expect(await db.select(db.journalEntries).get(), hasLength(50));
        expect(await db.select(db.journalEntryLines).get(), hasLength(100));
        TrialState.isActivatedCached = true;
        final accepted = await api(receipt, 'f7-api-$type');
        expect(accepted.statusCode, 200, reason: await accepted.readAsString());
        final entries = await db.select(db.journalEntries).get();
        expect(entries, hasLength(51));
        expect(entries.last.referenceType, receipt ? 'receipt_voucher' : 'payment_voucher');
        expect(entries.last.isAutoPosted, isFalse);
        expect(entries.last.idempotencyKey, isNull);
      });

      test('$type historical transfers stay exempt after the one-time cutoff', () async {
        TrialState.isActivatedCached = true;
        await transfer(receipt);
        TrialState.isActivatedCached = false;
        expect((await db.trialUsage()).journalEntries, 0);
        final cutoff = await db.getSettingValue(trialManualGrandfatherSetting);
        await transfer(receipt);
        expect((await db.trialUsage()).journalEntries, 1);
        expect(await db.getSettingValue(trialManualGrandfatherSetting), cutoff);
      });

      test('25 manual plus 25 $type entries exhaust the shared limit', () async {
        for (var n = 0; n < 25; n++) {
          await db.createJournalEntry(description: 'manual', date: DateTime.now(), lines: lines);
          await transfer(receipt);
        }
        expect((await db.trialUsage()).journalEntries, 50);
        await expectLater(transfer(receipt), throwsA(isA<TrialLimitException>()));
        await expectLater(db.createJournalEntry(description: 'extra', date: DateTime.now(), lines: lines),
          throwsA(isA<TrialLimitException>()));
      });
    }

    test('standard cash vouchers remain uncounted at the shared quota', () async {
      await fillJournals(db);
      final safe = (await db.getDefaultSafe())!;
      await db.createReceiptVoucher(amount: 1, category: 'other', safeId: safe.id,
        linkedAccountId: lines[1].accountId);
      await db.createPaymentVoucher(amount: 1, category: 'other', safeId: safe.id,
        linkedAccountId: lines[1].accountId);
      expect((await db.trialUsage()).journalEntries, 50);
      expect(await db.select(db.journalEntries).get(), hasLength(52));
    });

    test('transfer journal replay counts once and forged source/flag cannot bypass quota', () async {
      // القيد اليدوي عبر /api/journals محجوب في «لايت» (LITE-1)؛ الحصة تُختبر في «الكاملة».
      EffectiveEdition.debugOverride = kEditionFull;
      addTearDown(() => EffectiveEdition.debugOverride = null);
      final response = await api(true, 'f7-once');
      expect(response.statusCode, 200, reason: await response.readAsString());
      final entry = (await db.select(db.journalEntries).get()).single;
      final duplicate = await api(true, 'f7-once');
      expect(duplicate.statusCode, 200);
      expect((jsonDecode(await duplicate.readAsString()) as Map)['duplicate'], isTrue);
      expect((await db.trialUsage()).journalEntries, 1);
      Future<Response> push(Map<String, dynamic> extra) => ApiHandler(db).buildRouter().call(Request(
        'POST', Uri.parse('http://localhost/api/journals'),
        body: jsonEncode({...journalPayload(lines), ...extra}),
        headers: {'content-type': 'application/json'}, context: {ApiUserCtx.userIdKey: userId},
      ));
      final replay = await push({'globalId': entry.globalId});
      expect(replay.statusCode, 200);
      expect((await db.trialUsage()).journalEntries, 1);
      final marked = await push({'globalId': 'f7-marked-transfer', 'referenceType': 'transfer_payment', 'isAutoPosted': false});
      expect(marked.statusCode, 200, reason: await marked.readAsString());
      expect((await db.trialUsage()).journalEntries, 2);
      await fillJournals(db);
      await expectLimit(await push({'globalId': 'f7-forged', 'referenceType': 'sale', 'isAutoPosted': true}), 'journalEntries');
    });
  });

  test('client outbox transfer replay is permanently refused at server quota', () async {
    TrialState.enforcementEnabled = false;
    final fleet = await Fleet.build(shim: false, mirror: false, accountant: false);
    addTearDown(fleet.dispose);
    await fleet.useMain();
    await Fleet.grantPermissions(fleet.main.db, 'كاشير', ['treasury_receipts_create', 'treasury_payments_create']);
    final server = fleet.main.db;
    final lines = await journalLines(server);
    enableTrial();
    await fillJournals(server);
    expect(await fleet.login(fleet.cashier, 'cashier', kCashPw), isNotNull);
    final clientLines = await journalLines(fleet.cashier.db);
    for (final receipt in [true, false]) {
      await expectLater(ClientVoucherInterceptor.submit(
        isReceipt: receipt, transfer: true, globalId: 'f7-live-$receipt',
        amount: 1, category: 'other', treasuryAccountId: clientLines[0].accountId,
        beneficiaryAccountId: clientLines[1].accountId,
      ), throwsA(isA<ServerRejectedException>()
        .having((e) => e.statusCode, 'status', 402)
        .having((e) => e.code, 'code', 'trial_limit_reached')
        .having((e) => (jsonDecode(e.body) as Map)['remaining'], 'remaining', containsPair('journalEntries', 0))));
    }
    expect(await fleet.cashier.db.select(fleet.cashier.db.syncOutbox).get(), isEmpty,
      reason: 'a definitive live refusal must not be queued as a network outage');
    for (final receipt in [true, false]) {
      final payload = await ClientVoucherInterceptor.buildPayload(
        server, isReceipt: receipt, transfer: true, globalId: 'f7-queued-$receipt',
        amount: 1, category: 'other', treasuryAccountId: lines[0].accountId,
        beneficiaryAccountId: lines[1].accountId,
      );
      await fleet.cashier.db.addToSyncOutbox(tableName: 'vouchers', recordId: 'f7-queued-$receipt',
        operation: 'insert', payload: payload);
    }
    await fleet.startWorker(fleet.cashier);
    await fleet.drain(fleet.cashier);
    final queued = await fleet.cashier.db.select(fleet.cashier.db.syncOutbox).get();
    expect(queued, hasLength(2));
    for (final row in queued) {
      expect(row.status, 'dead_letter', reason: row.lastError);
      expect(row.lastError, contains('trial_limit_reached'));
      expect(row.lastError, contains('402'));
      expect(row.attempts, lessThanOrEqualTo(1));
    }
    expect((await server.trialUsage()).journalEntries, 50);
    expect(await (server.select(server.safeTransactions)..where((t) => t.globalId.isIn(['f7-queued-true', 'f7-queued-false', 'f7-live-true', 'f7-live-false']))).get(), isEmpty);
  });
}
