import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../data/database/daos/report_schedule_dao.dart';
import '../../../data/database/database.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../../api/api_user_context.dart';
import '../delivery/report_mailer.dart';
import '../delivery/schedule_mail.dart';
import '../export/report_export_service.dart';
import '../export/report_file_builder.dart';
import '../export/report_sheet.dart';
import '../export/report_sheet_builder.dart';
import '../report_center_service.dart';
import '../user_report_grants.dart';
import 'report_file_store.dart';
import 'report_schedule_plan.dart';

typedef ReportFileWriter = Future<Uint8List> Function(
    ReportSheet sheet, ReportFileFormat format);

/// ينفّذ الجداول المستحقة على الرئيسي أو المستقل.
///
/// كل موعد يُنفَّذ مرة واحدة ولو عملت عمليتان معاً، ومحاولة انقطعت تُستعاد بعد
/// انتهاء حجزها. الإشعار يُكتب في معاملة إنهاء التشغيل نفسها، فلا يتكرر.
class ReportScheduleRunner {
  ReportScheduleRunner(
    this.db, {
    ReportCenterService? reports,
    ReportFileStore? files,
    ReportFileWriter? write,
    DateTime Function()? clock,
    ReportMailer? mailer,
  })  : _reports = reports ?? ReportCenterService(db),
        _mailer = mailer ?? ReportMailer.standard(),
        _files = files ?? ReportFileStore(),
        _write = write ?? buildReportFile,
        _now = clock ?? DateTime.now;

  final AppDatabase db;
  final ReportCenterService _reports;
  final ReportMailer _mailer;
  late final ReportExportService _exports = ReportExportService(_reports);
  final ReportFileStore _files;
  final ReportFileWriter _write;
  final DateTime Function() _now;

  /// يُجدَّد أثناء التنفيذ؛ وبعد انقطاع البرنامج ينتظر المدة كلها.
  static const Duration lease = Duration(minutes: 10);

  /// مدة حفظ الملف؛ وسطر التشغيل يبقى بعدها.
  static const Duration fileLifetime = Duration(days: 30);

  /// أقدم ما يُسجَّل من مواعيد فائتة: برنامج أُغلق سنة لا يكتب مئات الأسطر.
  static const int _maxMissedRecorded = 31;

  Future<void> tick() async {
    for (final schedule in await db.dueReportSchedules(_now())) {
      await _guard('تعذرت جدولة التقرير ${schedule.name}',
          () => _enqueue(schedule));
    }
    for (final run in await db.pendingReportRuns(_now())) {
      await _guard('تعذر تشغيل التقرير ${run.reportKey}', () => _start(run));
    }
    await _guard('تعذر حذف ملفات تقارير منتهية', _deleteExpired);
  }

  /// عطل في جدولة لا يوقف غيرها.
  static Future<void> _guard(String what, Future<void> Function() step) async {
    try {
      await step();
    } catch (error, stack) {
      AppLogger.instance.error(what, error, stack);
    }
  }

  // ── المواعيد ─────────────────────────────────────────────────────────────

  /// آخر موعد مضى يُنفَّذ، وما قبله فات.
  Future<void> _enqueue(ReportScheduleData schedule) {
    final now = _now();
    final recurrence = recurrenceOf(schedule);
    final past = [schedule.nextRunAt!];
    var next = recurrence.after(past.last);
    while (!next.isAfter(now)) {
      past.add(next);
      next = recurrence.after(next);
    }
    final kept = past.length > _maxMissedRecorded + 1
        ? past.sublist(past.length - _maxMissedRecorded - 1)
        : past;
    return db.enqueueReportRuns(schedule, next: next, [
      for (final due in kept) _newRun(schedule, due, isMissed: due != kept.last),
    ]);
  }

  ReportRunsCompanion _newRun(
    ReportScheduleData schedule,
    DateTime due, {
    required bool isMissed,
  }) =>
      ReportRunsCompanion.insert(
        globalId: Value(const Uuid().v4()),
        scheduleId: Value(schedule.id),
        reportKey: schedule.reportKey,
        runSource: const Value('schedule'),
        dueAt: Value(due),
        userId: schedule.ownerUserId,
        status: Value(isMissed
            ? ReportRunState.missed.name
            : ReportRunState.queued.name),
        finishedAt: Value(isMissed ? _now() : null),
        fileFormat: Value(schedule.fileFormat),
      );

  // ── التنفيذ ──────────────────────────────────────────────────────────────

