import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';

/// أثر حركة الخزينة على رصيد صندوقها؛ `null` = سند بلا نقد (مذكرة أو شيك).
/// و`closing` لا يكتبه مسار قائم، وتعريف الصيانة أنه بلا أثر.
int? signedCash(String type, int amount) => switch (type) {
      'receipt' || 'deposit' => amount,
      'payment' || 'withdrawal' => -amount,
      _ => null,
    };

class SafeInfo {
  SafeInfo(Map<String, dynamic> r)
      : id = SalesQueries.intOf(r['id'])!,
        name = '${r['name']}',
        kind = '${r['safe_type']}',
        branchId = SalesQueries.intOf(r['branch_id']),
        balance = minorOf(r['balance']),
        isLive = (r['is_active'] == true || r['is_active'] == 1) &&
            r['deleted_at'] == null;

  final int id;
  final String name;

  /// cash أو bank أو click (محفظة كليك).
  final String kind;
  final int? branchId;

  /// الرصيد الجاري المخزَّن: مصدر الحقيقة لرصيد الصندوق.
  final int balance;
  final bool isLive;

  ReportCell get cell => ReportCell(name, key: id, id: id);

  ReportCell get kindCell => ReportCell(
        switch (kind) {
          'bank' => tr('بنك'),
          'click' => tr('محفظة كليك'),
          _ => tr('صندوق'),
        },
        key: kind,
      );
}

/// الصناديق والبنوك والمحافظ وحركاتها داخل نطاق المستخدم.
class CashBook {
  CashBook._(this.sql, this.names, this._query);

  final SalesQueries sql;
  final SalesLookups names;
  final ReportQuery _query;
  final Map<int, SafeInfo> safes = {};

  AppDatabase get db => sql.db;

  static Future<CashBook> load(AppDatabase db, ReportQuery query) async {
    final sql = SalesQueries(db);
    final out = CashBook._(sql, await SalesLookups.load(sql), query);
    for (final r in await sql.select('SELECT * FROM safes ORDER BY id')) {
      final safe = SafeInfo(r);
      out.safes[safe.id] = safe;
    }
    return out;
  }

  bool inScope(SafeInfo safe) =>
      _query.inBranchScope(safe.branchId) && _query.accepts('safe', safe.id);

  /// الحركات من [start] حتى الآن بترتيبها.
  Future<Rows> since(DateTime start) => sql.select(
        'SELECT * FROM safe_transactions WHERE deleted_at IS NULL '
        'AND created_at >= ? ORDER BY created_at, id',
        [db.dateVar(start)],
      );
}
