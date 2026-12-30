// WP3b — حلُّ تعارضات «غرض واحد ↔ حساب واحد» + المحلّل الوحيد لحساب المخزون
// حسب نوع الصنف + الوضع الصارم/تحذير السقوط الصامت + إصلاح الإقلاع.
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_audit.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_audit_service.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_registry.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/services/inventory_service.dart';

class _StubSettingsRepo implements ISettingsRepository {
  @override
  Future<String?> getSetting(String key) async => null;
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<List<String>> _snapshot(AppDatabase db) async {
  final accts = await db.select(db.accounts).get();
  final maps = await db.select(db.accountMappings).get();
  return [
    ...accts.map((a) => 'A:$a'),
    ...maps.map((m) => 'M:$m'),
  ]..sort();
}

Future<double> _net(AppDatabase db, String code) async {
  final acc = (await db.getAccountByCode(code))!;
  final r = await db.customSelect(
    'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c '
    'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
    'WHERE l.account_id = ? AND e.is_deleted = 0',
    variables: [Variable.withInt(acc.id)],
  ).getSingle();
  return (r.data['d'] as num).toDouble() - (r.data['c'] as num).toDouble();
}

Future<int> _lineCount(AppDatabase db, String code) async {
  final acc = (await db.getAccountByCode(code))!;
  final r = await db.customSelect(
    'SELECT COUNT(*) AS n FROM journal_entry_lines WHERE account_id = ?',
    variables: [Variable.withInt(acc.id)],
  ).getSingle();
  return (r.data['n'] as num).toInt();
}

void main() {
  late AppDatabase db;
  setUp(() async {
    AccountConfigGate.resetForTest();
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
  });
  tearDown(() => db.close());

  group('conflicts resolved on a fresh DB', () {
    test('retired purposes are gone from the map, the registry and the mappings', () async {
      for (final k in kRetiredPurposes.keys) {
        expect(AccountingDao.accountPurposes.containsKey(k), isFalse, reason: k);
        expect(kAccountPurposeByKey.containsKey(k), isFalse, reason: k);
        final rows = await (db.select(db.accountMappings)
              ..where((m) => m.purpose.equals(k)))
            .get();
        expect(rows, isEmpty, reason: k);
      }
      expect(kRetiredPurposes.keys.toSet(),
          {'purchases', 'discount_received', 'op_expenses'});
    });

    test('no two purposes share an account (cogs / purchase_discount / misc_expense / opening_equity)', () async {
      final r = await AccountPurposeAudit.run(db);
      expect(r.sharedPairs, isEmpty);
      expect((await db.getAccountByPurpose('cogs'))!.code, '5211');
      expect((await db.getAccountByPurpose('purchase_discount'))!.code, '4316');
      expect((await db.getAccountByPurpose('misc_expense'))!.code, '6214');
    });

    test('opening_equity has its own account 318, distinct from retained_earnings 313', () async {
      final opening = (await db.getAccountByPurpose('opening_equity'))!;
      final retained = (await db.getAccountByPurpose('retained_earnings'))!;
      expect(opening.code, '318');
      expect(retained.code, '313');
      expect(opening.id, isNot(retained.id));
      expect(opening.accountType, 'equity');
      expect(opening.normalBalance, 'credit');
      expect(opening.accountNature, 'detail');
    });

    test('sales_return (4211) and sales_discount (4212) are contra_revenue', () async {
      final ret = (await db.getAccountByPurpose('sales_return'))!;
      final disc = (await db.getAccountByPurpose('sales_discount'))!;
      expect(ret.code, '4211');
      expect(disc.code, '4212');
      expect(ret.accountType, 'contra_revenue');
      expect(disc.accountType, 'contra_revenue');
    });

    test('new accounts exist, are active detail (leaf) accounts and are mapped', () async {
      const expected = {
        'packaging': '1132',
        'semi_finished': '1139',
        'finished_goods': '1134',
        'loyalty_liability': '2136',
        'opening_equity': '318',
        'fx_gain_loss': '6313',
      };
      for (final e in expected.entries) {
        final acc = await db.getLeafAccountByPurpose(e.key);
        expect(acc, isNotNull, reason: e.key);
        expect(acc!.code, e.value, reason: e.key);
        expect(acc.isActive, isTrue, reason: e.key);
        expect(acc.accountNature, 'detail', reason: e.key);
        expect(acc.deletedAt, isNull, reason: e.key);
        final rows = await (db.select(db.accountMappings)
              ..where((m) => m.purpose.equals(e.key) & m.costCenterId.isNull()))
            .get();
        expect(rows.length, 1, reason: '${e.key} must have exactly one global mapping');
      }
      final semi = (await db.getAccountByCode('1139'))!;
      expect(semi.accountType, 'asset');
      expect((await db.getAccountById(semi.parentId!))!.code, '113');
      final loyalty = (await db.getAccountByCode('2136'))!;
      expect(loyalty.accountType, 'liability');
      expect(loyalty.normalBalance, 'credit');
      expect((await db.getAccountById(loyalty.parentId!))!.code, '213');
    });

    test('loyalty_liability account is created; only the loyalty posting files use it', () async {
      // قرار المحاسب: الاستبدال خصمٌ قبل الضريبة مدينُه 2136، والكسب دائنُه 2136.
      // فلا قيود على 2136 في قاعدة جديدة، والمستعملون محصورون عمداً في هذه الملفات.
      expect(await _lineCount(db, '2136'), 0);
      const allowed = {
        'lib/data/database/loyalty_redeem_ledger.dart',
        // المرحلة 3: قيد انتهاء الصلاحية (مدين 2136 / دائن 415) في ملفّ الدفتر الجديد.
        'lib/data/database/loyalty_points_ledger.dart',
        'lib/data/database/daos/accounting_autopost_sales_return_dao.dart',
        'lib/data/database/daos/loyalty_flow_dao.dart',
        'lib/services/journal_entry_factory.dart',
        // قراءةٌ فقط: تقرير المرتجعات يطرح ما استُبدل بالنقاط من صافي المبيعات.
        'lib/data/reporting/datasets/sales/sales_returns.dart',
      };
      final users = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path.endsWith('.g.dart')) continue;
        final p = f.path.replaceAll('\\', '/');
        if (p.contains('/account_purposes/') || p.endsWith('accounting_dao_reads.dart')) continue;
        if (f.readAsStringSync().contains("'loyalty_liability'") &&
            !allowed.contains(p)) {
          users.add(p);
        }
      }
      expect(users, isEmpty, reason: users.join(', '));
    });

    test('1138 (goods in transit) is still created by ensureStagedTransferAccounts, 1139 is semi-finished', () async {
      expect((await db.getAccountByPurpose('goods_in_transit'))!.code, '1138');
      expect((await db.getAccountByPurpose('semi_finished'))!.code, '1139');
    });
  });

  group('startup repair', () {
    test('idempotent: a second run changes nothing and reports nothing', () async {
      final before = await _snapshot(db);
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
      expect(await _snapshot(db), before);
    });

    test('legacy DB: missing accounts/mappings are re-created, nothing is deleted', () async {
      final mappingsBefore = (await db.select(db.accountMappings).get()).length;
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
          "DELETE FROM account_mappings WHERE purpose IN ('semi_finished','loyalty_liability','opening_equity')");
      await db.customStatement("DELETE FROM accounts WHERE code IN ('1139','2136','318')");
      await db.customStatement('PRAGMA foreign_keys = ON');
      final first = await db.ensureAccountPurposeConfiguration();
      expect(first.where((m) => m.startsWith('created account')), hasLength(3), reason: first.join(' | '));
      expect((await db.getAccountByPurpose('semi_finished'))!.code, '1139');
      expect((await db.getAccountByPurpose('loyalty_liability'))!.code, '2136');
      expect((await db.getAccountByPurpose('opening_equity'))!.code, '318');
      expect((await db.select(db.accountMappings).get()).length, mappingsBefore);
      final snap = await _snapshot(db);
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
      expect(await _snapshot(db), snap);
    });

    test('legacy opening_equity on 313 WITH postings keeps its mapping and the audit warns', () async {
      final retained = (await db.getAccountByCode('313'))!;
      final cash = (await db.getAccountByCode('1111'))!;
      await db.setAccountMapping('opening_equity', retained.id);
      await db.createJournalEntry(
        description: 'legacy opening',
        date: DateTime(2026, 1, 1),
        lines: [
          JournalLine(accountId: cash.id, debit: 500),
          JournalLine(accountId: retained.id, credit: 500),
        ],
        referenceType: 'opening_balance',
        referenceId: 1,
        isAutoPosted: true,
      );
      final actions = await db.ensureAccountPurposeConfiguration();
      expect(actions.any((m) => m.startsWith('opening_equity kept')), isTrue, reason: actions.join(' | '));
      expect((await db.getAccountByPurpose('opening_equity'))!.code, '313');
      final r = await AccountPurposeAudit.run(db);
      expect(r.find('opening_equity')!.issues, contains(AccountPurposeIssue.sharedAccount));
      expect(r.sharedPairs, ['opening_equity+retained_earnings']);
      // idempotent while the situation persists.
      final snap = await _snapshot(db);
      await db.ensureAccountPurposeConfiguration();
      expect(await _snapshot(db), snap);
    });

    test('legacy opening_equity on 313 WITHOUT postings is repointed to 318', () async {
      final retained = (await db.getAccountByCode('313'))!;
      await db.setAccountMapping('opening_equity', retained.id);
      final actions = await db.ensureAccountPurposeConfiguration();
      expect(actions.any((m) => m.startsWith('repointed opening_equity -> 318')), isTrue,
          reason: actions.join(' | '));
      expect((await db.getAccountByPurpose('opening_equity'))!.code, '318');
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
    });

    test('legacy retired purposes: rows removed, a custom op_expenses mapping moves to misc_expense', () async {
      final other = (await db.getAccountByCode('6213'))!;
      final cogs = (await db.getAccountByCode('5211'))!;
      final disc = (await db.getAccountByCode('4316'))!;
      await db.into(db.accountMappings).insert(AccountMappingsCompanion.insert(
          purpose: 'purchases', accountId: cogs.id));
      await db.into(db.accountMappings).insert(AccountMappingsCompanion.insert(
          purpose: 'discount_received',
          accountId: disc.id,
          description: const Value('Default mapping for discount_received')));
      await db.into(db.accountMappings).insert(AccountMappingsCompanion.insert(
          purpose: 'op_expenses',
          accountId: other.id,
          description: const Value('user choice')));
      final actions = await db.ensureAccountPurposeConfiguration();
      for (final k in kRetiredPurposes.keys) {
        final rows = await (db.select(db.accountMappings)..where((m) => m.purpose.equals(k))).get();
        expect(rows, isEmpty, reason: '$k: ${actions.join(' | ')}');
      }
      expect((await db.getAccountByPurpose('misc_expense'))!.code, '6213',
          reason: 'a user-edited alias mapping was the effective one before');
      expect((await db.getAccountByPurpose('purchase_discount'))!.code, '4316');
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
    });

    test('legacy revenue-typed 4211/4212 are re-typed contra_revenue (idempotent)', () async {
      await db.customStatement("UPDATE accounts SET account_type = 'revenue' WHERE code IN ('4211','4212')");
      final r1 = await AccountPurposeAudit.run(db);
      expect(r1.find('sales_return')!.issues, contains(AccountPurposeIssue.wrongKind));
      final actions = await db.ensureAccountPurposeConfiguration();
      expect(actions.where((m) => m.contains('-> contra_revenue')), hasLength(2));
      final r2 = await AccountPurposeAudit.run(db);
      expect(r2.countIssue(AccountPurposeIssue.wrongKind), 0);
      expect(await db.ensureAccountPurposeConfiguration(), isEmpty);
    });
  });

  group('boot check: strict mode + silent-fallback warning', () {
    test('fresh DB is valid in both modes', () async {
      final s = AccountPurposeAuditService(db);
      expect(await s.isStrictModeEnabled(), isFalse, reason: 'default OFF');
      expect(await s.isConfigurationValid(), isTrue);
      expect(await s.isConfigurationValid(strict: true), isTrue);
    });

    test('OFF: silent fallback still works, WARN once per purpose', () async {
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'receivables'");
      AccountConfigGate.resetForTest();
      final a = await db.getAccountByPurpose('receivables');
      final b = await db.getAccountByPurpose('receivables');
      expect(a!.code, '1121');
      expect(b!.code, '1121');
      expect(AccountConfigGate.fallbackWarnings, 1, reason: 'once per purpose');
      expect(AccountConfigGate.warnedPurposes, {'receivables'});
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'payables'");
      await db.getAccountByPurpose('payables');
      expect(AccountConfigGate.fallbackWarnings, 2);
      expect(AccountConfigGate.warnedPurposes, {'receivables', 'payables'});
    });

    test('mapped purposes never warn', () async {
      AccountConfigGate.resetForTest();
      await db.getAccountByPurpose('cash');
      await db.getAccountByPurpose('sales');
      expect(AccountConfigGate.fallbackWarnings, 0);
    });

    test('ON: unmapped purpose throws a typed exception; mapped purposes still resolve', () async {
      await db.setSetting(kAccountConfigStrictKey, 'true');
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'receivables'");
      await expectLater(
        db.getAccountByPurpose('receivables'),
        throwsA(isA<AccountPurposeNotMappedException>()
            .having((e) => e.purpose, 'purpose', 'receivables')
            .having((e) => e.fallbackCode, 'fallbackCode', '1121')),
      );
      await expectLater(db.getLeafAccountByPurpose('receivables'),
          throwsA(isA<AccountPurposeNotMappedException>()));
      expect((await db.getAccountByPurpose('cash'))!.code, '1111');
      // a purpose unknown to the map is not a "fallback" — still null, no throw.
      expect(await db.getAccountByPurpose('no_such_purpose'), isNull);
      // turning it off restores the permissive behaviour.
      await db.setSetting(kAccountConfigStrictKey, 'false');
      expect((await db.getAccountByPurpose('receivables'))!.code, '1121');
    });

    test('isConfigurationValid: strict is stricter than the default (non-mandatory problems)', () async {
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'petty_cash'");
      final s = AccountPurposeAuditService(db);
      expect(await s.isConfigurationValid(strict: false), isTrue,
          reason: 'petty_cash is not mandatory');
      expect(await s.isConfigurationValid(strict: true), isFalse);
      expect(await s.isConfigurationValid(), isTrue, reason: 'setting OFF');
      await db.setSetting(kAccountConfigStrictKey, 'true');
      expect(await s.isConfigurationValid(), isFalse, reason: 'setting ON');
    });

    test('startup: strict ON + invalid config sets commercialOperationBlocked (nothing is blocked); OFF never does', () async {
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'receivables'");
      AccountConfigGate.resetForTest();
      await logAccountPurposeAuditAtStartup(db);
      expect(AccountConfigGate.commercialOperationBlocked, isFalse, reason: 'strict OFF');

      await db.setSetting(kAccountConfigStrictKey, 'true');
      await logAccountPurposeAuditAtStartup(db);
      expect(AccountConfigGate.commercialOperationBlocked, isTrue);
      expect(AccountConfigGate.blockedReason, contains('errors='));

      // a valid configuration clears the flag again.
      await db.ensureAccountPurposeConfiguration();
      final recv = (await db.getAccountByCode('1121'))!;
      await db.setAccountMapping('receivables', recv.id);
      await logAccountPurposeAuditAtStartup(db);
      expect(AccountConfigGate.commercialOperationBlocked, isFalse);
    });
  });

  group('inventory account by product type (single resolver)', () {
    test('resolver maps each product type to its purpose and account code', () async {
      const byType = {
        'raw_material': ('raw_materials', '1131'),
        'packaging': ('packaging', '1132'),
        'semi_finished': ('semi_finished', '1139'),
        'finished_goods': ('finished_goods', '1134'),
        'general': ('inventory', '1136'),
      };
      for (final e in byType.entries) {
        expect(inventoryPurposeForPosting(e.key), e.value.$1, reason: e.key);
        expect(inventoryAccountPurposeForProduct(e.key), e.value.$1, reason: e.key);
        expect((await db.inventoryAccountForProductType(e.key))!.code, e.value.$2, reason: e.key);
      }
      // unknown / null / service → inventory (today's behaviour), never throws.
      for (final t in [null, '', 'service', 'weird']) {
        expect(inventoryPurposeForPosting(t), 'inventory');
      }
    });

    test('SALES SIDE (DEFECT-096 / DEFECT-028 phase B): COGS/inventory legs follow the product type', () async {
      // القرار (2026-11، المحاسب): قيد تكلفة المبيعات/مرتجع البيع يُقيَّد على
      // حساب مخزون نوع الصنف نفسه (كالشراء)، لا على 1136 لكل الأنواع — كان هذا
      // الاختبار يثبّت السلوك القديم («WP4/5») فقُلب هنا بقرار. السلوك الفعلي
      // بالأرقام في test/integration/cogs_by_inventory_type_test.dart.
      const salesFiles = [
        'lib/data/database/daos/accounting_autopost_cash_sale_dao.dart',
        'lib/data/database/daos/accounting_autopost_documents_dao.dart',
        'lib/data/database/daos/accounting_autopost_sales_return_dao.dart',
      ];
      for (final f in salesFiles) {
        final src = File(f).readAsStringSync();
        expect(src.contains('cogsJournalLines'), isTrue,
            reason: '$f builds the COGS legs per inventory account of the item type');
      }
      final resolver = File('lib/data/database/account_purposes/inventory_account_resolver.dart')
          .readAsStringSync();
      expect(resolver.contains('inventoryPurposeForPosting'), isTrue);
      const accountByType = {
        'raw_material': '1131',
        'packaging': '1132',
        'semi_finished': '1139',
        'finished_goods': '1134',
        'general': '1136',
      };
      for (final e in accountByType.entries) {
        expect((await db.inventoryAccountForProductType(e.key))!.code, e.value,
            reason: 'sales-side account for ${e.key}');
      }
    });
  });
  group('purchases / production / adjustments / transfers use the same account per type', () {
    late int warehouseId;
    late int supplierId;
    final ids = <String, int>{};

    Future<int> product(String type, String code) => db.insertProduct(
          ProductsCompanion.insert(
            code: code,
            name: 'P-$code',
            salePrice: const Value(0),
            costPrice: const Value(10),
            trackInventory: const Value(true),
            productType: Value(type),
          ),
        );

    Future<void> buy(int productId, double qty, double cost) =>
        db.createPurchaseInvoice(
          supplierId: supplierId,
          warehouseId: warehouseId,
          userId: 1,
          paid: 0,
          paymentMethod: 'credit',
          invoiceDate: DateTime.now(),
          items: [
            PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: productId,
              quantity: qty,
              unitCost: cost,
              total: qty * cost,
            ),
          ],
        );

    setUp(() async {
      warehouseId = (await db.getDefaultWarehouse())!.id;
      supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
      ));
      ids['raw_material'] = await product('raw_material', 'RM');
      ids['packaging'] = await product('packaging', 'PK');
      ids['semi_finished'] = await product('semi_finished', 'SF');
      ids['finished_goods'] = await product('finished_goods', 'FG');
      ids['general'] = await product('general', 'GN');
    });

    test('a purchase of each product type debits that type\'s inventory account', () async {
      const codeByType = {
        'raw_material': '1131',
        'packaging': '1132',
        'semi_finished': '1139',
        'finished_goods': '1134',
        'general': '1136',
      };
      var n = 1;
      for (final e in codeByType.entries) {
        await buy(ids[e.key]!, 10, 10); // 100 each
        expect(await _net(db, e.value), closeTo(100, 1e-6),
            reason: '${e.key} → ${e.value}');
        n++;
      }
      expect(n, 6);
      // each inventory account got only its own purchase (no cross-posting).
      for (final code in codeByType.values) {
        expect(await _net(db, code), closeTo(100, 1e-6), reason: code);
      }
    });

    test('a mixed invoice splits per type and stays balanced', () async {
      final inv = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: 1,
        paid: 0,
        paymentMethod: 'credit',
        invoiceDate: DateTime.now(),
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: ids['raw_material']!, quantity: 6, unitCost: 100, total: 600),
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: ids['packaging']!, quantity: 2, unitCost: 50, total: 100),
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: ids['general']!, quantity: 3, unitCost: 100, total: 300),
        ],
      );
      expect(inv, greaterThan(0));
      expect(await _net(db, '1131'), closeTo(600, 1e-6));
      expect(await _net(db, '1132'), closeTo(100, 1e-6));
      expect(await _net(db, '1136'), closeTo(300, 1e-6));
      expect(await _net(db, '1134'), closeTo(0, 1e-6));
    });

    test('re-posting a purchase (autoPostPurchase template) uses the same per-type accounts', () async {
      // the legacy/edit re-post path (one template for create and re-post).
      final inv = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: 1,
        paid: 0,
        paymentMethod: 'credit',
        invoiceDate: DateTime.now(),
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: ids['finished_goods']!, quantity: 4, unitCost: 100, total: 400),
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: ids['general']!, quantity: 6, unitCost: 100, total: 600),
        ],
      );
      final original = await db.getPurchaseInvoiceById(inv);
      // remove the create-time JE so the re-post template runs on its own.
      await db.customStatement(
          "UPDATE journal_entries SET is_deleted = 1, reference_type = 'purchase_invoice_old' WHERE reference_type = 'purchase_invoice' AND reference_id = $inv");
      final jeId = await db.autoPostPurchase(original!);
      expect(jeId, isNotNull);
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(jeId!)))
          .get();
      final fg = (await db.getAccountByCode('1134'))!;
      final gn = (await db.getAccountByCode('1136'))!;
      double debitOn(int acc) =>
          lines.where((l) => l.accountId == acc).fold<double>(0, (a, l) => a + l.debit);
      expect(debitOn(fg.id), closeTo(400, 1e-6));
      expect(debitOn(gn.id), closeTo(600, 1e-6));
      expect(lines.fold<double>(0, (a, l) => a + l.debit),
          closeTo(lines.fold<double>(0, (a, l) => a + l.credit), 1e-6));
    });

    test('production: issue credits the component\'s account (= its purchase account), receipt debits the finished account', () async {
      await buy(ids['raw_material']!, 100, 10); // Dr 1131 = 1000
      expect(await _net(db, '1131'), closeTo(1000, 1e-6));
      final bomId = await db.createBOM(
        finishedProductId: ids['finished_goods']!,
        bomCode: 'BOM-WP3B',
        expectedQuantity: 1,
        components: [
          {
            'rawMaterialId': ids['raw_material']!,
            'quantity': 5.0,
            'unit': 'قطعة',
            'quantityInBase': 1.0,
            'wastagePercent': 0.0,
          },
        ],
      );
      final orderId = await db.createManufacturingOrder(
        bomId: bomId,
        orderedQty: 10,
        warehouseId: warehouseId,
        startDate: DateTime.now(),
      );
      await db.startProduction(orderId); // consumes 50 raw @10 = 500
      expect(await _net(db, '1131'), closeTo(500, 1e-6),
          reason: 'issue credits the SAME account the purchase debited');
      expect(await _net(db, '1133'), closeTo(500, 1e-6));
      await db.completeProduction(orderId);
      expect(await _net(db, '1133'), closeTo(0, 1e-6));
      expect(await _net(db, '1134'), closeTo(500, 1e-6),
          reason: 'finished goods receipt debits 1134 (was 1136)');
      expect(await _net(db, '1136'), closeTo(0, 1e-6));
      // never a negative asset balance on the raw-materials account.
      expect(await _net(db, '1131'), greaterThanOrEqualTo(0));
    });

    test('production reverse restores the issue account', () async {
      await buy(ids['raw_material']!, 100, 10);
      final bomId = await db.createBOM(
        finishedProductId: ids['finished_goods']!,
        bomCode: 'BOM-WP3B-R',
        expectedQuantity: 1,
        components: [
          {
            'rawMaterialId': ids['raw_material']!,
            'quantity': 1.0,
            'unit': 'قطعة',
            'quantityInBase': 1.0,
            'wastagePercent': 0.0,
          },
        ],
      );
      final orderId = await db.createManufacturingOrder(
        bomId: bomId,
        orderedQty: 10,
        warehouseId: warehouseId,
        startDate: DateTime.now(),
      );
      await db.startProduction(orderId);
      expect(await _net(db, '1131'), closeTo(900, 1e-6));
      await db.reverseManufacturingOrder(orderId);
      expect(await _net(db, '1131'), closeTo(1000, 1e-6));
      expect(await _net(db, '1133'), closeTo(0, 1e-6));
    });

    test('stock adjustment and opening stock post to the product type\'s account', () async {
      final wh = warehouseId;
      await db.adjustStock(
          productId: ids['packaging']!, warehouseId: wh, quantity: 10, type: 'adjustment', unitCost: 10);
      expect(await _net(db, '1132'), closeTo(100, 1e-6));
      expect(await _net(db, '4317'), closeTo(-100, 1e-6));
      await db.adjustStock(
          productId: ids['packaging']!, warehouseId: wh, quantity: -4, type: 'adjustment', unitCost: 10);
      expect(await _net(db, '1132'), closeTo(60, 1e-6));
      expect(await _net(db, '6216'), closeTo(40, 1e-6));
      expect(await _net(db, '1136'), closeTo(0, 1e-6));

      await db.adjustStock(
          productId: ids['finished_goods']!, warehouseId: wh, quantity: 10, type: 'opening_stock', unitCost: 10);
      expect(await _net(db, '1134'), closeTo(100, 1e-6));
      expect(await _net(db, '318'), closeTo(-100, 1e-6),
          reason: 'opening entries credit the dedicated opening-balance account');
      expect(await _net(db, '313'), closeTo(0, 1e-6));
    });

    test('opening-balance bond credits 318 (not capital) and splits the inventory leg by product type; issue bond credits per type', () async {
      final svc = InventoryService(db, _StubSettingsRepo());
      final bondId = await svc.createOpeningBalanceBond(
        warehouseId: warehouseId,
        items: [
          InventoryBondItemsCompanion.insert(
              bondId: 0, productId: ids['raw_material']!, quantity: 10, unitCost: const Value(10)),
          InventoryBondItemsCompanion.insert(
              bondId: 0, productId: ids['finished_goods']!, quantity: 5, unitCost: const Value(20)),
          InventoryBondItemsCompanion.insert(
              bondId: 0, productId: ids['general']!, quantity: 2, unitCost: const Value(50)),
        ],
      );
      expect(bondId, greaterThan(0));
      expect(await _net(db, '1131'), closeTo(100, 1e-6));
      expect(await _net(db, '1134'), closeTo(100, 1e-6));
      expect(await _net(db, '1136'), closeTo(100, 1e-6));
      expect(await _net(db, '318'), closeTo(-300, 1e-6));
      expect(await _net(db, '311'), closeTo(0, 1e-6), reason: 'no longer credits capital');
      expect(await _net(db, '313'), closeTo(0, 1e-6));
      expect(await _net(db, '4317'), closeTo(0, 1e-6), reason: 'not a phantom profit');

      await svc.createIssueBond(
        warehouseId: warehouseId,
        notes: 'تالف',
        items: [
          InventoryBondItemsCompanion.insert(bondId: 0, productId: ids['raw_material']!, quantity: 4),
          InventoryBondItemsCompanion.insert(bondId: 0, productId: ids['finished_goods']!, quantity: 1),
        ],
      );
      expect(await _net(db, '1131'), closeTo(60, 1e-6));
      expect(await _net(db, '1134'), closeTo(80, 1e-6));
      expect(await _net(db, '1136'), closeTo(100, 1e-6));
      expect(await _net(db, '6216'), closeTo(60, 1e-6), reason: '4*10 + 1*20 shrinkage');
    });
    test('warehouse transfer posts per-type accounts and clears goods-in-transit', () async {
      final other = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'مخزن 2'));
      await db.adjustStock(
          productId: ids['packaging']!, warehouseId: warehouseId, quantity: 10, type: 'opening', unitCost: 10);
      await db.adjustStock(
          productId: ids['general']!, warehouseId: warehouseId, quantity: 10, type: 'opening', unitCost: 10);
      await db.transferStock(
        fromWarehouseId: warehouseId,
        toWarehouseId: other,
        items: [
          {'productId': ids['packaging']!, 'quantity': 4.0},
          {'productId': ids['general']!, 'quantity': 3.0},
        ],
      );
      expect(await _lineCount(db, '1132'), 2, reason: 'out + in on the packaging account');
      expect(await _lineCount(db, '1136'), 2, reason: 'out + in on the trade-goods account');
      expect(await _lineCount(db, '1131'), 0);
      expect(await _net(db, '1132'), closeTo(0, 1e-6));
      expect(await _net(db, '1138'), closeTo(0, 1e-6));
    });
  });

  group('fx revaluation reads the fx_gain_loss purpose', () {
    test('realized FX difference lands on the mapped fx account, not a hard-coded 6313', () async {
      final src = File('lib/data/database/daos/fx_revaluation_dao.dart').readAsStringSync();
      expect(src.contains("'6313'"), isFalse, reason: 'no hard-coded code left');
      expect(src.contains("getAccountByPurpose('fx_gain_loss')"), isTrue);

      final userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
      final warehouseId = (await db.getDefaultWarehouse())!.id;
      final currencyId = (await db.into(db.currencies).insertReturning(
            CurrenciesCompanion.insert(
              code: 'USD',
              name: 'US Dollar',
              symbol: '\$',
              exchangeRate: const Value(50),
              globalId: const Value('wp3b-usd'),
            ),
          ))
          .id;
      final detail = await (db.select(db.accounts)
            ..where((a) => a.accountNature.equals('detail'))
            ..limit(1))
          .getSingle();
      final supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
            name: 'WP3b Supplier',
            isCustomer: const Value(false),
            isSupplier: const Value(true),
            balance: const Value(1000),
            accountId: Value(detail.id),
            currencyId: Value(currencyId),
            globalId: const Value('wp3b-supplier'),
          ));
      final cash = await db.accountingDao.getAccountByCode('1111');
      final safeId = await db.into(db.safes).insert(SafesCompanion.insert(
            name: 'WP3b Cash',
            balance: const Value(10000),
            isDefault: const Value(true),
            linkedAccountId: Value(cash?.id),
            globalId: const Value('wp3b-safe'),
          ));
      final custom = (await db.getAccountByCode('6312'))!; // «عمولات بنكية» — an expense account
      await db.setAccountMapping('fx_gain_loss', custom.id);

      final invoiceId = await db.into(db.purchaseInvoices).insert(
            PurchaseInvoicesCompanion.insert(
              invoiceNumber: 'WP3B-P-1',
              supplierId: supplierId,
              warehouseId: warehouseId,
              invoiceDate: DateTime(2026, 1, 31),
              subtotal: const Value(100),
              total: const Value(100),
              paid: const Value(0),
              status: const Value('pending'),
              currencyId: Value(currencyId),
              exchangeRate: const Value(50),
            ),
          );
      await db.addPurchasePayment(
        invoiceId: invoiceId,
        amount: 104,
        foreignAmount: 2,
        paymentRate: 52,
        safeId: safeId,
        userId: userId,
        globalId: 'wp3b-pay-1',
      );
      final fx = await (db.select(db.journalEntries)
            ..where((e) => e.referenceType.equals('fx_realized_settlement')))
          .getSingle();
      final lines = await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(fx.id))).get();
      expect(lines.where((l) => l.accountId == custom.id).single.debit, 4);
      final old = (await db.getAccountByCode('6313'))!;
      expect(lines.where((l) => l.accountId == old.id), isEmpty);
    });
  });
}