  Future<void> _start(ReportRunData run) async {
    final now = _now();
    if (!await db.claimReportRun(run, now: now, leaseUntil: now.add(lease))) {
      return;
    }
    final attempt = _Attempt(run, run.attempts + 1);
    final heartbeat = Timer.periodic(lease ~/ 4, (_) {
      unawaited(_guard(
          'تعذر تجديد حجز تشغيل التقرير',
          () => db.renewReportRun(
              run.id, attempt.number, _now().add(lease))));
    });
    try {
      await _settle(attempt, await _attempt(attempt));
    } finally {
      heartbeat.cancel();
    }
  }

  Future<_Outcome> _attempt(_Attempt attempt) async {
    final run = attempt.run;
    final schedule = await db.reportScheduleById(run.scheduleId!);
    if (schedule == null || schedule.deletedAt != null || !schedule.isActive) {
      return const _Outcome(ReportRunState.cancelled);
    }
    attempt.schedule = schedule;
    if (attempt.number > schedule.maxAttempts) {
      return const _Outcome.failed(ReportRunError.interrupted, retry: false);
    }
    final owner = schedule.ownerUserId;
    final definition = _reports.registry.report(schedule.reportKey);
    if (definition == null) {
      return const _Outcome.failed(ReportRunError.invalidReport, retry: false);
    }
    // الصلاحية من القاعدة الآن، لا وقت الجدولة.
    final access = await ApiUserCtx.isUserLive(db, owner)
        ? (await UserReportGrants.load(db, owner)).forReport(definition)
        : UserReportGrants.denied;
    if (!canSchedule(access, definition)) return _Outcome.denied;
    try {
      return await _produce(attempt, schedule, definition, access);
    } on ReportRejected catch (rejected) {
      return ReportCenterService.isDenial(rejected)
          ? _Outcome.denied
          : const _Outcome.failed(ReportRunError.invalidReport, retry: false);
    } catch (error, stack) {
      AppLogger.instance
          .error('فشل التقرير المجدول ${schedule.name}', error, stack);
      return const _Outcome.failed(ReportRunError.generation);
    }
  }

  Future<_Outcome> _produce(
    _Attempt attempt,
    ReportScheduleData schedule,
    ReportDefinition definition,
    ReportAccess access,
  ) async {
    final run = attempt.run;
    final plan = planScheduledReport(
      registry: _reports.registry,
      definition: definition,
      access: access,
      config: ReportViewConfig.decode(schedule.configJson),
      period: periodOf(schedule),
      due: run.dueAt!,
    );
    final data = await _exports.load(plan.request,
        use: ReportUse.schedule,
        userId: schedule.ownerUserId,
        origin: (device: 'schedule', address: null));
    final format = ReportFileFormat.values.byName(schedule.fileFormat);
    final bytes = await _write(
      buildReportSheet(
        data: data,
        request: plan.request,
        order: plan.order,
        registry: _reports.registry,
        title: definition.isCustom ? schedule.name : null,
      ),
      format,
    );
    final stored = '${run.globalId}.${format.extension}';
    await _files.write(stored, bytes);
    final produced = ReportRunsCompanion(
      rowCount: Value(data.result.rowCount),
      paramsJson: Value(ReportRunParams.of(
              _reports.registry, definition, plan.request, access)
          .encode()),
      fileFormat: Value(format.name),
      filePath: Value(stored),
      fileExpiresAt: Value(_now().add(fileLifetime)),
    );
    final folder = folderOf(schedule);
    var folderFailed = false;
    if (folder != null) {
      try {
        await _files.copyTo(folder,
            _copyName(schedule, definition, plan.request, format, run), bytes);
        attempt.folderCopied = true;
      } on FileSystemException catch (error, stack) {
        AppLogger.instance
            .error('تعذرت الكتابة في مجلد الجدولة', error, stack);
        folderFailed = true;
      }
    }
    if (emailsOf(schedule).isNotEmpty) {
      final mail = await sendScheduledMail(
        db: db,
        mailer: _mailer,
        run: run,
        attempt: attempt.number,
        schedule: schedule,
        definition: definition,
        registry: _reports.registry,
        access: access,
        request: plan.request,
        data: data,
        fileName: reportFileName(definition, plan.request, format),
        mimeType: format.mimeType,
        bytes: bytes,
        now: _now,
      );
      attempt.mail = mail.deliveries;
      if (mail.error case final error?) {
        return _Outcome.failed(error,
            retry: mail.retry || folderFailed, file: produced);
      }
    }
    return folderFailed
        ? _Outcome.failed(ReportRunError.folder, file: produced)
        : _Outcome(ReportRunState.succeeded, file: produced);
  }

