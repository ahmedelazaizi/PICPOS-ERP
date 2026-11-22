import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../core/errors/app_error.dart';
import '../core/logging/diagnostic_logger.dart';
import '../data/database/database.dart';

/// تعريف الفرق **الوحيد** بين رصيد الحساب المخزَّن والمحسوب من القيود: عند
/// `AppConstants.decimalPlaces` = 3 خانات وبالإشارة نفسها (لا قيمة مطلقة ولا
/// سماحية 0.01). `verifyAccountBalancesIntegrity` والحارس ومسبار الأداء كلها
/// تمرّ من هنا؛ وثابتا INV-07/INV-07s في tool/synthetic_db يطبّقان العبارة
/// نفسها بـSQL خام (يثبّتهما test/structural/ledger_balance_single_definition_test).
bool ledgerBalancesDiffer(double stored, double computed) =>
    (stored * 1000).round() != (computed * 1000).round();

/// حساب رصيده المخزَّن لا يطابق ما تحسبه القيود المحتسَبة.
class LedgerBalanceDrift {
  const LedgerBalanceDrift(this.accountId, this.code, this.name, this.stored, this.computed);
  final int accountId;
  final String code;
  final String name;
  final double stored;
  final double computed;
  double get drift => (stored - computed).abs();
}

/// يقارن رصيد كل حساب غير محذوف ولا «view» (W1 يكتب أي حساب غير view) بإعادة الجمع
/// الكاملة عبر [AppDatabase.ledgerBalancesFor] (التعريف الموحَّد للقيد المحتسَب).
/// [tolerance] إن عُيِّن يُستعمل بدل [ledgerBalancesDiffer] (للمستدعين القدامى فقط).
Future<List<LedgerBalanceDrift>> findLedgerBalanceDrift(
  AppDatabase db, {
  Iterable<int>? onlyAccountIds,
  double? tolerance,
}) async =>
    (await _scanLedgerBalances(db, onlyAccountIds: onlyAccountIds, tolerance: tolerance)).drifted;

/// مسح واحد: المنحرفة وعدد ما فُحص. أعمدة أربعة فقط (بلا بناء كائن Account كامل لكل صف:
/// كان ذلك ≈70ms من ≈100ms على 1825 حساباً، قياس الحارس في المسبار).
Future<({List<LedgerBalanceDrift> drifted, int checked})> _scanLedgerBalances(
  AppDatabase db, {
  Iterable<int>? onlyAccountIds,
  double? tolerance,
}) async {
  final only = onlyAccountIds?.toList();
  if (only != null && only.isEmpty) return (drifted: <LedgerBalanceDrift>[], checked: 0);
  final scope = only == null ? '' : ' AND id IN (${only.map((_) => '?').join(', ')})';
  final rows = await db.customSelect(
    "SELECT id, code, name, balance FROM accounts WHERE account_nature <> 'view' AND deleted_at IS NULL$scope",
    variables: [for (final id in only ?? const <int>[]) Variable.withInt(id)],
    readsFrom: {db.accounts},
  ).get();
  final ids = [for (final r in rows) r.read<int>('id')];
  final computed = <int, double>{};
  for (var i = 0; i < ids.length; i += 900) {
    computed.addAll(await db.ledgerBalancesFor(ids.skip(i).take(900).toSet()));
  }
  final out = <LedgerBalanceDrift>[];
  for (final r in rows) {
    final id = r.read<int>('id');
    final stored = r.read<double>('balance');
    final c = computed[id] ?? 0.0;
    final bad = tolerance == null ? ledgerBalancesDiffer(stored, c) : (stored - c).abs() > tolerance;
    if (bad) out.add(LedgerBalanceDrift(id, r.read<String>('code'), r.read<String>('name'), stored, c));
  }
  return (drifted: out, checked: rows.length);
}

/// Result returned by a single reconciliation run.
class ReconciliationResult {
  /// List of detected discrepancies.
  final List<ReconciliationError> errors;

  /// Number of accounts examined.
  final int accountsChecked;

  /// Number of accounts whose balance was auto-corrected (0 unless
  /// [BalanceReconciliationService.reconcile] was called with
  /// [autoCorrect] = true).
  final int accountsCorrected;

  const ReconciliationResult({
    required this.errors,
    required this.accountsChecked,
    required this.accountsCorrected,
  });

  bool get isClean => errors.isEmpty;
}

/// يتحقق من `accounts.balance` مقابل إعادة الجمع الكاملة للقيود المحتسَبة
/// (`is_posted AND NOT is_deleted`) بالتعريف الموحَّد [AppDatabase.ledgerBalancesFor].
///
/// الاستدعاء الإنتاجي عبر [runBalanceReconciliationGuard] (الإقلاع المؤجَّل، إغلاق
/// الوردية، بعد التفريغ، بعد السحب). الافتراضي **إبلاغ فقط**.
class BalanceReconciliationService {
  final AppDatabase _db;

  BalanceReconciliationService(this._db);

  /// [tolerance] — null (الافتراضي) = [ledgerBalancesDiffer] (3 خانات وبالإشارة).
  /// [autoCorrect] — يعيد حساب الحسابات المنحرفة بالدالة المشتركة فقط.
  Future<ReconciliationResult> reconcile({
    double? tolerance,
    bool autoCorrect = false,
  }) async {
    final scan = await _scanLedgerBalances(_db, tolerance: tolerance);
    final drifted = scan.drifted;
    final errors = [
      for (final d in drifted)
        ReconciliationError(
          entityType: 'account',
          entityId: d.accountId,
          cachedValue: d.stored,
          calculatedValue: d.computed,
        ),
    ];
    var corrected = 0;
    if (autoCorrect && drifted.isNotEmpty) {
      corrected = await correctDrift(onlyAccountIds: {for (final d in drifted) d.accountId});
    }
    return ReconciliationResult(errors: errors, accountsChecked: scan.checked, accountsCorrected: corrected);
  }

