import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/daos/report_schedule_dao.dart';
import '../../../data/database/database.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../delivery/report_mailer.dart';
import '../report_center_service.dart';
import '../user_report_grants.dart';
import 'report_file_store.dart';
import 'report_schedule_plan.dart';

/// جداول المستخدم وملفاتها على الرئيسي والمستقل. مدخل واحد لمسار الشبكة
/// ولواجهة الجهاز نفسه، ولا يرى أحد جدولة غيره.
class ReportScheduleService {
  ReportScheduleService(
    this.db, {
    ReportCenterService? reports,
    ReportFileStore? files,
    DateTime Function()? clock,
    Future<bool> Function()? mailReady,
  })  : _reports = reports ?? ReportCenterService(db),
        _files = files ?? ReportFileStore(),
        _now = clock ?? DateTime.now,
        _mailReady = mailReady ?? _configured;

  final AppDatabase db;
  final ReportCenterService _reports;
  final ReportFileStore _files;
  final DateTime Function() _now;
  final Future<bool> Function() _mailReady;

  static Future<bool> _configured() async =>
      await ReportMailer.standard().accounts.accountForSending() != null;

  static const int _maxNameLength = 80;
  static const int _runsShown = 10;

  /// [onHost] الطلب من الرئيسي نفسه لا من جهاز آخر.
  Future<ReportScheduleBook> load(int userId, {required bool onHost}) async {
    final grants = await UserReportGrants.load(db, userId);
    if (!grants.menu.can(PermissionCodes.reportsSchedule)) throw _denied;
    return ReportScheduleBook(
      canChooseFolder: onHost,
      schedules: [
        for (final row in await db.reportSchedulesOf(userId))
          _schedule(row, await db.recentReportRuns(row.id, _runsShown)),
      ],
    );
  }

  static final ReportRejected _denied = ReportRejected(const [
    ReportIssue(
        ReportIssueCode.permissionDenied, PermissionCodes.reportsSchedule),
  ]);

  Future<void> save(
    int userId,
    ReportScheduleDraft draft, {
    required bool onHost,
  }) async {
    final definition = _reports.registry.report(draft.reportId);
    final access = await _access(userId, definition);
    if (definition == null || !canSchedule(access, definition)) throw _denied;

    final existing = draft.id == null
        ? null
        : await db.ownReportSchedule(userId, draft.id!) ??
            (throw const ReportScheduleRejected(ReportScheduleIssue.notFound));
    final row = ReportSchedulesCompanion(
      name: Value(draft.name.trim()),
      reportKey: Value(draft.reportId),
      configJson: Value(await _config(draft, definition, access)),
      relativePeriod: Value(draft.period.code),
      frequency: Value(draft.recurrence.frequency.name),
      runAtMinute: Value(draft.recurrence.minuteOfDay),
      weekdays: Value(draft.recurrence.frequency == ReportFrequency.weekly
          ? (draft.recurrence.weekdays.toList()..sort()).join(',')
          : null),
      monthDay: Value(draft.recurrence.frequency == ReportFrequency.monthly
          ? draft.recurrence.monthDay
          : null),
      fileFormat: Value(draft.format.name),
      recipientsJson: Value(encodeRecipients(
          userId,
          await _folder(draft, existing, onHost: onHost),
          await _emails(draft, access))),
      isActive: Value(draft.isActive),
      nextRunAt: Value(draft.isActive ? draft.recurrence.after(_now()) : null),
    );
    if (existing == null) {
      await db.insertReportSchedule(row.copyWith(
        ownerUserId: Value(userId),
        globalId: Value(const Uuid().v4()),
        lastModifiedAt: Value(_now()),
        rowVersion: const Value(1),
      ));
    } else {
      await _update(userId, existing, draft.version, row);
    }
    await _audit(userId, 'report_schedule_save', 'حفظ جدولة تقرير', draft.name,
        existing?.id);
  }

  Future<void> delete(int userId, String id, {required int version}) async {
    final existing = await db.ownReportSchedule(userId, id) ??
        (throw const ReportScheduleRejected(ReportScheduleIssue.notFound));
    await _update(
        userId,
        existing,
        version,
        ReportSchedulesCompanion(
          deletedAt: Value(_now()),
          isActive: const Value(false),
          nextRunAt: const Value(null),
        ));
    await _audit(userId, 'report_schedule_delete', 'حذف جدولة تقرير',
        existing.name, existing.id);
  }

  /// والموقوفة والمحذوفة لا تترك محاولة تنتظر.
  Future<void> _update(
    int userId,
    ReportScheduleData existing,
    int version,
    ReportSchedulesCompanion changes,
  ) =>
      db.transaction(() async {
        if (!await db.updateReportSchedule(
            userId, existing.globalId!, version, changes)) {
          throw const ReportScheduleRejected(ReportScheduleIssue.conflict);
        }
        if (changes.isActive.value == false) {
          await db.cancelQueuedReportRuns(existing.id, _now());
        }
      });

  Future<Uint8List> file(int userId, String runId) async {
    final run = await db.ownReportRun(userId, runId);
    final stored = run?.filePath;
    if (run == null || stored == null) {
      throw const ReportScheduleRejected(ReportScheduleIssue.fileGone);
    }
    final definition = _reports.registry.report(run.reportKey);
    final access = await _access(userId, definition);
    if (definition == null ||
        !canSchedule(access, definition) ||
        !ReportRunParams.decode(run.paramsJson).isWithin(access)) {
      throw _denied;
    }
    return await _files.read(stored) ??
        (throw const ReportScheduleRejected(ReportScheduleIssue.fileGone));
  }