  /// موعد التشغيل ورقم الجدولة في الاسم: لا تكتب جدولة فوق ملف أخرى، والمحاولة
  /// الثانية تكتب فوق ملف الأولى.
  static String _copyName(
    ReportScheduleData schedule,
    ReportDefinition definition,
    ReportRequest request,
    ReportFileFormat format,
    ReportRunData run,
  ) {
    final name = reportFileName(definition, request, format);
    final due = run.dueAt!;
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${two(due.day)}${two(due.month)}-${two(due.hour)}${two(due.minute)}';
    final dot = name.length - format.extension.length - 1;
    return '${name.substring(0, dot)} ($stamp-${schedule.id})${name.substring(dot)}';
  }

  // ── الإنهاء ──────────────────────────────────────────────────────────────

  Future<void> _settle(_Attempt attempt, _Outcome outcome) async {
    final now = _now();
    final schedule = attempt.schedule;
    final file = outcome.file ?? const ReportRunsCompanion();
    if (outcome.retry && attempt.number < schedule!.maxAttempts) {
      await db.settleReportRun(
        attempt.run.id,
        attempt.number,
        file.copyWith(
          status: Value(ReportRunState.queued.name),
          nextRetryAt: Value(now.add(Duration(minutes: schedule.retryMinutes))),
          errorCode: Value(outcome.error?.name),
        ),
      );
      return;
    }
    // الملف نفسه سليم وتعذر تسليمه: «اكتمل دون كل النسخ» لا «فشل».
    final state = outcome.file != null && outcome.error != null
        ? ReportRunState.partial
        : outcome.state;
    await db.transaction(() async {
      final settled = await db.settleReportRun(
        attempt.run.id,
        attempt.number,
        file.copyWith(
          status: Value(state.name),
          finishedAt: Value(now),
          nextRetryAt: const Value(null),
          errorCode: Value(outcome.error?.name),
          deliveriesJson: Value(schedule == null
              ? null
              : _deliveries(attempt, schedule, state, now)),
        ),
      );
      if (settled && schedule != null && state != ReportRunState.cancelled) {
        await _notify(attempt.run, schedule, state, outcome.error);
      }
    });
  }

  static String _deliveries(
    _Attempt attempt,
    ReportScheduleData schedule,
    ReportRunState state,
    DateTime at,
  ) =>
      jsonEncode([
        {
          'channel': 'inapp',
          'userId': schedule.ownerUserId,
          'status': 'sent',
          'at': at.toIso8601String(),
        },
        if (folderOf(schedule) != null)
          {
            'channel': 'folder',
            'status': attempt.folderCopied ? 'sent' : 'failed',
            'at': at.toIso8601String(),
          },
        ...mailEntries(attempt.mail, at),
      ]);

  /// بلا أرقام من التقرير: الإشعار يبقى بعد سحب الصلاحية.
  Future<void> _notify(
    ReportRunData run,
    ReportScheduleData schedule,
    ReportRunState state,
    ReportRunError? error,
  ) =>
      db.createNotification(
        userId: schedule.ownerUserId,
        title: tr('تقرير مجدول: {name}', {'name': schedule.name}),
        body: error == null
            ? tr('الملف جاهز في «المجدولة» بمركز التقارير.')
            : '${state.label}: ${error.message}',
        type: switch (state) {
          ReportRunState.succeeded => 'success',
          ReportRunState.partial => 'warning',
          _ => 'error',
        },
        relatedEntityId: run.id,
        relatedEntityType: 'report_run',
      );

  Future<void> _deleteExpired() async {
    for (final run in await db.reportRunsWithExpiredFiles(_now())) {
      await _files.delete(run.filePath!);
      await db.clearReportRunFile(run.id);
    }
  }
}

class _Attempt {
  _Attempt(this.run, this.number)
      : mail = [...mailDeliveriesOf(run.deliveriesJson).values];

  final ReportRunData run;

  /// رقم الحجز: محاولة أقدم لا تكتب نتيجتها فوق أحدث منها.
  final int number;
  ReportScheduleData? schedule;

  /// نتائج البريد، وتبقى حين تفشل محاولة لاحقة قبل الإرسال.
  List<ReportDelivery> mail;
  bool folderCopied = false;
}

class _Outcome {
  const _Outcome(this.state, {this.file})
      : error = null,
        retry = false;

  const _Outcome.failed(this.error, {this.retry = true, this.file})
      : state = ReportRunState.failed;

  const _Outcome._denied()
      : state = ReportRunState.denied,
        error = ReportRunError.permission,
        retry = false,
        file = null;

  static const _Outcome denied = _Outcome._denied();

  final ReportRunState state;
  final ReportRunError? error;
  final bool retry;
  final ReportRunsCompanion? file;
}
