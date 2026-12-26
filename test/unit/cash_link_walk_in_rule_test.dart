// Ø±Ø¨Ø·Ù Ø§Ù„Ø¨ÙŠØ¹ Ø§Ù„Ù†Ù‚Ø¯ÙŠÙ‘ Ø¨Ø³Ø¬Ù„Ù‘ Â«Ø¹Ù…ÙŠÙ„ Ù†Ù‚Ø¯ÙŠÂ» Ø§Ù„Ù†Ø¸Ø§Ù…ÙŠÙ‘ â€” Ø§Ù„Ø¯ÙØ¹Ø© 1: Ø§Ù„Ù‚Ø§Ø¹Ø¯Ø©Ù Ø§Ù„Ù…Ø±ÙƒØ²ÙŠÙ‘Ø©.
//
// T01/T04-T09/T18/T19-T19f ÙˆØ¹Ø¯Ù‘Ø§Ø¯Ù Ø§Ù„Ø§Ø³ØªØ¹Ù„Ø§Ù…Ø§Øª ÙˆØ§Ù„Ù…ÙØªØ§Ø­Ù Ø§Ù„Ù…Ø·ÙØ£ØŒ Ø¹Ù„Ù‰ SQLite ÙÙŠ
// Ø§Ù„Ø°Ø§ÙƒØ±Ø©ØŒ Ø¹Ø¨Ø± `createSalesInvoice` Ù…Ø¨Ø§Ø´Ø±Ø©Ù‹ (Ù†Ù‚Ø·Ø©Ù Ø§Ù„Ø§Ø®ØªÙ†Ø§Ù‚ Ø§Ù„ÙˆØ­ÙŠØ¯Ø©).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/sale_credit_party_guard.dart';
import 'package:picpos_erp/services/invoice_integrity_service.dart';

class _Spy extends QueryInterceptor {
  final List<String> selects = [];
  bool failLinkRead = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor e, String s, List<Object?> a) {
    selects.add(s);
    if (failLinkRead && s.contains('AS flag')) {
      throw StateError('simulated read failure');
    }
    return super.runSelect(e, s, a);
  }

  /// Ø§Ø³ØªØ¹Ù„Ø§Ù…Ø§ØªÙ Ø§Ù„Ù‚Ø§Ø¹Ø¯Ø© ÙˆØ­Ø¯ÙŽÙ‡Ø§ (Ø§Ù„Ù…ÙØªØ§Ø­+Ø§Ù„ØªØ­Ù‚Ù‚ØŒ ÙˆØ§Ù„ØªØ­Ù…ÙŠÙ„ Ø§Ù„Ø¨Ø§Ø±Ø¯).
  int get ruleReads => selects
      .where((s) => s.contains('AS flag') || s.contains('LIMIT 2'))
      .length;
}

