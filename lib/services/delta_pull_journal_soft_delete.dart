part of 'delta_pull_service.dart';

Future<void> _applyIncomingSoftDelete(
  AppDatabase db,
  String table,
  int? localId,
  Object? deletedAtWire,
) async {
  if (table == 'journal_entries' && localId != null) {
    await _applyJournalEntrySoftDelete(db, localId, deletedAtWire);
    return;
  }
  await _applyGenericSoftDelete(db, table, localId, deletedAtWire);
}

Future<void> _applyJournalEntrySoftDelete(
  AppDatabase db,
  int entryId,
  Object? deletedAtWire,
) async {
  final affectedAccounts = await db.customSelect(
    'SELECT DISTINCT account_id FROM journal_entry_lines WHERE entry_id = ?',
    variables: [Variable.withInt(entryId)],
  ).get();
  final deletedAt = _parseJournalSoftDeleteTimestamp(deletedAtWire);
  await _markJournalEntrySoftDeleted(db, entryId, deletedAt);
  await JournalSyncStrategy(db).recalculateBalancesForAccounts(
    affectedAccounts.map((row) => row.read<int>('account_id')),
  );
  db.markTablesUpdated({db.journalEntries, db.accounts});
}

DateTime _parseJournalSoftDeleteTimestamp(Object? deletedAtWire) {
  final timestamp = deletedAtWire is DateTime
      ? deletedAtWire
      : deletedAtWire is num
          ? DateTime.fromMillisecondsSinceEpoch(deletedAtWire.toInt())
          : DateTime.tryParse(deletedAtWire?.toString() ?? '');
  if (timestamp == null) {
    throw FormatException(
      'Invalid journal_entries.deleted_at: $deletedAtWire',
    );
  }
  return timestamp;
}

Future<void> _markJournalEntrySoftDeleted(
  AppDatabase db,
  int entryId,
  DateTime deletedAt,
) async {
  // Accounting readers use isDeleted, so keep it in sync with deletedAt.
  await (db.update(db.journalEntries)
        ..where((entry) => entry.id.equals(entryId)))
      .write(JournalEntriesCompanion(
        deletedAt: Value(deletedAt),
        isDeleted: const Value(true),
      ));
}

Future<void> _applyGenericSoftDelete(
  AppDatabase db,
  String table,
  int? localId,
  Object? deletedAtWire,
) async {
  try {
    await db.customStatement(
      // الجداول ذات is_deleted (فواتير/دفعات…) تُكتب فيها الخانتان معاً (DEFECT-104، soft_delete_flag.dart).
      'UPDATE $table SET ${softDeleteSetClause(db, table)} WHERE id = ?',
      [deletedAtWire, localId],
    );
    if (table == 'products') announceProductSoftDelete(db, localId);
  } catch (error, stack) {
    await DiagnosticLogger.logError(
      'SYNC-PULL',
      'soft-delete apply failed for $table id=$localId',
      error,
      stack,
    );
  }
}

// ── أرصدة الحسابات بعد تغيير سطور القيد أو حالته المسحوبة (G1) ─────────────────────────────
// المساران العادي (`INSERT OR REPLACE` للرأس بما فيه is_posted/is_deleted) والتحديث في المكان،
// وإعادة بناء السطور (DELETE ثم INSERT) كانت تغيّر ما يُحتسَب بلا إعادة حساب لرصيد الحساب.
// الحسابات الممسوسة (القديمة ∪ الجديدة) تُجمَع لكل قاعدة وتُعاد في نهاية كل دفعة (داخل معاملتها)
// بالدالة المشتركة `recomputeAccountBalances`، فلا يُعاد حساب الحساب الساخن لكل قيد مسحوب.
final Expando<Set<int>> _ledgerDirty = Expando<Set<int>>('deltaPullLedgerDirty');

void _markLedgerDirty(AppDatabase db, Iterable<int> accountIds) =>
    (_ledgerDirty[db] ??= <int>{}).addAll(accountIds);

/// حسابات سطور القيد [entryId] الحالية (فارغة إن لم يوجد القيد بعد).
Future<Set<int>> _journalEntryAccountIds(AppDatabase db, int? entryId) async {
  if (entryId == null) return {};
  final rows = await db.customSelect(
    'SELECT DISTINCT account_id FROM journal_entry_lines WHERE entry_id = ?',
    variables: [Variable.withInt(entryId)],
  ).get();
  return {for (final r in rows) r.read<int>('account_id')};
}

/// يعيد حساب ما جُمِع. فشلُه لا يُسقط الدفعة: يُسجَّل SYNC-WARN ويلتقطه حارس التسوية.
Future<void> _flushLedgerDirty(AppDatabase db) async {
  final ids = _ledgerDirty[db];
  if (ids == null || ids.isEmpty) return;
  final batch = Set<int>.of(ids);
  ids.clear();
  try {
    await db.recomputeAccountBalances(batch);
    db.markTablesUpdated({db.accounts});
  } catch (e, st) {
    await DiagnosticLogger.logError('SYNC-WARN', 'delta pull recompute of ${batch.length} account(s)', e, st);
  }
}

/// يعيد بناء سطور القيد [entryId] من الحمولة: DELETE ثم INSERT OR REPLACE (تعديل سطر من الخادم
/// يسري محلياً بدل ترك سطور قديمة). الحسابات الجديدة تُسجَّل لإعادة الحساب؛ القديمة سُجِّلت قبل.
Future<void> _replayEmbeddedJournalLines(
  AppDatabase db,
  DeltaPullColumnFilter columnFilter,
  int entryId,
  List embedded,
) async {
  try {
    await db.customStatement('DELETE FROM journal_entry_lines WHERE entry_id = ?', [entryId]);
    for (final raw in embedded) {
      if (raw is! Map) continue;
      final lineRow = await columnFilter.apply(db, 'journal_entry_lines', Map<String, dynamic>.from(raw));
      lineRow['entry_id'] = entryId; // الرأس تبنّى id الخادم؛ حماية من حمولة بلا entry_id
      await db.customStatement(
        'INSERT OR REPLACE INTO journal_entry_lines (${lineRow.keys.join(', ')}) '
        'VALUES (${List.filled(lineRow.length, '?').join(', ')})',
        lineRow.values.toList(),
      );
    }
    if (embedded.isNotEmpty) {
      db.notifyUpdates({
        const TableUpdate('journal_entry_lines', kind: UpdateKind.insert),
        const TableUpdate('journal_entry_lines', kind: UpdateKind.update),
      });
    }
  } catch (e) {
    debugPrint('[DeltaPull] journal_entry_lines replay for entry=$entryId: $e');
  } finally {
    // حتى لو فشل الإدراج بعد الحذف: ما بقي من سطور يُحتسَب.
    _markLedgerDirty(db, await _journalEntryAccountIds(db, entryId));
  }
}