import '../../../domain/reporting/reporting.dart';
import '../../../services/server_proxy.dart';
import 'report_wire.dart';

/// `POST` إلى الرئيسي بهوية الجلسة الموقَّعة؛ يعيد الحالة والجسم.
typedef ReportTransport = Future<(int, Map<String, dynamic>)> Function(
    String path, Map<String, Object?> body);

/// ردّ من الرئيسي ليس نتيجة ولا سبب رفض معروفاً (جلسة منتهية، نسخة أقدم).
class ReportServerException implements Exception {
  const ReportServerException(this.status, this.code);

  final int status;
  final String? code;

  @override
  String toString() => 'ReportServerException($status, $code)';
}

/// التقارير وخيارات فلاترها على الجهاز الفرعي والمرآة: كلها من الرئيسي.
///
/// `access` لا يُرسل: الرئيسي يحسب الصلاحية والنطاق من الجلسة. وانقطاع الشبكة
/// خطأ يُعرض؛ لا تُحسب أرقام من نسخة الجهاز لأنها قد تنقصها مستندات.
class RemoteReportCenter implements ReportEngine, ReportFilterOptionSource {
  RemoteReportCenter({ReportTransport? transport})
      : _send = transport ?? viaProxy;

  /// التقرير الثقيل يتجاوز مهلة الكتابة (8 ثوانٍ)، ولا طابور له.
  static const Duration timeout = Duration(seconds: 60);

  final ReportTransport _send;

  static Future<(int, Map<String, dynamic>)> viaProxy(
    String path,
    Map<String, Object?> body,
  ) =>
      ServerProxy.instance
          .whDeskCall('POST', path, body: body, timeout: timeout);

  Future<Map<String, dynamic>> _call(
    String path,
    Map<String, Object?> body,
  ) async {
    final (status, json) = await _send(path, body);
    if (status == 200) return json;
    throw failure(status, json);
  }

  /// سبب الرفض كما أرسله الرئيسي، أو [ReportServerException].
  static Exception failure(int status, Map<String, dynamic> json) =>
      ReportWire.rejectionFrom(json) ??
      ReportServerException(
          status, json['code'] is String ? json['code'] as String : null);

  @override
  Future<ReportResult> run(
    ReportRequest request, {
    required ReportAccess access,
  }) async =>
      ReportWire.resultFrom(
          await _call(ReportWire.runPath, ReportWire.request(request)));

  @override
  Future<List<ReportFilterOption>> load(
    ReportFilter filter, {
    required ReportAccess access,
    required List<Object> parentValues,
  }) async =>
      ReportWire.optionsResultFrom(await _call(ReportWire.optionsPath,
          {'filter': filter.id, 'parents': parentValues}));
}
