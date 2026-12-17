/// The signed `ops.recent` snapshot (CON-W, contract ops_recent_contract):
/// the latest office/cashier operations (sales, returns, shifts, voids,
/// expenses), newest first, at most 50 rows per scope. The desktop builds and
/// signs it; the phone verifies it with `verifySnapshot` and only then parses.
///
/// Parsing is tolerant by design: a newer desktop may add types or fields, so
/// an incomplete row is skipped (and counted) and an unknown `type` is kept
/// as is. Nothing here throws on server/desktop data.
library;

/// Operation types the contract defines today. A row may carry any other
/// string: compare with [OpsRecentRow.isKnownType] before relying on it.
abstract final class OpsRecentTypes {
  static const sale = 'sale';
  static const saleReturn = 'sale_return';
  static const shiftOpen = 'shift_open';
  static const shiftClose = 'shift_close';
  static const shiftForceClose = 'shift_force_close';
  static const invoiceVoid = 'invoice_void';
  static const expense = 'expense';

  static const all = {sale, saleReturn, shiftOpen, shiftClose, shiftForceClose, invoiceVoid, expense};
}

/// One operation. [at] is the real event time (UTC); [amount] stays the text
/// the desktop formatted with the company decimals (never parsed to double).
class OpsRecentRow {
  const OpsRecentRow({
    required this.key,
    required this.type,
    required this.at,
    this.branchId,
    this.user,
    this.ref,
    this.amount,
    this.status,
    this.note,
  });

  final String key;

  /// One of [OpsRecentTypes.all] or a type a newer desktop introduced.
  final String type;
  final DateTime at;
  final int? branchId;
  final String? user;
  final String? ref;
  final String? amount;
  final String? status;
  final String? note;

  bool get isKnownType => OpsRecentTypes.all.contains(type);

  /// Null when [raw] is not a map or lacks a usable `key`, `type` or `at`.
  static OpsRecentRow? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final type = _text(raw['type']);
    final atMs = raw['at'];
    if (key == null || key.isEmpty || type == null || type.isEmpty) return null;
    if (atMs is! num || !atMs.isFinite) return null;
    final DateTime at;
    try {
      at = DateTime.fromMillisecondsSinceEpoch(atMs.toInt(), isUtc: true);
    } on Object {
      return null; // out of the DateTime range
    }
    final branch = raw['branchId'];
    return OpsRecentRow(
      key: key,
      type: type,
      at: at,
      branchId: branch is int ? branch : null,
      user: _text(raw['user']),
      ref: _text(raw['ref']),
      amount: _text(raw['amount']),
      status: _text(raw['status']),
      note: _text(raw['note']),
    );
  }

  static String? _text(Object? v) => v is String ? v : (v is num ? '$v' : null);
}

/// The parsed payload: [rows] (newest first, as signed) and how many rows
/// were [skipped] because they were incomplete.
class OpsRecentPayload {
  const OpsRecentPayload({required this.rows, this.skipped = 0});

  static const empty = OpsRecentPayload(rows: []);

  final List<OpsRecentRow> rows;
  final int skipped;

  /// Never throws: a payload that is not a map, or without a `rows` list,
  /// yields [empty].
  static OpsRecentPayload parse(Object? payload) {
    if (payload is! Map) return empty;
    final raw = payload['rows'];
    if (raw is! List) return empty;
    final rows = <OpsRecentRow>[];
    var skipped = 0;
    for (final r in raw) {
      final row = OpsRecentRow.tryParse(r);
      if (row == null) {
        skipped++;
      } else {
        rows.add(row);
      }
    }
    return OpsRecentPayload(rows: List.unmodifiable(rows), skipped: skipped);
  }
}
