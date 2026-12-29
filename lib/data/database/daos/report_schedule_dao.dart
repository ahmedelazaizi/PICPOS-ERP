import 'package:drift/drift.dart';

import '../../../domain/reporting/report_schedule.dart';
import '../database.dart';

/// جداول التقارير وتشغيلاتها، على قاعدة الرئيسي وحدها.
///
/// قد تعمل عمليتان على القاعدة نفسها (نسختان من البرنامج، أو إعادة تشغيل قبل
/// انتهاء السابقة): لا قرار هنا مبني على قراءة سابقة وحدها، بل كل انتقال جملة
/// تعديل مشروطة بالحالة التي قُرئت، والعملية الثانية تعدّل صفر صفوف.
extension ReportScheduleDao on AppDatabase {
  // ── الجداول ──────────────────────────────────────────────────────────────

  Expression<bool> _ownSchedule($ReportSchedulesTable s, int userId) =>
      s.ownerUserId.equals(userId) & s.deletedAt.isNull();

  Future<List<ReportScheduleData>> reportSchedulesOf(int userId) =>
      (select(reportSchedules)
            ..where((s) => _ownSchedule(s, userId) & s.globalId.isNotNull())
            ..orderBy([(s) => OrderingTerm.asc(s.name), (s) => OrderingTerm.asc(s.id)]))
          .get();

  Future<ReportScheduleData?> ownReportSchedule(int userId, String globalId) =>
      (select(reportSchedules)
            ..where((s) => _ownSchedule(s, userId) & s.globalId.equals(globalId)))
          .getSingleOrNull();

  Future<ReportScheduleData?> reportScheduleById(int id) =>
      (select(reportSchedules)..where((s) => s.id.equals(id)))
          .getSingleOrNull();

  Future<void> insertReportSchedule(ReportSchedulesCompanion row) =>
      into(reportSchedules).insert(row);

  /// `false` حين تغيّرت الجدولة بعد [version] أو لم تكن للمستخدم.
  Future<bool> updateReportSchedule(
    int userId,
    String globalId,
    int version,
    ReportSchedulesCompanion changes,
  ) async {
    final changed = await (update(reportSchedules)
          ..where((s) =>
              _ownSchedule(s, userId) &
              s.globalId.equals(globalId) &
              s.rowVersion.equals(version)))
        .write(changes.copyWith(
      rowVersion: Value(version + 1),
      lastModifiedAt: Value(DateTime.now()),
    ));
    return changed == 1;
  }

  Future<List<ReportScheduleData>> dueReportSchedules(DateTime now) =>
      (select(reportSchedules)
            ..where((s) =>
                s.isActive.equals(true) &
                s.deletedAt.isNull() &
                s.nextRunAt.isSmallerOrEqualValue(now))
            ..orderBy([(s) => OrderingTerm.asc(s.nextRunAt)]))
          .get();

  /// يضيف [runs] وينقل الجدولة إلى موعدها [next]. موعد سجّلته عملية أخرى يُترك
  /// كما هو: الفهرس الفريد على (الجدولة، الموعد) هو الحكم.
  Future<void> enqueueReportRuns(
    ReportScheduleData schedule,
    List<ReportRunsCompanion> runs, {
    required DateTime next,
  }) =>
      transaction(() async {
        for (final run in runs) {
          await into(reportRuns).insert(run,
              onConflict: DoNothing(
                  target: [reportRuns.scheduleId, reportRuns.dueAt]));
        }
        // تعديل المستخدم بين القراءة وهنا يحسب موعده بنفسه، فلا يُكتب فوقه.
        await (update(reportSchedules)
              ..where((s) =>
                  s.id.equals(schedule.id) &
                  s.nextRunAt.equalsNullable(schedule.nextRunAt)))
            .write(ReportSchedulesCompanion(nextRunAt: Value(next)));
      });

  // ── التشغيلات ────────────────────────────────────────────────────────────

  /// ما حان دوره، وما انقطع تنفيذه: عقده انتهى ولم تنته حالته.
  Future<List<ReportRunData>> pendingReportRuns(DateTime now) =>
      (select(reportRuns)
            ..where((r) =>
                r.scheduleId.isNotNull() &
                (r.status.equals(ReportRunState.queued.name) &
                        (r.nextRetryAt.isNull() |
                            r.nextRetryAt.isSmallerOrEqualValue(now)) |
                    _isAbandoned(r, now)))
            ..orderBy([(r) => OrderingTerm.asc(r.dueAt), (r) => OrderingTerm.asc(r.id)]))
          .get();

