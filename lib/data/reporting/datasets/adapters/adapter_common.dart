import '../../../../core/utils/date_utils.dart';
import '../../../../domain/reporting/reporting.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_queries.dart';

/// أول لحظة وآخرها كما ترسلها الشاشات القائمة إلى استعلاماتها.
({DateTime from, DateTime to}) screenRange(ReportQuery query) {
  final period = query.period!;
  return (from: period.start, to: DateUtils.endOfDay(period.to));
}

/// الاستعلام المغلَّف يقبل قيمة واحدة: أكثر منها يُرفض ولا يُقتطع بصمت.
int? singleId(ReportQuery query, String filterId) {
  final ids = query.ids(filterId);
  if (ids == null || ids.isEmpty) return null;
  if (ids.length > 1) {
    throw ReportRejected(
        [ReportIssue(ReportIssueCode.invalidFilterValue, filterId)]);
  }
  return ids.single;
}

/// ما هو على الشركة كلها يُرفض لنطاق فروع محدود.
void requireWholeCompany(ReportQuery query) {
  if (query.branchIds != null) {
    throw ReportRejected(
        [const ReportIssue(ReportIssueCode.branchOutOfScope, 'branch')]);
  }
}

ReportCell textCell(String? value) => ReportCell(value, key: value ?? '-');

/// ترتيب ثابت بترتيب ما أعاده المصدر.
String sequence(int index) => '$index'.padLeft(9, '0');

Future<Map<int, String>> namesById(
  SalesQueries sql,
  String table,
  String column,
  Iterable<int> ids,
) async =>
    {
      for (final r in await sql.selectByIds(
          'SELECT id, $column AS name FROM $table WHERE id IN (?*)', ids))
        SalesQueries.intOf(r['id'])!: '${r['name']}',
    };
