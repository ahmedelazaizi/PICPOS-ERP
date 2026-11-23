import 'package:drift/drift.dart' show Variable;
import '../core/logging/diagnostic_logger.dart';
import '../data/database/database.dart';
import 'sync/strategies/journal_sync_strategy.dart';

/// الجداول التي فيها `is_deleted` بجوار `deleted_at` (من lib/data/database/tables). أرصدة الحسابات والتقارير
/// تقرأ `is_deleted` (القيد المحتسَب = is_posted AND NOT is_deleted) لا `deleted_at`، فالحذف الناعم الواصل بأي مسار
/// يجب أن يكتبهما معاً. يثبّت التطابق مع المخطط اختبار test/structural/soft_delete_flag_pair_test.
const Set<String> kIsDeletedTables = {
  'journal_entries',
  'sales_invoices',
  'purchase_invoices',
  'payments',
  'purchase_returns',
};

/// جملة SET للحذف الناعم: `deleted_at = ?` وتضيف `is_deleted = 1` للجداول التي فيها العمود.
/// (متغيّر واحد `?` للـdeleted_at في الحالتين.)
String softDeleteSetClause(AppDatabase db, String table) => kIsDeletedTables.contains(table)
    ? 'deleted_at = ?, is_deleted = ${db.sqlBool(true)}'
    : 'deleted_at = ?';

/// يطبّق حدث «سجل محذوف» الواصل من الخادم (WebSocket `record_deleted`) على [localId].
///
/// • الجداول ذات `is_deleted` ⇒ يُكتب `deleted_at` و`is_deleted=1` معاً (المسار نفسه الذي يكتبه delta_pull
///   ومحلياً حذف القيد)، ويُشفى صف سبق أن كُتب فيه deleted_at وحده (is_deleted=0) دون تغيير `deleted_at` الأقدم.
/// • قيد اليومية ⇒ تُعاد أرصدة حساباته بالدالة المشتركة (ledgerBalancesFor عبر recomputeAccountBalances).
/// • أيّ جدول آخر ⇒ السلوك القديم حرفياً: `deleted_at` لما كان فارغاً.
///
/// يرمي ما ترميه قاعدة البيانات (غياب العمود…) ليقرّر المستدعي (المعالج يطلب سحباً كاملاً).
Future<void> applyServerRecordDeleted(
  AppDatabase db,
  String table,
  int localId,
  int deletedAtEpochSeconds,
) async {
  if (!kIsDeletedTables.contains(table)) {
    await db.customStatement(
      'UPDATE $table SET ${softDeleteSetClause(db, table)} WHERE id = ? AND deleted_at IS NULL',
      [deletedAtEpochSeconds, localId],
    );
    return;
  }
  Set<int> affectedAccounts = {};
  if (table == 'journal_entries') {
    final rows = await db.customSelect(
      'SELECT DISTINCT account_id FROM journal_entry_lines WHERE entry_id = ?',
      variables: [Variable.withInt(localId)],
    ).get();
    affectedAccounts = {for (final r in rows) r.read<int>('account_id')};
  }
  await db.customStatement(
    'UPDATE $table SET deleted_at = COALESCE(deleted_at, ?), is_deleted = ${db.sqlBool(true)} '
    'WHERE id = ? AND (deleted_at IS NULL OR is_deleted = ${db.sqlBool(false)})',
    [deletedAtEpochSeconds, localId],
  );
  if (table == 'journal_entries') {
    try {
      await JournalSyncStrategy(db).recalculateBalancesForAccounts(affectedAccounts);
      db.markTablesUpdated({db.journalEntries, db.accounts});
    } catch (e, st) {
      await DiagnosticLogger.logError('SYNC-WARN', 'ws journal delete recompute', e, st);
    }
  }
}
