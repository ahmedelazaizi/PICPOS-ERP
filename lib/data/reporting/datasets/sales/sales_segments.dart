import '../../../../core/i18n/tr.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';

/// الحداثة والتكرار والقيمة لكل عميل: درجة 1..3 من أثلاث توزيع النتائج نفسها،
/// بقاعدة تقرير «تقسيم العملاء» القائم.
void decorateCustomerSegments(DateTime end, List<ReportGroup> groups) {
  final scored = <({ReportGroup group, int days, int count, int total})>[];
  for (final group in groups) {
    final customer = group.cells['customer'];
    final last = group.cells['last_sale_date']?.value;
    if (customer?.id == null || last is! DateTime) continue;
    final invoices = <Object>{};
    var total = 0;
    for (final fact in group.facts) {
      final key = fact.distinct['sales_count'];
      if (key != null) invoices.add(key);
      total += fact.sums['sales_total'] ?? 0;
    }
    final days = DateTime.utc(end.year, end.month, end.day)
        .difference(DateTime.utc(last.year, last.month, last.day))
        .inDays;
    scored.add((
      group: group,
      days: days < 0 ? 0 : days,
      count: invoices.length,
      total: total,
    ));
  }
  final recency = [for (final s in scored) s.days]..sort();
  final frequency = [for (final s in scored) s.count]..sort();
  final money = [for (final s in scored) s.total]..sort();
  for (final s in scored) {
    // الأقل أياماً أعلى درجة.
    final r = 4 - _third(s.days, recency);
    final f = _third(s.count, frequency);
    final m = _third(s.total, money);
    s.group.cells['rfm_score'] = ReportCell('$r-$f-$m');
    s.group.cells['customer_segment'] = ReportCell(_segment(r, f + m));
  }
}

int _third(int value, List<int> ascending) {
  int at(double q) => ascending[((ascending.length - 1) * q).round()];
  return value <= at(1 / 3) ? 1 : (value <= at(2 / 3) ? 2 : 3);
}

String _segment(int r, int fm) {
  if (r >= 3 && fm >= 5) return tr('الأوفياء');
  if (r >= 3) return tr('نشِطون');
  if (r == 2 && fm >= 4) return tr('معرَّضون للفقد');
  if (r <= 1 && fm >= 4) return tr('ثمينون نائمون');
  return tr('نائمون');
}