  Future<ReportAccess> _access(int userId, ReportDefinition? report) async =>
      report == null
          ? UserReportGrants.denied
          : (await UserReportGrants.load(db, userId)).forReport(report);

  // ── فحص المسوّدة ─────────────────────────────────────────────────────────

  static const _invalid = ReportScheduleRejected(ReportScheduleIssue.invalid);

  /// الطلب كما سيُنفَّذ يمر بفحص المسجّل الآن: جدولة لا تعمل تُرفض عند حفظها لا
  /// عند موعدها.
  Future<String> _config(
    ReportScheduleDraft draft,
    ReportDefinition definition,
    ReportAccess access,
  ) async {
    final name = draft.name.trim();
    if (name.isEmpty ||
        name.length > _maxNameLength ||
        !draft.recurrence.isValid) {
      throw _invalid;
    }
    final source = draft.config;
    final config = ReportViewConfig(
      relativePeriod:
          definition.timing == ReportTiming.period ? draft.period : null,
      filters: source.filters,
      order: source.order,
      hidden: source.hidden,
      pinned: source.pinned,
      groupBy: source.groupBy,
      rows: source.rows,
      sort: source.sort,
    );
    final encoded = config.encode();
    if (encoded.length > ReportViewConfig.maxLength || !config.fits(definition)) {
      throw _invalid;
    }
    _reports.registry.ensureValid(
      planScheduledReport(
        registry: _reports.registry,
        definition: definition,
        access: access,
        config: config,
        period: draft.period,
        due: _now(),
      ).request,
      access: access,
      environment: await ReportCenterService.hostEnvironment(db),
    );
    return encoded;
  }

  /// الإرسال إلى الخارج مشاركة، فيلزمه `reports_share` وحساب بريد مضبوط.
  Future<List<String>> _emails(
    ReportScheduleDraft draft,
    ReportAccess access,
  ) async {
    final emails = {
      for (final e in draft.emails)
        if (e.trim().isNotEmpty) e.trim(),
    }.toList();
    if (emails.length > ReportShare.maxRecipients ||
        !emails.every(ReportMailer.isAddress)) {
      throw _invalid;
    }
    // الإيقاف متاح دائماً: لا يُرسل شيء ما دامت موقوفة، والتشغيل يفحص من جديد.
    if (emails.isEmpty || !draft.isActive) return emails;
    if (!access.can(PermissionCodes.reportsShare)) {
      throw ReportRejected(const [
        ReportIssue(
            ReportIssueCode.permissionDenied, PermissionCodes.reportsShare),
      ]);
    }
    if (!await _mailReady()) {
      throw const ReportScheduleRejected(
          ReportScheduleIssue.mailNotConfigured);
    }
    return emails;
  }

  /// المسار على قرص الرئيسي، فلا يقبله من جهاز آخر إلا كما هو محفوظ.
  Future<String?> _folder(
    ReportScheduleDraft draft,
    ReportScheduleData? existing, {
    required bool onHost,
  }) async {
    final folder = draft.folder?.trim();
    if (folder == null || folder.isEmpty) return null;
    if (existing != null && folder == folderOf(existing)) return folder;
    if (!onHost) {
      throw const ReportScheduleRejected(
          ReportScheduleIssue.folderFromHostOnly);
    }
    if (!p.isAbsolute(folder) || !await Directory(folder).exists()) {
      throw const ReportScheduleRejected(ReportScheduleIssue.folderMissing);
    }
    return folder;
  }

  Future<void> _audit(
    int userId,
    String action,
    String text,
    String name,
    int? scheduleId,
  ) async {
    final user = await db.getUserByIdRaw(userId);
    await db.logActivity(
      userId: userId,
      userName: user?.displayName ?? '#$userId',
      action: action,
      entityType: 'report',
      entityId: scheduleId,
      description: '$text: $name',
    );
  }

  // ── القراءة ──────────────────────────────────────────────────────────────

  static ReportSchedule _schedule(
    ReportScheduleData row,
    List<ReportRunData> runs,
  ) =>
      ReportSchedule(
        id: row.globalId!,
        version: row.rowVersion,
        name: row.name,
        reportId: row.reportKey,
        config: ReportViewConfig.decode(row.configJson),
        period: periodOf(row),
        recurrence: recurrenceOf(row),
        format: ReportFileFormat.values.byName(row.fileFormat),
        isActive: row.isActive,
        folder: folderOf(row),
        emails: emailsOf(row),
        nextRunAt: row.nextRunAt,
        runs: [for (final r in runs) _run(r)],
      );

  static ReportScheduleRun _run(ReportRunData row) => ReportScheduleRun(
        id: row.globalId!,
        dueAt: row.dueAt!,
        state: ReportRunState.values.byName(row.status),
        attempts: row.attempts,
        finishedAt: row.finishedAt,
        rowCount: row.rowCount,
        format: ReportFileFormat.values.asNameMap()[row.fileFormat],
        hasFile: row.filePath != null &&
            const {'succeeded', 'partial'}.contains(row.status),
        error: ReportRunError.values.asNameMap()[row.errorCode],
      );
}

/// جداول مستخدم هذا الجهاز على الرئيسي والمستقل.
class HostReportSchedules implements ReportScheduleStore {
  HostReportSchedules(this.service, this.userId);

  final ReportScheduleService service;
  final int userId;

  @override
  Future<ReportScheduleBook> load() => service.load(userId, onHost: true);

  @override
  Future<void> save(ReportScheduleDraft draft) =>
      service.save(userId, draft, onHost: true);

  @override
  Future<void> delete(String id, {required int version}) =>
      service.delete(userId, id, version: version);

  @override
  Future<List<int>> file(String runId) => service.file(userId, runId);
}
