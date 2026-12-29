import '../../../domain/reporting/reporting.dart';
import '../../../services/server_proxy.dart';
import 'remote_report_center.dart';
import 'report_wire.dart';

/// صيغة بيانات الملف بين الرئيسي وأجهزته. الملف نفسه يُكتب على الجهاز الطالب.
abstract final class ReportExportWire {
  static const String path = '/api/reports/export';

  static Map<String, Object?> request(
    ReportRequest request,
    ReportUse use,
    int? selectedRows,
  ) =>
      {
        ...ReportWire.request(request),
        'use': use.name,
        'selected': ?selectedRows,
      };

  static ({ReportRequest request, ReportUse use, int? selectedRows})
      requestFrom(Map<String, Object?> json) {
    final selected = json['selected'];
    if (selected is! int? || selected != null && selected < 1) {
      throw const FormatException('selected');
    }
    return (
      request: ReportWire.requestFrom(json),
      use: switch (json['use']) {
        'print' => ReportUse.print,
        'export' => ReportUse.export,
        _ => throw const FormatException('use'),
      },
      selectedRows: selected,
    );
  }

  static Map<String, Object?> data(ReportExportData d) => {
        'result': ReportWire.result(d.result),
        'company': {
          'name': d.company.name,
          'name_en': ?d.company.nameEn,
          'phone': ?d.company.phone,
          'address': ?d.company.address,
          'tax_id': ?d.company.taxId,
          'cr_number': ?d.company.crNumber,
        },
        'branches': ?d.branches,
        'filter_names': d.filterNames,
      };

  static ReportExportData dataFrom(Map<String, Object?> json) {
    final company = json['company'] as Map<String, Object?>;
    final branches = json['branches'] as List<Object?>?;
    return ReportExportData(
      result: ReportWire.resultFrom(json['result'] as Map<String, Object?>),
      company: ReportCompany(
        name: company['name'] as String,
        nameEn: company['name_en'] as String?,
        phone: company['phone'] as String?,
        address: company['address'] as String?,
        taxId: company['tax_id'] as String?,
        crNumber: company['cr_number'] as String?,
      ),
      branches: branches == null ? null : List<String>.from(branches),
      filterNames: {
        for (final MapEntry(:key, :value)
            in (json['filter_names'] as Map<String, Object?>).entries)
          key: List<String>.from(value as List<Object?>),
      },
    );
  }
}

/// تصدير الجهاز الفرعي والمرآة: البيانات والصلاحية والتدقيق من الرئيسي.
class RemoteReportExports implements ReportExportSource {
  RemoteReportExports({ReportTransport? transport})
      : _send = transport ?? _viaProxy;

  /// كل الصفوف لا صفحة: أطول من مهلة العرض.
  static const Duration timeout = Duration(minutes: 5);

  final ReportTransport _send;

  static Future<(int, Map<String, dynamic>)> _viaProxy(
    String path,
    Map<String, Object?> body,
  ) =>
      ServerProxy.instance
          .whDeskCall('POST', path, body: body, timeout: timeout);

  @override
  Future<ReportExportData> load(
    ReportRequest request, {
    required ReportUse use,
    int? selectedRows,
  }) async {
    final (status, json) = await _send(ReportExportWire.path,
        ReportExportWire.request(request, use, selectedRows));
    if (status == 200) return ReportExportWire.dataFrom(json);
    throw RemoteReportCenter.failure(status, json);
  }
}
