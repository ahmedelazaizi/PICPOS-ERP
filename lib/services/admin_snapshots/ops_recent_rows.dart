import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../data/database/database.dart';

/// Rows of the `ops.recent` snapshot (contract: ops_recent_contract.md).
///
/// The payload carries only what the contract lists: no customer name/phone,
/// no items, no cost/profit. A sales return is read ONLY from `sales_invoices`
/// (`sale_type='return'`): a posted return draft (desktop form) and a phone
/// return both end as such a row, so reading `return_drafts` too would list
/// the same return twice.
class OpsRecentRows {
  OpsRecentRows(this.db);
  final AppDatabase db;

  static const limit = 50;
  static const noteMax = 80;
  static const _saleStatuses = ['completed', 'partial_return', 'returned'];

  /// Newest first, at most [limit] rows, for `all` (null) or one branch. A
  /// branch scope keeps only that branch's rows (same as the approvals scope).
  Future<List<Map<String, Object?>>> forBranch(int? branchId) async {
    final names = {
      for (final u in await db.select(db.users).get()) u.id: u.displayName,
    };
    Expression<bool> inBranch(GeneratedColumn<int> column) =>
        branchId == null ? const Constant(true) : column.equals(branchId);
    final rows = <Map<String, Object?>>[
      ...await _invoices(inBranch, names, isReturn: false),
      ...await _invoices(inBranch, names, isReturn: true),
      ...await _voids(inBranch, names),
      ...await _shifts(inBranch, names),
      ...await _expenses(inBranch, names),
    ];
    rows.sort((a, b) {
      final byTime = (b['at'] as int).compareTo(a['at'] as int);
      return byTime != 0
          ? byTime
          : (b['key'] as String).compareTo(a['key'] as String);
    });
    return rows.take(limit).toList();
  }

  Map<String, Object?> _row(
    String type,
    Object id,
    DateTime at,
    int? branchId,
    String? user,
    String? ref,
    num? amount,
    String status, {
    String? note,
  }) => {
    'key': '$type:$id',
    'type': type,
    'at': at.toUtc().millisecondsSinceEpoch,
    'branchId': branchId,
    'user': user,
    'ref': (ref == null || ref.trim().isEmpty) ? null : ref.trim(),
    'amount': amount?.abs().toStringAsFixed(AppConstants.decimalPlaces),
    'status': status,
    'note': note,
  };

  Future<List<Map<String, Object?>>> _invoices(
    Expression<bool> Function(GeneratedColumn<int>) inBranch,
    Map<int, String> names, {
    required bool isReturn,
  }) async {
    final found =
        await (db.select(db.salesInvoices)
              ..where(
                (i) =>
                    i.isDeleted.equals(false) &
                    i.status.isIn(_saleStatuses) &
                    (isReturn
                        ? i.saleType.equals('return')
                        : i.saleType.equals('return').not()) &
                    inBranch(i.branchId),
              )
              ..orderBy([
                (i) => OrderingTerm.desc(i.invoiceDate),
                (i) => OrderingTerm.desc(i.id),
              ])
              ..limit(limit))
            .get();
    return [
      for (final i in found)
        _row(
          isReturn ? 'sale_return' : 'sale',
          i.id,
          i.invoiceDate,
          i.branchId,
          names[i.userId],
          i.invoiceNumber,
          i.total,
          isReturn ? 'posted' : 'completed',
        ),
    ];
  }

  Future<List<Map<String, Object?>>> _voids(
    Expression<bool> Function(GeneratedColumn<int>) inBranch,
    Map<int, String> names,
  ) async {
    final found =
        await (db.select(db.salesInvoices)
              ..where(
                (i) =>
                    i.status.equals('voided') &
                    i.deletedAt.isNotNull() &
                    i.saleType.equals('return').not() &
                    inBranch(i.branchId),
              )
              ..orderBy([
                (i) => OrderingTerm.desc(i.deletedAt),
                (i) => OrderingTerm.desc(i.id),
              ])
              ..limit(limit))
            .get();
    return [
      for (final i in found)
        _row(
          'invoice_void',
          i.id,
          i.deletedAt!,
          i.branchId,
          names[i.deletedBy ?? i.userId],
          i.invoiceNumber,
          i.total,
          'cancelled',
        ),
    ];
  }

  Future<List<Map<String, Object?>>> _shifts(
    Expression<bool> Function(GeneratedColumn<int>) inBranch,
    Map<int, String> names,
  ) async {
    Future<List<Shift>> shifts(
      Expression<bool> Function($ShiftsTable) where,
      GeneratedColumn<DateTime> Function($ShiftsTable) order,
    ) =>
        (db.select(db.shifts)
              ..where((s) => s.deletedAt.isNull() & inBranch(s.branchId) & where(s))
              ..orderBy([
                (s) => OrderingTerm.desc(order(s)),
                (s) => OrderingTerm.desc(s.id),
              ])
              ..limit(limit))
            .get();
    final opened = await shifts((_) => const Constant(true), (s) => s.startTime);
    final closed = await shifts(
      (s) => s.endTime.isNotNull() & s.closingMethod.equals('force_close').not(),
      (s) => s.endTime,
    );
    final forced = await shifts(
      (s) => s.endTime.isNotNull() & s.closingMethod.equals('force_close'),
      (s) => s.endTime,
    );
    final actors = await _forceCloseActors([for (final s in forced) s.id]);
    return [
      for (final s in opened)
        _row('shift_open', s.id, s.startTime, s.branchId, names[s.userId], null,
            s.openingBalance, 'open'),
      for (final s in closed)
        _row('shift_close', s.id, s.endTime!, s.branchId, names[s.userId], null,
            s.actualCash, 'closed'),
      for (final s in forced)
        _row('shift_force_close', s.id, s.endTime!, s.branchId,
            actors[s.id] ?? names[s.userId], null, s.actualCash, 'closed',
            note: _shortNote(s.notes)),
    ];
  }

  /// The manager who forced the close: the `shift_force_close` activity row.
  Future<Map<int, String>> _forceCloseActors(List<int> shiftIds) async {
    if (shiftIds.isEmpty) return const {};
    final logs =
        await (db.select(db.activityLogs)
              ..where(
                (l) =>
                    l.action.equals('shift_force_close') &
                    l.entityId.isIn(shiftIds),
              )
              ..orderBy([(l) => OrderingTerm.asc(l.id)]))
            .get();
    return {for (final l in logs) l.entityId!: l.userName};
  }

  /// The closing reason only, one line, at most [noteMax] characters.
  static String? _shortNote(String? raw) {
    final text = (raw ?? '')
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;
    final runes = text.runes.toList();
    return runes.length <= noteMax
        ? text
        : String.fromCharCodes(runes.take(noteMax)).trimRight();
  }

  Future<List<Map<String, Object?>>> _expenses(
    Expression<bool> Function(GeneratedColumn<int>) inBranch,
    Map<int, String> names,
  ) async {
    final found =
        await (db.select(db.opExpenses)
              ..where(
                (e) =>
                    e.deletedAt.isNull() &
                    e.status.isIn(const ['approved', 'paid']) &
                    inBranch(e.branchId),
              )
              ..orderBy([
                (e) => OrderingTerm.desc(e.createdAt),
                (e) => OrderingTerm.desc(e.id),
              ])
              ..limit(limit))
            .get();
    return [
      for (final e in found)
        _row('expense', e.id, e.createdAt, e.branchId, names[e.userId],
            e.reference, e.amount, 'posted'),
    ];
  }
}
