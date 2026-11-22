// «رصيد الحساب المحسوب من القيود» له تعريف واحد في التطبيق: ledgerBalancesFor (is_posted AND NOT is_deleted)،
// ومقارنته بالمخزَّن لها تعريف واحد: ledgerBalancesDiffer/findLedgerBalanceDrift (3 خانات وبالإشارة).
// كان لأربعة كتّاب نسخهم الخاصة (journal_sync_strategy وparty_coa_repair_dao وpurchase_payments_dao وdrift_accounting_repository)
// ولـverifyAccountBalancesIntegrity نسخته الخاصة المخالفة (يُهمل is_deleted وسماحيته 0.01).
// وهذا الحارس يثبّت ما سُدّ: لا نسخة ثانية، والحارس المدمج موصول بالإقلاع وإغلاق الوردية والتفريغ والسحب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => [
      for (final line in File(path).readAsStringSync().split('\n'))
        if (!line.trimLeft().startsWith('//')) line.replaceAll('\r', ''),
    ].join('\n');

void main() {
  const formerPrivateCopies = <String>[
    'lib/services/sync/strategies/journal_sync_strategy.dart',
    'lib/data/database/daos/party_coa_repair_dao.dart',
    'lib/data/database/daos/purchase_payments_dao.dart',
    'lib/data/repositories/drift_accounting_repository.dart',
    'lib/services/balance_reconciliation_service.dart',
  ];

  test('لا نسخة خاصة من جمع debit/credit لرصيد الحساب في الكتّاب الأربعة ولا في الحارس', () {
    // SUM على الأعمدة بصيغة SQL خام أو drift (debit.sum()). التقارير في daos أخرى خارج هذا الفحص عمداً.
    final copy = RegExp(r'(sum\(\s*(jel\.|jl\.|l\.)?(debit|credit)|\.debit\.sum\(\)|\.credit\.sum\(\))', caseSensitive: false);
    for (final f in formerPrivateCopies) {
      expect(copy.hasMatch(_code(f)), isFalse, reason: '$f يحمل نسخة خاصة من جمع القيود: استعمل ledgerBalancesFor/recomputeAccountBalances');
    }
  });

  test('الأربعة تستدعي الدالة المشتركة', () {
    expect(_code('lib/services/sync/strategies/journal_sync_strategy.dart').contains('db.recomputeAccountBalances('), isTrue);
    expect(_code('lib/data/database/daos/party_coa_repair_dao.dart').contains('recomputeAccountBalances('), isTrue);
    expect(_code('lib/data/database/daos/purchase_payments_dao.dart').contains('recomputeAccountBalances('), isTrue);
    expect(_code('lib/data/repositories/drift_accounting_repository.dart').contains('_db.ledgerBalancesFor('), isTrue);
  });

  test('verifyAccountBalancesIntegrity يقرأ findLedgerBalanceDrift ولا SQL خاصاً به', () {
    final reads = _code('lib/data/database/daos/accounting_dao_reads.dart');
    final i = reads.indexOf('verifyAccountBalancesIntegrity() async');
    expect(i, greaterThan(0));
    final body = reads.substring(i, reads.indexOf('} catch (e)', i));
    expect(body.contains('findLedgerBalanceDrift(this)'), isTrue);
    expect(body.toLowerCase().contains('customselect'), isFalse);
    expect(body.contains('0.01'), isFalse, reason: 'سماحية 0.01 القديمة');
  });

  test('تعريف الفرق وحيد: 3 خانات وبالإشارة، ولا سماحية 0.01 في خدمة التسوية', () {
    final svc = _code('lib/services/balance_reconciliation_service.dart');
    expect(svc.contains('(stored * 1000).round() != (computed * 1000).round()'), isTrue);
    expect(svc.contains('tolerance = 0.01'), isFalse);
  });

  group('الحارس المدمج موصول', () {
    test('الإقلاع المؤجَّل وإغلاق الوردية عبر _runFinancialIntegrityChecks', () {
      final startup = _code('lib/data/database/database_startup.dart');
      expect(RegExp(r'_runFinancialIntegrityChecks\(\{String trigger = .startup-deferred.\}\) async \{\s*await refreshLedgerFastSumFlag\(\);[\s\S]{0,200}?await runBalanceReconciliationGuard\(this, trigger: trigger\)').hasMatch(startup), isTrue);
      expect(startup.contains('await _runFinancialIntegrityChecks();'), isTrue, reason: '_scheduleDeferredTasks (غير حاجب: scheduleDeferredPhase)');
      expect(_code('lib/data/database/daos/treasury_shift_dao.dart').contains("await _runFinancialIntegrityChecks(trigger: 'shift-close');"), isTrue);
    });
    test('بعد التفريغ داخل _run وبعد السحب الكامل في pullAll', () {
      final wipe = _code('lib/services/admin/data_wipe_service.dart');
      expect(RegExp(r"await runBalanceReconciliationGuard\(db, trigger: 'data-wipe:\$label'\)").hasMatch(wipe), isTrue);
      expect(wipe.contains('db.recomputeAccountBalances('), isTrue);
      final pull = _code('lib/services/delta_pull_service.dart');
      expect(pull.contains("runBalanceReconciliationGuard(_db!, trigger: 'full-pull'"), isTrue);
      expect(pull.contains('await _flushLedgerDirty(_db!)'), isTrue);
    });
    test('الافتراضي إبلاغ فقط: لا autoCorrect صريح في المواضع الأربعة', () {
      for (final f in [
        'lib/data/database/database_startup.dart',
        'lib/data/database/daos/treasury_shift_dao.dart',
        'lib/services/admin/data_wipe_service.dart',
        'lib/services/delta_pull_service.dart',
      ]) {
        expect(RegExp(r'runBalanceReconciliationGuard\([^)]*autoCorrect').hasMatch(_code(f)), isFalse);
      }
      expect(_code('lib/services/balance_reconciliation_service.dart').contains("kBalanceGuardAutoCorrectKey = 'balance_guard_autocorrect'"), isTrue);
    });
  });
}