  /// تصحيح **يدوي** (أدوات المطوّر): يعيد حساب الحسابات المنحرفة (أو [onlyAccountIds] منها)
  /// بـ[AppDatabase.recomputeAccountBalances] ويسجّل ACCOUNT-BALANCE-CORRECTED. يعيد عدد المصحَّح.
  Future<int> correctDrift({Set<int>? onlyAccountIds}) async {
    final drifted = await findLedgerBalanceDrift(_db, onlyAccountIds: onlyAccountIds);
    if (drifted.isEmpty) return 0;
    await _db.recomputeAccountBalances({for (final d in drifted) d.accountId});
    await DiagnosticLogger.log(
      'SYNC-WARN',
      'ACCOUNT-BALANCE-CORRECTED ${drifted.length} account(s): '
      '${[for (final d in drifted.take(5)) '${d.code} ${d.stored}->${d.computed}'].join('; ')}',
    );
    return drifted.length;
  }
}

/// مفتاح إعداد التصحيح التلقائي: افتراضياً **غير مفعّل** (الحارس يُبلغ فقط).
const String kBalanceGuardAutoCorrectKey = 'balance_guard_autocorrect';

final Expando<Map<String, DateTime>> _lastGuardRun = Expando<Map<String, DateTime>>('balanceGuardLastRun');

/// الحارس المدمج. لا يرمي أبداً ولا يُعيد تشغيله أحدٌ داخل معاملة. يعيد null إن تخطّاه
/// (التقييد الزمني [minInterval] لكل [trigger] على حدة).
///
/// • يقارن كل الحسابات؛ إن وُجد فرق يعيد فحص المنحرفة وحدها (يستبعد كاتباً متزامناً بين القراءتين؛
///   وعلى PG ينتظر 250ms أولاً) قبل أن يُبلغ.
/// • الإبلاغ: DiagnosticLogger بوسم SYNC-WARN ونصّه ACCOUNT-BALANCE-DRIFT، وسجل نشاط `accounting_warning`.
/// • التصحيح: فقط إن كان [kBalanceGuardAutoCorrectKey] = 'true' صراحةً، ولا يتم على PG ولا على
///   عميل/مرآة (رصيدهما يأتي من الخادم) — هناك يبقى إبلاغاً.
/// • PG: القراءة وحدها (الصيغة القديمة بجملة واحدة؛ ledgerFastSumUsable false على PG).
Future<ReconciliationResult?> runBalanceReconciliationGuard(
  AppDatabase db, {
  required String trigger,
  Duration minInterval = Duration.zero,
}) async {
  try {
    final now = DateTime.now();
    final runs = _lastGuardRun[db] ??= <String, DateTime>{};
    final last = runs[trigger];
    if (minInterval > Duration.zero && last != null && now.difference(last) < minInterval) return null;
    runs[trigger] = now;
    final sw = Stopwatch()..start();
    final service = BalanceReconciliationService(db);
    var result = await service.reconcile();
    if (!result.isClean) {
      if (db.isPostgres) await Future<void>.delayed(const Duration(milliseconds: 250));
      final again = await findLedgerBalanceDrift(db, onlyAccountIds: [for (final e in result.errors) e.entityId]);
      result = ReconciliationResult(
        errors: [
          for (final d in again)
            ReconciliationError(entityType: 'account', entityId: d.accountId, cachedValue: d.stored, calculatedValue: d.computed),
        ],
        accountsChecked: result.accountsChecked,
        accountsCorrected: 0,
      );
    }
    if (!result.isClean) {
      final sample = [
        for (final e in result.errors.take(5)) 'id=${e.entityId} stored=${e.cachedValue} computed=${e.calculatedValue}',
      ].join('; ');
      final msg = 'ACCOUNT-BALANCE-DRIFT trigger=$trigger drifted=${result.errors.length}/${result.accountsChecked} first: $sample';
      await DiagnosticLogger.log('SYNC-WARN', msg);
      try {
        await db.logActivity(
          userId: null,
          userName: 'System',
          action: 'accounting_warning',
          entityType: 'account_balance',
          description: '[P2] $msg',
          amount: result.errors.map((e) => (e.cachedValue - e.calculatedValue).abs()).fold<double>(0, (a, b) => a > b ? a : b),
        );
      } catch (e) {
        debugPrint('[BalanceGuard] activity log failed: $e');
      }
      if (await _autoCorrectAllowed(db)) {
        final fixed = await service.correctDrift(onlyAccountIds: {for (final e in result.errors) e.entityId});
        result = ReconciliationResult(errors: result.errors, accountsChecked: result.accountsChecked, accountsCorrected: fixed);
      }
    }
    debugPrint('[BalanceGuard] trigger=$trigger accounts=${result.accountsChecked} drifted=${result.errors.length} in ${sw.elapsedMilliseconds}ms');
    return result;
  } catch (e, st) {
    await DiagnosticLogger.logError('SYNC-WARN', 'balance reconciliation guard ($trigger)', e, st);
    return null;
  }
}

Future<bool> _autoCorrectAllowed(AppDatabase db) async {
  if (db.isPostgres) return false;
  if (await db.getSettingValue(kBalanceGuardAutoCorrectKey) != 'true') return false;
  final mode = await db.getSettingValue('network_mode');
  return mode != 'client' && mode != 'mirror';
}