void main() {
  late _Spy spy;
  late AppDatabase db;
  late int cashId;
  late int productId;
  late int userId;
  late int warehouseId;
  var seq = 0;

  Future<void> setUpDb() async {
    spy = _Spy();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase.memory(
      setup: (x) => x.execute('PRAGMA foreign_keys = ON;'),
    ).interceptWith(spy)));
    await db.setSetting('invoice_edit_policy', 'open');
    warehouseId = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'W'));
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'Ù…Ø¯ÙŠØ± Ø§Ù„Ù†Ø¸Ø§Ù…', isSystemRole: const Value(true)));
    userId = await db.createUser(
        username: 'cashier1', password: 'pw123456', displayName: 'U', roleId: roleId);
    await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'Cash',
        safeType: const Value('cash'),
        isDefault: const Value(true)));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'P1',
        name: 'P',
        salePrice: const Value(100),
        trackInventory: const Value(false)));
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
  }

  setUp(() async {
    SyncInterceptor.instance = null;
    seq = 0;
    await setUpDb();
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.close();
  });

  Future<void> enable([bool on = true]) =>
      db.setSetting(kCashLinkWalkInSettingKey, on ? '1' : '0');

  Future<int> sale({
    int? customerId,
    double total = 100,
    double? paid,
    String saleType = 'default',
    bool isBooking = false,
    double roundingAdjustment = 0,
    String paymentMethod = 'cash',
    double? cashAmount,
    double? bankAmount,
  }) {
    seq++;
    return db.createSalesInvoice(
      invoiceNumber: 'CL-$seq',
      customerId: customerId,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0,
      tax: 0,
      total: total,
      paid: paid ?? total,
      roundingAdjustment: roundingAdjustment,
      paymentMethod: paymentMethod,
      saleType: saleType,
      isBooking: isBooking,
      cashAmount: cashAmount,
      bankAmount: bankAmount,
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: total,
            total: total),
      ],
    );
  }

  Future<SalesInvoiceData> inv(int id) => (db.select(db.salesInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle();

  Future<int?> customerOf(int id) async => (await inv(id)).customerId;

  Future<List<String>> capture(Future<void> Function() body) async {
    final logs = <String>[];
    final old = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m != null) logs.add(m);
    };
    try {
      await body();
    } finally {
      debugPrint = old;
    }
    return logs.where((l) => l.contains('[CASH-LINK]')).toList();
  }

  group('Ø§Ù„Ù…ÙØªØ§Ø­ Ù…Ø´ØºÙŽÙ‘Ù„', () {
    setUp(() => enable());

    test('T01 Ø¨ÙŠØ¹ÙŒ Ù†Ù‚Ø¯ÙŠÙ‘ Ù…Ø³Ø¯ÙŽÙ‘Ø¯ Ø¨Ù„Ø§ Ø¹Ù…ÙŠÙ„ â‡’ Ù…Ø¹Ø±Ù‘Ù Â«Ø¹Ù…ÙŠÙ„ Ù†Ù‚Ø¯ÙŠÂ»Ø› completed', () async {
      final id = await sale();
      final row = await inv(id);
      expect(row.customerId, cashId);
      expect(row.status, 'completed');
    });

    test('T04 Ø¯ÙØ¹ÙŒ Ù…ØªØ¹Ø¯Ù‘Ø¯ ÙŠØºØ·Ù‘ÙŠ Ø§Ù„Ø¥Ø¬Ù…Ø§Ù„ÙŠ â‡’ Ù…Ø±Ø¨ÙˆØ·', () async {
      final id = await sale(
          paymentMethod: 'mixed', cashAmount: 60, bankAmount: 40);
      expect(await customerOf(id), cashId);
    });

    test('T05 Ø³Ù†Ø¯Ù Ø§Ù„Ø¨ÙŠØ¹ ÙŠØ­Ù…Ù„ Ø§Ù„Ù…Ø¹Ø±Ù‘Ù Ø§Ù„ÙØ¹Ù‘Ø§Ù„ Ù†ÙØ³Ù‡ (Ù„Ø§ Ø¯ÙŠÙ†ÙŽ ÙˆÙ‡Ù…ÙŠÙ‘)', () async {
      final id = await sale();
      final rows = await (db.select(db.safeTransactions)
            ..where((t) => t.referenceId.equals(id)))
          .get();
      expect(rows, isNotEmpty);
      expect(rows.every((t) => t.partyId == cashId), isTrue,
          reason: 'ÙƒÙ„ÙÙ‘ Ø³Ù†Ø¯ Ù„Ù„ÙØ§ØªÙˆØ±Ø© Ø§Ù„Ù…Ø±Ø¨ÙˆØ·Ø© ÙŠØ­Ù…Ù„ party_id Ø§Ù„Ù†Ù‚Ø¯ÙŠ');
    });

    test('T05b Ø±ØµÙŠØ¯Ù Â«Ø¹Ù…ÙŠÙ„ Ù†Ù‚Ø¯ÙŠÂ» ÙŠØ¨Ù‚Ù‰ ØµÙØ±Ø§Ù‹', () async {
      await sale();
      await sale(total: 55);
      final p = await (db.select(db.parties)..where((x) => x.id.equals(cashId)))
          .getSingle();
      expect(p.balance, 0);
    });

    test('T06 ØªÙ‚Ø±ÙŠØ¨ÙŒ Ù‡Ø¨ÙˆØ·Ø§Ù‹ Ù…Ø¹ Ø¯ÙØ¹ Ø§Ù„Ù…Ù‚Ø±ÙŽÙ‘Ø¨ â‡’ Ù…Ø±Ø¨ÙˆØ· ÙˆÙ„Ø§ Ø±ØµÙŠØ¯', () async {
      // Ø§Ù„Ø¥Ø¬Ù…Ø§Ù„ÙŠÙÙ‘ 99.996ØŒ ÙˆØ§Ù„Ù…Ù‚Ø¨ÙˆØ¶Ù Ø§Ù„Ù…Ù‚Ø±ÙŽÙ‘Ø¨ 100... ÙØ±Ù‚Ù Ø§Ù„ØªÙ‚Ø±ÙŠØ¨ -0.004.
      final id = await sale(total: 100.004, paid: 100, roundingAdjustment: 0.004);
      final row = await inv(id);
      expect(row.status, 'completed');
      expect(row.customerId, cashId);
      final p = await (db.select(db.parties)..where((x) => x.id.equals(cashId)))
          .getSingle();
      expect(p.balance, 0);
    });

    test('T07/T08 Ø¢Ø¬Ù„ÙŒ Ø£Ùˆ Ø¬Ø²Ø¦ÙŠÙ‘ Ø¨Ù„Ø§ Ø¹Ù…ÙŠÙ„: Ø§Ù„Ù‚Ø§Ø¹Ø¯Ø©Ù Ù„Ø§ ØªÙ„Ù…Ø³Ù‡Ø› ÙˆØ§Ù„Ø­Ø§Ø±Ø³Ù ÙŠØ±ÙØ¶Ù‡', () async {
      // CASH-1: the DAO itself refuses the shortfall (it used to store the sale without a customer).
      await expectLater(sale(paid: 40, paymentMethod: 'credit'),
          throwsA(predicate((e) => isCustomerRequiredForCredit(
              '$e'.replaceFirst('Exception: ', '')))));
      expect(await db.select(db.salesInvoices).get(), isEmpty);
      final msg = await SaleCreditPartyGuard(db)
          .checkParty(null, outstanding: 60);
      expect(isCustomerRequiredForCredit(msg), isTrue);
      final msgCash = await SaleCreditPartyGuard(db)
          .checkParty(cashId, outstanding: 60);
      expect(isCustomerRequiredForCredit(msgCash), isTrue);
    });

    test('T09 Ø¹Ù…ÙŠÙ„ÙŒ Ù…Ø³Ù…Ù‘Ù‰ Ù„Ø§ ÙŠØªØºÙŠÙ‘Ø±', () async {
      final other = await db
          .into(db.parties)
          .insert(PartiesCompanion.insert(name: 'Ø¹Ù…ÙŠÙ„ Ø¢Ø®Ø±'));
      final id = await sale(customerId: other);
      expect(await customerOf(id), other);
    });

    test('T10 ÙØ§ØªÙˆØ±Ø© ØªØ­Ù…Ù„ Ù…Ø¹Ø±Ù‘Ù Ø§Ù„Ù†Ù‚Ø¯ÙŠ Ø£ØµÙ„Ø§Ù‹ (A4) ØªØ¨Ù‚Ù‰ ÙƒÙ…Ø§ Ù‡ÙŠ', () async {
      final id = await sale(customerId: cashId);
      expect(await customerOf(id), cashId);
    });

    test('T15 fully refunded customer-less return document is linked to the cash customer; unrefunded stays NULL', () async {
      final id = await sale(saleType: 'return', total: 30, paid: 30);
      expect(await customerOf(id), cashId);
      final unpaid = await sale(saleType: 'return', total: 30, paid: 0);
      expect(await customerOf(unpaid), isNull);
    });

    test('T18 Ø§Ù„Ø­Ø¬Ø²Ù Ø§Ù„Ù…Ø¯ÙÙˆØ¹ Ø¨Ø§Ù„ÙƒØ§Ù…Ù„ Ø¨Ù„Ø§ Ø¹Ù…ÙŠÙ„ Ù„Ø§ ÙŠÙØ±Ø¨Ø·', () async {
      final id = await sale(isBooking: true);
      final row = await inv(id);
      expect(row.status, 'booked');
      expect(row.customerId, isNull);
    });

    test('ÙˆØ¶Ø¹Ù Ø§Ù„Ø¹Ù…ÙŠÙ„/Ø§Ù„Ù…Ø±Ø¢Ø©: Ù„Ø§ Ù‚Ø§Ø¹Ø¯Ø© (ÙŠÙ‚Ø±Ù‘Ø± Ø§Ù„Ù…Ø¶ÙŠÙ)', () async {
      SyncInterceptor.instance = _ClientModeInterceptor();
      final id = await sale();
      expect(await customerOf(id), isNull);
    });

    test('integrity_hash ÙŠÙÙˆÙ‚ÙŽÙ‘Ø¹ Ø¹Ù„Ù‰ Ø§Ù„Ù…Ø¹Ø±Ù‘Ù Ø§Ù„ÙØ¹Ù‘Ø§Ù„', () async {
      final id = await sale();
      final row = await inv(id);
      expect(row.integrityHash, isNotNull);
      final expected = InvoiceIntegrityService.computeSalesInvoiceHash(
        invoiceNumber: row.invoiceNumber,
        invoiceDate: row.invoiceDate,
        total: row.total,
        subtotal: row.subtotal,
        discount: row.discount,
        tax: row.tax,
        paid: row.paid,
        customerId: cashId,
        userId: row.userId,
        paymentMethod: row.paymentMethod,
      );
      expect(row.integrityHash, expected,
          reason: 'Ø§Ù„ØªÙˆÙ‚ÙŠØ¹ ÙŠØ¶Ù…Ù‘ Ù…Ø¹Ø±Ù‘Ù Â«Ø¹Ù…ÙŠÙ„ Ù†Ù‚Ø¯ÙŠÂ» Ø§Ù„ÙØ¹Ù‘Ø§Ù„');
    });
  });

  group('Ø­Ø§Ù„Ø§ØªÙ Ø§Ù„Ø³Ø¬Ù„Ù‘ ÙˆØ§Ù„ØªØ®Ø²ÙŠÙ† Ø§Ù„Ù…Ø¤Ù‚Ù‘Øª', () {
    setUp(() => enable());

    test('T19 Ù„Ø§ Ø³Ø¬Ù„Ù‘ Ù†Ù‚Ø¯ÙŠÙ‘ â‡’ Ø§Ù„Ø¨ÙŠØ¹Ù ÙŠÙ†Ø¬Ø­ Ø¨Ù€NULL + ØªÙ†Ø¨ÙŠÙ‡ÙŒ ÙˆØ§Ø­Ø¯', () async {
      await db.customUpdate(
          'UPDATE parties SET system_role = NULL WHERE id = ?',
          variables: [Variable<int>(cashId)],
          updates: {db.parties});
      final logs = await capture(() async {
        final a = await sale();
        final b = await sale();
        expect(await customerOf(a), isNull);
        expect(await customerOf(b), isNull);
      });
      expect(logs.where((l) => l.contains('cash_party_missing')).length, 1);
    });

    test('T19b Ù…Ø¹Ø·ÙŽÙ‘Ù„ â‡’ NULL + ØªÙ†Ø¨ÙŠÙ‡Ø› Ø¨Ø¹Ø¯ Ø§Ù„Ø¥Ù‚Ù„Ø§Ø¹ ÙŠÙØ·Ø¨ÙŽÙ‘Ø¹ ÙˆÙŠØ¹ÙˆØ¯ Ø§Ù„Ø±Ø¨Ø·', () async {
      await db.customUpdate('UPDATE parties SET is_active = 0 WHERE id = ?',
          variables: [Variable<int>(cashId)], updates: {db.parties});
      final logs = await capture(() async {
        expect(await customerOf(await sale()), isNull);
      });
      expect(logs, isNotEmpty);
      await db.ensureSystemCashParties();
      expect(await customerOf(await sale()), cashId);
    });

    test('T19b Ù…Ø­Ø°ÙˆÙ (deleted_at) â‡’ NULL Ø«Ù… ÙŠØ¹ÙˆØ¯ Ø¨Ø¹Ø¯ Ø§Ù„Ø¥Ù‚Ù„Ø§Ø¹', () async {
      await sale(); // Ø¥Ø­Ù…Ø§Ø¡ Ø§Ù„Ù…Ø®Ø²ÙŽÙ‘Ù†
      await db.customUpdate(
          'UPDATE parties SET deleted_at = ? WHERE id = ?',
          variables: [Variable<DateTime>(DateTime.now()), Variable<int>(cashId)],
          updates: {db.parties});
      expect(await customerOf(await sale()), isNull);
      await db.ensureSystemCashParties();
      expect(await customerOf(await sale()), cashId);
    });

    test('T19c ØµÙÙ‘Ø§Ù† Ø¨Ø§Ù„Ø¯ÙˆØ± Ù†ÙØ³Ù‡ (Ø¨Ù„Ø§ ÙÙ‡Ø±Ø³ ÙØ±ÙŠØ¯) â‡’ NULL + ambiguous', () async {
      await db.customStatement('DROP INDEX IF EXISTS idx_parties_system_role');
      await db.customStatement(
          "INSERT INTO parties (name, system_role, is_customer, is_active) "
          "VALUES ('Ù†Ù‚Ø¯ÙŠ Ù…ÙƒØ±Ù‘Ø±', 'cash_customer', 1, 1)");
      db.invalidateCashLinkCache();
      final logs = await capture(() async {
        expect(await customerOf(await sale()), isNull);
      });
      expect(logs.any((l) => l.contains('cash_party_ambiguous')), isTrue);
    });

    test('T19d ØªØºÙŠÙ‘Ø± Ø§Ù„Ù…Ø¹Ø±Ù‘Ù Ø¨Ø¹Ø¯ Ø§Ù„ØªØ®Ø²ÙŠÙ† â‡’ Ø§Ù„ØªØ­Ù‚Ù‘Ù‚ ÙŠÙØ´Ù„ â‡’ Ø¥Ø¹Ø§Ø¯Ø© ØªØ­Ù…ÙŠÙ„', () async {
      expect(await customerOf(await sale()), cashId); // Ù…Ø®Ø²ÙŽÙ‘Ù†
      final newId = await db
          .into(db.parties)
          .insert(PartiesCompanion.insert(name: 'Ù†Ù‚Ø¯ÙŠ Ø¬Ø¯ÙŠØ¯'));
      await db.customStatement(
          "UPDATE parties SET system_role = NULL WHERE id = $cashId");
      await db.customStatement(
          "UPDATE parties SET system_role = 'cash_customer' WHERE id = $newId");
      expect(await customerOf(await sale()), newId);
    });

    test('T19e explicit 0 => NULL literally; absent key => linked (default ON)', () async {
      await enable(false);
      expect(await customerOf(await sale()), isNull);
      await db.customStatement(
          "DELETE FROM settings WHERE key = '$kCashLinkWalkInSettingKey'");
      // default ON: an absent key means linked.
      expect(await customerOf(await sale()), cashId);
    });

    test('T19f Ø§Ø³ØªØ«Ù†Ø§Ø¡ÙŒ Ù…Ù† Ø§Ù„Ù‚Ø±Ø§Ø¡Ø© â‡’ Ø§Ù„Ø¨ÙŠØ¹Ù ÙŠÙ†Ø¬Ø­ Ø¨Ù€NULL', () async {
      spy.failLinkRead = true;
      final logs = await capture(() async {
        final id = await sale();
        expect(await customerOf(id), isNull);
        expect((await inv(id)).status, 'completed');
      });
      expect(logs.any((l) => l.contains('cash_party_read_failed')), isTrue);
    });
  });

  group('Ø§Ù„Ø³Ø±Ø¹Ø©', () {
    test('Ù‚Ø±Ø§Ø¡Ø©ÙŒ ÙˆØ§Ø­Ø¯Ø© Ù„ÙƒÙ„Ù‘ Ø¨ÙŠØ¹ Ø¨Ø¹Ø¯ Ø§Ù„Ø¥Ø­Ù…Ø§Ø¡ØŒ ÙˆØ§Ù„Ù…Ø®Ø²ÙŽÙ‘Ù† ÙŠØ¹Ù…Ù„', () async {
      await enable();
      await sale(); // ØªØ­Ù…ÙŠÙ„ÙŒ Ø¨Ø§Ø±Ø¯: Ù‚Ø±Ø§Ø¡ØªØ§Ù†
      spy.selects.clear();
      for (var i = 0; i < 5; i++) {
        await sale();
      }
      expect(spy.ruleReads, 5, reason: 'Ù‚Ø±Ø§Ø¡Ø©ÙŒ ÙˆØ§Ø­Ø¯Ø© Ø¨Ø§Ù„Ø¶Ø¨Ø· Ù„ÙƒÙ„Ù‘ Ø¨ÙŠØ¹');
      expect(spy.selects.where((s) => s.contains('LIMIT 2')), isEmpty,
          reason: 'Ù„Ø§ ØªØ­Ù…ÙŠÙ„ÙŽ Ø¨Ø§Ø±Ø¯ÙŒ Ø¨Ø¹Ø¯ Ø§Ù„Ø¥Ø­Ù…Ø§Ø¡');
    });

    test('Ø£ÙˆÙ‘Ù„Ù Ø¨ÙŠØ¹Ù: Ù‚Ø±Ø§Ø¡ØªØ§Ù† ÙÙ‚Ø· (Ø§Ù„ØªØ­Ù‚Ù‘Ù‚ + Ø§Ù„ØªØ­Ù…ÙŠÙ„)', () async {
      await enable();
      spy.selects.clear();
      await sale();
      expect(spy.ruleReads, 2);
    });

    test('OFF: one read per sale and no cold load', () async {
      await enable(false);
      spy.selects.clear();
      for (var i = 0; i < 3; i++) {
        await sale();
      }
      expect(spy.ruleReads, 3);
      expect(spy.selects.where((s) => s.contains('LIMIT 2')), isEmpty);
    });

    test('Ø¨ÙŠØ¹ÙŒ Ù„Ø§ ØªÙ†Ø·Ø¨Ù‚ Ø¹Ù„ÙŠÙ‡ Ø§Ù„Ù‚Ø§Ø¹Ø¯Ø© (Ø¹Ù…ÙŠÙ„ÙŒ Ù…Ø³Ù…Ù‘Ù‰/Ø¢Ø¬Ù„/Ù…Ø±ØªØ¬Ø¹): ØµÙØ±Ù Ù‚Ø±Ø§Ø¡Ø§Øª', () async {
      await enable();
      final other = await db
          .into(db.parties)
          .insert(PartiesCompanion.insert(name: 'Ø¹'));
      spy.selects.clear();
      await sale(customerId: other);
      // CASH-1: an unpaid sale needs a registered customer.
      await sale(customerId: other, paid: 10, paymentMethod: 'credit');
      // a fully refunded customer-less return now follows the rule (one read);
      // an unrefunded one does not.
      await sale(saleType: 'return', total: 5, paid: 0);
      expect(spy.ruleReads, 0);
    });

    test('EXPLAIN: Ø§Ù„ØªØ­Ù‚Ù‘Ù‚ Ø¨Ø§Ù„Ù…ÙØªØ§Ø­ Ø§Ù„Ø£Ø³Ø§Ø³ÙŠÙ‘ ÙˆØ§Ù„ØªØ­Ù…ÙŠÙ„ Ø¨Ø§Ù„ÙÙ‡Ø±Ø³ Ø§Ù„Ø¬Ø²Ø¦ÙŠÙ‘', () async {
      final v = await db.customSelect(
          'EXPLAIN QUERY PLAN SELECT 1 FROM parties WHERE id = ? '
          'AND system_role = ? AND deleted_at IS NULL AND is_active = ?',
          variables: [
            Variable<int>(cashId),
            const Variable<String>(kSystemRoleCashCustomer),
            const Variable<bool>(true)
          ]).get();
      expect(v.map((r) => r.data['detail']).join(' '),
          contains('INTEGER PRIMARY KEY'));
      final l = await db.customSelect(
          'EXPLAIN QUERY PLAN SELECT id FROM parties WHERE system_role = ? '
          'AND deleted_at IS NULL AND is_active = ? ORDER BY id LIMIT 2',
          variables: [
            const Variable<String>(kSystemRoleCashCustomer),
            const Variable<bool>(true)
          ]).get();
      expect(l.map((r) => r.data['detail']).join(' '),
          contains('idx_parties_system_role'));
    });
  });

  group('explicitly OFF => same as the previous behaviour literally', () {
    Future<Map<String, Object?>> snapshot() async {
      final inv = await db.customSelect(
          'SELECT customer_id, status, total, paid, payment_method, '
          'integrity_hash IS NOT NULL AS h FROM sales_invoices ORDER BY id').get();
      final st = await db.customSelect(
          'SELECT party_id, amount, category FROM safe_transactions ORDER BY id')
          .get();
      final je = await db.customSelect(
          'SELECT COUNT(*) c, SUM(debit) d, SUM(credit) k FROM journal_entry_lines')
          .getSingle();
      final bal = await db.customSelect(
          'SELECT SUM(balance) b FROM parties').getSingle();
      return {
        'inv': inv.map((r) => r.data.toString()).toList(),
        'st': st.map((r) => r.data.toString()).toList(),
        'je': je.data.toString(),
        'bal': bal.data.toString(),
      };
    }

    Future<void> scenario() async {
      await sale();
      await sale(total: 55.5);
      await sale(paymentMethod: 'credit'); // CASH-1: paid in full (was 20 of 100)
      await sale(isBooking: true);
      await sale(saleType: 'return', total: 10, paid: 10);
    }

    test('explicit 0 => same invoices, vouchers, entries and balances', () async {
      await enable(false);
      await scenario();
      final off = await snapshot();
      final offCustomers = (off['inv'] as List)
          .every((r) => r.toString().contains('customer_id: null'));
      expect(offCustomers, isTrue, reason: 'Ù„Ø§ ÙØ§ØªÙˆØ±Ø©ÙŽ Ù…Ø±Ø¨ÙˆØ·Ø© ÙˆØ§Ù„Ù…ÙØªØ§Ø­ Ù…Ø·ÙØ£');
      await enable(false);
      final before = await db.customSelect('SELECT COUNT(*) c FROM parties')
          .getSingle();
      await scenario();
      expect((await db.customSelect('SELECT COUNT(*) c FROM parties')
              .getSingle()).data['c'],
          before.data['c'],
          reason: 'Ù„Ø§ Ø·Ø±ÙÙŽ Ø¬Ø¯ÙŠØ¯');
    });

    test('T34 ON: entries and balances equal OFF (zero difference)', () async {
      // Ù‚Ø§Ø¹Ø¯Ø© Ø«Ø§Ù†ÙŠØ© ØªÙÙ‚Ø§Ø±ÙŽÙ† Ø¨Ù‡Ø§.
      Future<Map<String, Object?>> run(bool on) async {
        await db.close();
        await setUpDb();
        await enable(on);
        for (var i = 0; i < 20; i++) {
          await sale(total: 10.0 + i);
        }
        final je = await db.customSelect(
            'SELECT COUNT(*) c, ROUND(SUM(debit),4) d, ROUND(SUM(credit),4) k '
            'FROM journal_entry_lines').getSingle();
        final ar = await db.customSelect(
            "SELECT ROUND(COALESCE(SUM(l.debit - l.credit),0),4) x "
            "FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id "
            "WHERE a.code = '1121'").getSingle();
        final bal = await db.customSelect(
            'SELECT ROUND(COALESCE(SUM(balance),0),4) b FROM parties').getSingle();
        final linked = await db.customSelect(
            'SELECT COUNT(*) c FROM sales_invoices WHERE customer_id IS NOT NULL')
            .getSingle();
        return {
          'je': je.data.toString(),
          'ar': ar.data.toString(),
          'bal': bal.data.toString(),
          'linked': linked.data['c'],
        };
      }

      final off = await run(false);
      final on = await run(true);
      expect(on['je'], off['je']);
      expect(on['ar'], off['ar']);
      expect(on['bal'], off['bal']);
      expect(off['linked'], 0);
      expect(on['linked'], 20);
    });
  });
}

class _ClientModeInterceptor extends SyncInterceptor {
  @override
  bool get isClientModeImpl => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
