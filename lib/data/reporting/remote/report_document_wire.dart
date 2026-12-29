import '../../../domain/reporting/reporting.dart';
import 'remote_report_center.dart';

/// صيغة معاينة المستند. الحقل المحجوب لا مفتاح له في الرد.
abstract final class ReportDocumentWire {
  static const String path = '/api/reports/document';

  static Map<String, Object?> document(ReportDocument d) => {
        'kind': d.kind.name,
        'id': d.id,
        'number': d.number,
        'date': _moment(d.date),
        'is_return': d.isReturn,
        'currency': d.currencyCode,
        'decimals': d.decimalPlaces,
        'before_tax': d.beforeTax,
        'tax': d.tax,
        'discount': d.discount,
        'total': d.total,
        'paid': d.paid,
        'cost': ?d.cost,
        'party': ?d.party,
        'branch': ?d.branch,
        'warehouse': ?d.warehouse,
        'user': ?d.user,
        'payment_method': ?d.paymentMethod,
        'lines': [
          for (final l in d.lines)
            {
              'product': l.product,
              'code': ?l.code,
              'quantity': l.quantity,
              'unit': ?l.unit,
              'unit_price': l.unitPrice,
              'discount': l.discount,
              'tax': l.tax,
              'total': l.total,
            },
        ],
        if (d.entries case final entries?)
          'entries': [
            for (final e in entries)
              {
                'number': e.number,
                'date': _moment(e.date),
                'description': ?e.description,
                'lines': [
                  for (final l in e.lines)
                    {
                      'code': l.accountCode,
                      'account': l.account,
                      'debit': l.debit,
                      'credit': l.credit,
                    },
                ],
              },
          ],
      };

  static ReportDocument documentFrom(Map<String, Object?> json) =>
      ReportDocument(
        kind: ReportDocumentKind.values.byName(json['kind'] as String),
        id: json['id'] as int,
        number: json['number'] as String,
        date: DateTime.parse(json['date'] as String),
        isReturn: json['is_return'] as bool,
        currencyCode: json['currency'] as String,
        decimalPlaces: json['decimals'] as int,
        beforeTax: json['before_tax'] as int,
        tax: json['tax'] as int,
        discount: json['discount'] as int,
        total: json['total'] as int,
        paid: json['paid'] as int,
        cost: json['cost'] as int?,
        party: json['party'] as String?,
        branch: json['branch'] as String?,
        warehouse: json['warehouse'] as String?,
        user: json['user'] as String?,
        paymentMethod: json['payment_method'] as String?,
        lines: [
          for (final l in _maps(json['lines']))
            ReportDocumentLine(
              product: l['product'] as String,
              code: l['code'] as String?,
              quantity: (l['quantity'] as num).toDouble(),
              unit: l['unit'] as String?,
              unitPrice: l['unit_price'] as int,
              discount: l['discount'] as int,
              tax: l['tax'] as int,
              total: l['total'] as int,
            ),
        ],
        entries: json['entries'] == null
            ? null
            : [
                for (final e in _maps(json['entries']))
                  ReportDocumentEntry(
                    number: e['number'] as String,
                    date: DateTime.parse(e['date'] as String),
                    description: e['description'] as String?,
                    lines: [
                      for (final l in _maps(e['lines']))
                        ReportEntryLine(
                          accountCode: l['code'] as String,
                          account: l['account'] as String,
                          debit: l['debit'] as int,
                          credit: l['credit'] as int,
                        ),
                    ],
                  ),
              ],
      );

  static Iterable<Map<String, Object?>> _maps(Object? json) =>
      (json as List<Object?>).cast<Map<String, Object?>>();

  static Map<String, Object?> matches(List<ReportDocumentMatch> found) => {
        'matches': [
          for (final m in found)
            {
              'kind': m.kind.name,
              'id': m.id,
              'report': m.reportId,
              'number': m.number,
              'date': _moment(m.date),
              'is_return': m.isReturn,
              'party': ?m.party,
              'branch': ?m.branch,
            },
        ],
      };

  static List<ReportDocumentMatch> matchesFrom(Map<String, Object?> json) => [
        for (final m in _maps(json['matches']))
          ReportDocumentMatch(
            kind: ReportDocumentKind.values.byName(m['kind'] as String),
            id: m['id'] as int,
            reportId: m['report'] as String,
            number: m['number'] as String,
            date: DateTime.parse(m['date'] as String),
            isReturn: m['is_return'] as bool,
            party: m['party'] as String?,
            branch: m['branch'] as String?,
          ),
      ];

  /// ساعة حائط بلا منطقة، كبقية تواريخ التقارير.
  static String _moment(DateTime t) => t.toLocal().toIso8601String();
}

/// معاينة المستند من الجهاز الفرعي والمرآة: من الرئيسي، لا من نسخة الجهاز.
class RemoteReportDocuments implements ReportDocumentSource {
  RemoteReportDocuments({ReportTransport? transport})
      : _send = transport ?? RemoteReportCenter.viaProxy;

  final ReportTransport _send;

  @override
  Future<ReportDocument> open(String reportId, int documentId) async {
    final (status, json) = await _send(
        ReportDocumentWire.path, {'report': reportId, 'id': documentId});
    if (status != 200) throw RemoteReportCenter.failure(status, json);
    return ReportDocumentWire.documentFrom(json);
  }

  @override
  Future<List<ReportDocumentMatch>> find(String number) async {
    final (status, json) =
        await _send(ReportDocumentWire.path, {'number': number});
    if (status != 200) throw RemoteReportCenter.failure(status, json);
    return ReportDocumentWire.matchesFrom(json);
  }
}
