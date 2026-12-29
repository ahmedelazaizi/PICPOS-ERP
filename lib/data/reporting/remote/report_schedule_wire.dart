import 'dart:convert';

import '../../../domain/reporting/reporting.dart';
import 'remote_report_center.dart';
import 'report_library_wire.dart' show ReportLibraryWire;

/// صيغة الجدولة بين الرئيسي وأجهزته. لا يُقرأ من الجهاز صاحب الجدولة: الهوية من
/// الجلسة.
abstract final class ReportScheduleWire {
  static const String loadPath = '/api/reports/schedules';
  static const String savePath = '/api/reports/schedules/save';
  static const String deletePath = '/api/reports/schedules/delete';
  static const String filePath = '/api/reports/schedules/file';
  static const String rejectedCode = 'report_schedule_rejected';

  static Map<String, Object?> book(ReportScheduleBook b) => {
        'choose_folder': b.canChooseFolder,
        'schedules': [
          for (final s in b.schedules)
            {
              'id': s.id,
              'version': s.version,
              ..._content(s.name, s.reportId, s.config, s.period, s.recurrence,
                  s.format, s.isActive, s.folder, s.emails),
              'next': ?s.nextRunAt?.toIso8601String(),
              'runs': [for (final r in s.runs) _run(r)],
            },
        ],
      };

  static ReportScheduleBook bookFrom(Map<String, Object?> json) =>
      ReportScheduleBook(
        canChooseFolder: json['choose_folder'] == true,
        schedules: [
          for (final s in json['schedules'] as List<Object?>)
            _scheduleFrom(s as Map<String, Object?>),
        ],
      );

  static ReportSchedule _scheduleFrom(Map<String, Object?> json) {
    final d = draftFrom(json);
    return ReportSchedule(
      id: d.id!,
      version: d.version,
      name: d.name,
      reportId: d.reportId,
      config: d.config,
      period: d.period,
      recurrence: d.recurrence,
      format: d.format,
      isActive: d.isActive,
      folder: d.folder,
      emails: d.emails,
      nextRunAt: _moment(json['next']),
      runs: [
        for (final r in json['runs'] as List<Object?>)
          _runFrom(r as Map<String, Object?>),
      ],
    );
  }

  static Map<String, Object?> _run(ReportScheduleRun r) => {
        'id': r.id,
        'due': r.dueAt.toIso8601String(),
        'state': r.state.name,
        'attempts': r.attempts,
        'finished': ?r.finishedAt?.toIso8601String(),
        'rows': ?r.rowCount,
        'format': ?r.format?.name,
        'has_file': r.hasFile,
        'error': ?r.error?.name,
      };

  static ReportScheduleRun _runFrom(Map<String, Object?> json) =>
      ReportScheduleRun(
        id: json['id'] as String,
        dueAt: _moment(json['due'])!,
        state: ReportRunState.values.byName(json['state'] as String),
        attempts: json['attempts'] as int,
        finishedAt: _moment(json['finished']),
        rowCount: json['rows'] as int?,
        format: ReportFileFormat.values.asNameMap()[json['format']],
        hasFile: json['has_file'] == true,
        error: ReportRunError.values.asNameMap()[json['error']],
      );

  static Map<String, Object?> draft(ReportScheduleDraft d) => {
        'id': ?d.id,
        'version': d.version,
        ..._content(d.name, d.reportId, d.config, d.period, d.recurrence,
            d.format, d.isActive, d.folder, d.emails),
      };

  static Map<String, Object?> _content(
    String name,
    String reportId,
    ReportViewConfig config,
    ReportRelativePeriod period,
    ReportRecurrence recurrence,
    ReportFileFormat format,
    bool isActive,
    String? folder,
    List<String> emails,
  ) =>
      {
        'name': name,
        'report': reportId,
        'config': config.encode(),
        'period': period.code,
        'frequency': recurrence.frequency.name,
        'minute': recurrence.minuteOfDay,
        'weekdays': [...recurrence.weekdays],
        'month_day': recurrence.monthDay,
        'format': format.name,
        'active': isActive,
        'folder': ?folder,
        if (emails.isNotEmpty) 'emails': emails,
      };

