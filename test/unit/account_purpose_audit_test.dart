// WP3a — سجلّ أغراض الحسابات + فاحص الإعداد (تقرير فقط).
// يثبّت التعارضات المعروفة على قاعدة جديدة كي يكون أيُّ تغيير في WP3b مقصوداً.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_audit.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_audit_service.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_registry.dart';
import 'package:picpos_erp/data/database/database.dart';

Future<List<String>> _snapshot(AppDatabase db) async {
  final accts = await db.select(db.accounts).get();
  final maps = await db.select(db.accountMappings).get();
  return [
    ...accts.map((a) => 'A:$a'),
    ...maps.map((m) => 'M:$m'),
  ]..sort();
}

void main() {
  group('registry integrity', () {
    test('unique keys', () {
      final keys = kAccountPurposeRegistry.map((s) => s.key).toList();
      expect(keys.toSet().length, keys.length);
    });

    test('exactly one default code per purpose (null only when a new account is needed)', () {
      for (final s in kAccountPurposeRegistry) {
        if (s.defaultCode == null) {
          expect(s.needsNewAccount, isTrue, reason: '${s.key} has no default code');
          expect(s.recommendedCode, isNotNull, reason: '${s.key} needs a recommended code');
        } else {
          expect(s.defaultCode, isNotEmpty);
          expect(s.needsNewAccount, isFalse, reason: s.key);
        }
        expect(s.allowedTypes, isNotEmpty, reason: s.key);
      }
    });

    test('mandatory set is non-empty and covers the commercial core', () {
      final mandatory =
          kAccountPurposeRegistry.where((s) => s.mandatory).map((s) => s.key).toSet();
      expect(mandatory, isNotEmpty);
      expect(
        mandatory,
        containsAll(<String>[
          'cash', 'receivables', 'payables', 'sales', 'sales_return',
          'sales_discount', 'output_vat', 'input_vat', 'inventory', 'cogs',
        ]),
      );
    });

    test('registry mirrors AccountingDao.accountPurposes exactly (keys + codes)', () {
      final daoMap = AccountingDao.accountPurposes;
      final wired = kAccountPurposeRegistry.where((s) => s.inDaoMap).toList();
      expect(wired.map((s) => s.key).toSet(), daoMap.keys.toSet());
      for (final s in wired) {
        expect(s.defaultCode, daoMap[s.key], reason: s.key);
      }
      for (final s in kAccountPurposeRegistry.where((s) => !s.inDaoMap)) {
        expect(daoMap.containsKey(s.key), isFalse, reason: s.key);
      }
    });

    test('inventory purposes by product type (5-way model)', () {
      expect(inventoryPurposeKeyForProductType('raw_material'), 'raw_materials');
      expect(inventoryPurposeKeyForProductType('packaging'), 'packaging');
      expect(inventoryPurposeKeyForProductType('semi_finished'), 'semi_finished');
      expect(inventoryPurposeKeyForProductType('finished_goods'), 'finished_goods');
      expect(inventoryPurposeKeyForProductType('general'), 'inventory');
      expect(inventoryPurposeKeyForProductType('service'), isNull);
      expect(kAccountPurposeByKey['raw_materials']!.defaultCode, '1131');
      expect(kAccountPurposeByKey['packaging']!.defaultCode, '1132');
      expect(kAccountPurposeByKey['finished_goods']!.defaultCode, '1134');
      expect(kAccountPurposeByKey['inventory']!.defaultCode, '1136');
      // WP3b: 1139 صار الحساب الافتراضي المزروع (لا حاجة لحسابٍ جديد بعد الآن).
      expect(kAccountPurposeByKey['semi_finished']!.defaultCode, '1139');
      expect(kAccountPurposeByKey['semi_finished']!.needsNewAccount, isFalse);
      for (final k in kInventoryPurposeKeys) {
        expect(kAccountPurposeByKey[k], isNotNull, reason: k);
      }
    });
  });

  group('audit', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase.forTesting();
      await db.syncDefaultAccounts();
    });
    tearDown(() => db.close());

    test('WP3b fresh seeded DB: every conflict resolved, errors=0, no warnings', () async {
      final r = await AccountPurposeAudit.run(db);

      expect(r.totalPurposes, kAccountPurposeRegistry.length);
      expect(r.unknownMappedPurposes, isEmpty);
      // WP3a كان: cogs+purchases / discount_received+purchase_discount /
      // misc_expense+op_expenses / opening_equity+retained_earnings.
      expect(r.sharedPairs, isEmpty);
      expect(r.countIssue(AccountPurposeIssue.sharedAccount), 0);
      // WP3a كان: wrongKind على sales_discount و sales_return.
      expect(r.countIssue(AccountPurposeIssue.wrongKind), 0);
      expect(r.countIssue(AccountPurposeIssue.unmapped), 0);
      expect(r.countIssue(AccountPurposeIssue.summaryAccount), 0);
      expect(r.countIssue(AccountPurposeIssue.inactive), 0);
      expect(r.countIssue(AccountPurposeIssue.fallbackAccountMissing), 0);
      expect(r.countIssue(AccountPurposeIssue.mappingAccountMissing), 0);
      // لا أغراض مقترحة غير مربوطة ولا تحتاج حساباً جديداً بعد WP3b.
      expect(r.countIssue(AccountPurposeIssue.notWired), 0);
      expect(r.countIssue(AccountPurposeIssue.needsNewAccount), 0);
      expect(r.mandatoryPurposes, 14);
      expect(r.errors, isEmpty);
      expect(r.warnings.map((f) => f.describe()).toList(), isEmpty);
      expect(r.isConfigurationValid, isTrue);
      expect(r.isStrictlyValid, isTrue);
      expect(r.summaryLine(), contains('errors=0 warnings=0'));
    });
    test('detects an unmapped mandatory purpose (silent fallback)', () async {
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'receivables'");
      final f = (await AccountPurposeAudit.run(db)).find('receivables')!;
      expect(f.issues, contains(AccountPurposeIssue.unmapped));
      expect(f.source, AccountPurposeSource.fallback);
      expect(f.accountCode, '1121'); // الرمز الافتراضي يعمل صامتاً
      expect(f.spec.mandatory, isTrue);
      expect(f.primaryProblem, AccountPurposeIssue.unmapped);
    });

    test('detects a purpose mapped to a summary (view) account and the reroute target', () async {
      final view = (await db.getAccountByCode('212'))!;
      expect(view.accountNature, 'view');
      await db.setAccountMapping('output_vat', view.id);
      final r = await AccountPurposeAudit.run(db);
      final f = r.find('output_vat')!;
      expect(f.issues, contains(AccountPurposeIssue.summaryAccount));
      expect(f.accountCode, '212');
      // نفس وجهة إعادة التوجيه الفعلية في الـDAO.
      final leaf = await db.getLeafAccountByPurpose('output_vat');
      expect(leaf, isNotNull);
      expect(f.reroutedToCode, leaf!.code);
      expect(r.errors.map((e) => e.key), contains('output_vat'));
    });

    test('detects a duplicate mapping (one account for two separate purposes)', () async {
      final recv = (await db.getAccountByCode('1121'))!;
      await db.setAccountMapping('payables', recv.id);
      final r = await AccountPurposeAudit.run(db);
      expect(r.find('payables')!.sharedWith, ['receivables']);
      expect(r.find('receivables')!.sharedWith, ['payables']);
      expect(r.find('payables')!.issues, contains(AccountPurposeIssue.sharedAccount));
      expect(r.find('payables')!.issues, contains(AccountPurposeIssue.wrongKind),
          reason: 'payables expects liability, 1121 is an asset');
    });

    test('detects multiple global mapping rows for one purpose', () async {
      final acc = (await db.getAccountByCode('1111'))!;
      // الفهرس الفريد الحديث يمنع هذا؛ نحاكي قاعدةً قديمة/مرآة تسرّبت إليها نسخٌ.
      await db.customStatement('DROP INDEX IF EXISTS idx_account_mappings_purpose_cc');
      await db.into(db.accountMappings).insert(
            AccountMappingsCompanion.insert(purpose: 'cash', accountId: acc.id),
          );
      final f = (await AccountPurposeAudit.run(db)).find('cash')!;
      expect(f.issues, contains(AccountPurposeIssue.multipleMappingRows));
    });

    test('detects an inactive mapped account', () async {
      final acc = (await db.getAccountByCode('2121'))!;
      await (db.update(db.accounts)..where((a) => a.id.equals(acc.id)))
          .write(const AccountsCompanion(isActive: Value(false)));
      final f = (await AccountPurposeAudit.run(db)).find('output_vat')!;
      expect(f.issues, contains(AccountPurposeIssue.inactive));
      expect(f.accountActive, isFalse);
    });

    test('startup call is report-only: no account/mapping row changes', () async {
      final before = await _snapshot(db);
      final report = await logAccountPurposeAuditAtStartup(db);
      final again = await AccountPurposeAuditService(db).run();
      final after = await _snapshot(db);
      expect(report, isNotNull);
      expect(report!.errors.length, again.errors.length);
      expect(await AccountPurposeAuditService(db).isConfigurationValid(), isTrue);
      expect(after, before);
    });
  });

  test('startup wiring: audit runs after ensureStagedTransferAccounts, not in client branch', () {
    final lines = File('lib/data/database/database_startup.dart').readAsLinesSync();
    bool call(String l, String n) =>
        !l.trimLeft().startsWith('//') && l.contains('$n(');
    final staged = lines.indexWhere((l) => call(l, 'ensureStagedTransferAccounts'));
    final audit = lines.indexWhere((l) => call(l, 'logAccountPurposeAuditAtStartup'));
    expect(staged, greaterThan(0));
    expect(audit, greaterThan(staged));
    expect(audit - staged, lessThan(8));
  });
}