  Expression<bool> _isAbandoned($ReportRunsTable r, DateTime now) =>
      r.status.equals(ReportRunState.running.name) &
      (r.leaseUntil.isNull() | r.leaseUntil.isSmallerThanValue(now));

  /// يحجز [run] لهذه العملية حتى [leaseUntil]. `false` = سبقتها أخرى.
  ///
  /// عدد المحاولات بعد الحجز هو رقم الحجز في [renewReportRun]
  /// و[settleReportRun].
  Future<bool> claimReportRun(
    ReportRunData run, {
    required DateTime now,
    required DateTime leaseUntil,
  }) async {
    final changed = await (update(reportRuns)
          ..where((r) =>
              r.id.equals(run.id) &
              r.attempts.equals(run.attempts) &
              (r.status.equals(ReportRunState.queued.name) |
                  _isAbandoned(r, now))))
        .write(ReportRunsCompanion(
      status: Value(ReportRunState.running.name),
      attempts: Value(run.attempts + 1),
      startedAt: Value(now),
      leaseUntil: Value(leaseUntil),
      nextRetryAt: const Value(null),
    ));
    return changed == 1;
  }

  Expression<bool> _holds($ReportRunsTable r, int id, int attempt) =>
      r.id.equals(id) &
      r.status.equals(ReportRunState.running.name) &
      r.attempts.equals(attempt);

  Future<bool> renewReportRun(int id, int attempt, DateTime leaseUntil) async =>
      await (update(reportRuns)..where((r) => _holds(r, id, attempt)))
          .write(ReportRunsCompanion(leaseUntil: Value(leaseUntil))) ==
      1;

  /// نتائج المستلمين أولاً بأول، كي لا تُعاد رسالة وصلت إن انقطع البرنامج.
  /// `false` = انتهى حجز المحاولة، فيتوقف الإرسال.
  Future<bool> saveReportRunDeliveries(
    int id,
    int attempt,
    String deliveriesJson,
  ) async =>
      await (update(reportRuns)..where((r) => _holds(r, id, attempt)))
          .write(ReportRunsCompanion(
              deliveriesJson: Value(deliveriesJson))) ==
      1;

  /// ينهي المحاولة [attempt]. `false` = انتهى حجزها وأخذت التشغيل عملية أخرى.
  Future<bool> settleReportRun(
    int id,
    int attempt,
    ReportRunsCompanion outcome,
  ) async =>
      await (update(reportRuns)..where((r) => _holds(r, id, attempt)))
          .write(outcome.copyWith(leaseUntil: const Value(null))) ==
      1;

  Future<void> cancelQueuedReportRuns(int scheduleId, DateTime now) =>
      (update(reportRuns)
            ..where((r) =>
                r.scheduleId.equals(scheduleId) &
                r.status.equals(ReportRunState.queued.name)))
          .write(ReportRunsCompanion(
        status: Value(ReportRunState.cancelled.name),
        finishedAt: Value(now),
        nextRetryAt: const Value(null),
      ));

  Future<List<ReportRunData>> recentReportRuns(int scheduleId, int limit) =>
      (select(reportRuns)
            ..where((r) => r.scheduleId.equals(scheduleId))
            ..orderBy([(r) => OrderingTerm.desc(r.dueAt), (r) => OrderingTerm.desc(r.id)])
            ..limit(limit))
          .get();

  Future<ReportRunData?> ownReportRun(int userId, String globalId) =>
      (select(reportRuns)
            ..where((r) => r.userId.equals(userId) & r.globalId.equals(globalId)))
          .getSingleOrNull();

  Future<List<ReportRunData>> reportRunsWithExpiredFiles(DateTime now) =>
      (select(reportRuns)
            ..where((r) =>
                r.filePath.isNotNull() &
                r.fileExpiresAt.isSmallerThanValue(now)))
          .get();

  Future<void> clearReportRunFile(int id) =>
      (update(reportRuns)..where((r) => r.id.equals(id)))
          .write(const ReportRunsCompanion(filePath: Value(null)));
}