  /// يرمي [FormatException] لأي حقل بنوع خاطئ أو قيمة غير معروفة.
  static ReportScheduleDraft draftFrom(Map<String, Object?> json) {
    if (json
        case {
          'name': final String name,
          'report': final String report,
          'config': final String config,
          'version': final int version,
          'period': final String period,
          'frequency': final String frequency,
          'minute': final int minute,
          'weekdays': final List<Object?> weekdays,
          'month_day': final int monthDay,
          'format': final String format,
          'active': final bool active,
        } when weekdays.length <= 7) {
      final id = json['id'], folder = json['folder'];
      final emails = json['emails'] ?? const <Object?>[];
      if (id is! String? || folder is! String? || emails is! List<Object?>) {
        throw const FormatException('schedule');
      }
      return ReportScheduleDraft(
        emails: [
          for (final e in emails)
            e is String ? e : throw const FormatException('emails'),
        ],
        id: id,
        version: version,
        name: name,
        reportId: report,
        config: ReportViewConfig.decode(config),
        period:
            ReportRelativePeriod.values.where((p) => p.code == period).firstOrNull ??
                (throw const FormatException('period')),
        recurrence: ReportRecurrence(
          frequency: ReportFrequency.values.asNameMap()[frequency] ??
              (throw const FormatException('frequency')),
          minuteOfDay: minute,
          weekdays: {
            for (final d in weekdays)
              d is int ? d : throw const FormatException('weekdays'),
          },
          monthDay: monthDay,
        ),
        format: ReportFileFormat.values.asNameMap()[format] ??
            (throw const FormatException('format')),
        isActive: active,
        folder: folder,
      );
    }
    throw const FormatException('schedule');
  }

  static DateTime? _moment(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static Map<String, Object?> rejection(ReportScheduleRejected r) =>
      {'error': r.message, 'code': rejectedCode, 'issue': r.issue.name};

  static ReportScheduleRejected? rejectionFrom(Map<String, Object?> json) {
    if (json['code'] != rejectedCode) return null;
    final issue = ReportScheduleIssue.values.asNameMap()[json['issue']];
    return issue == null ? null : ReportScheduleRejected(issue);
  }

  static T need<T>(Map<String, Object?> json, String key) =>
      ReportLibraryWire.need<T>(json, key);
}

/// جداول المستخدم على الجهاز الفرعي والمرآة: تُحفظ وتُنفَّذ على الرئيسي.
class RemoteReportSchedules implements ReportScheduleStore {
  RemoteReportSchedules({ReportTransport? transport})
      : _send = transport ?? RemoteReportCenter.viaProxy;

  final ReportTransport _send;

  Future<Map<String, dynamic>> _call(
    String path, [
    Map<String, Object?> body = const {},
  ]) async {
    final (status, json) = await _send(path, body);
    if (status == 200) return json;
    throw ReportScheduleWire.rejectionFrom(json) ??
        RemoteReportCenter.failure(status, json);
  }

  @override
  Future<ReportScheduleBook> load() async =>
      ReportScheduleWire.bookFrom(await _call(ReportScheduleWire.loadPath));

  @override
  Future<void> save(ReportScheduleDraft draft) =>
      _call(ReportScheduleWire.savePath, ReportScheduleWire.draft(draft));

  @override
  Future<void> delete(String id, {required int version}) =>
      _call(ReportScheduleWire.deletePath, {'id': id, 'version': version});

  @override
  Future<List<int>> file(String runId) async => base64.decode(
      (await _call(ReportScheduleWire.filePath, {'run': runId}))['bytes']
          as String);
}
