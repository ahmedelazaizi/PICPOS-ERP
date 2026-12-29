// «ت10 وت11» — التصدير من الرئيسي لأجهزته، وتشغيل الجداول، على المحرّكين.
//
// الرئيسي بموجّهه ووسيطه الحقيقيين، وجهاز فرعي. الفواتير الثماني من الصورة:
// 9,271.550 لكل الشركة و3,172.550 لإربد.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/daos/report_schedule_dao.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/reporting/remote/remote_report_center.dart';
import 'package:picpos_erp/data/reporting/remote/report_export_wire.dart';
import 'package:picpos_erp/data/reporting/remote/report_schedule_wire.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/reporting/export/report_csv.dart';
import 'package:picpos_erp/services/reporting/export/report_sheet.dart';
import 'package:picpos_erp/services/reporting/export/report_sheet_builder.dart';
import 'package:picpos_erp/services/reporting/schedule/report_file_store.dart';
import 'package:picpos_erp/services/reporting/schedule/report_schedule_job.dart';
import 'package:picpos_erp/services/reporting/schedule/report_schedule_runner.dart';
import 'package:picpos_erp/services/reporting/schedule/report_schedule_service.dart';

import 'lan_host_harness.dart';
import 'reporting_sales_fixture.dart';

const _exporter = [
  PermissionCodes.reportsView,
  PermissionCodes.reportsSales,
  PermissionCodes.reportsExport,
];
const _scheduler = [..._exporter, PermissionCodes.reportsSchedule];

const _columns = ['document', 'date', 'branch', 'sales_total'];

void reportScheduleCases({
  required Future<LanHost> Function() boot,
  required Future<void> Function() dispose,
  AppDatabase Function()? peer,
}) {
  late LanHost host;
  late AppDatabase db;
  late ReportingFixture f;
  late LanDevice device;
  late int irbid, owner;
  late Directory disk;
  late ReportFileStore files;
  var serial = 0;

  /// ساعة الرئيسي في الاختبار: الأحد 27-12-2026.
  late DateTime now;

  Future<void> setRole(int roleId, Iterable<String> codes) async {
    final wanted = codes.toSet();
    await db.setRolePermissions(roleId, [
      for (final p in await db.getAllPermissions())
        if (wanted.contains(p.code)) p.id,
    ]);
  }

  Future<int> newRole(Iterable<String> codes) async {
    final id = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'دور ت11 ${++serial}', isSystemRole: const Value(false)));
    await setRole(id, codes);
    return id;
  }

  Future<int> user(int roleId, List<int> branches) async {
    final name = 'user_r11_${++serial}';
    // إدراج مباشر: createUser تقارن كلمة المرور بكل مستخدم سابق، ولا دخول هنا.
    final id = await db.into(db.users).insert(UsersCompanion.insert(
        username: name,
        passwordHash: 'x',
        displayName: name,
        roleId: Value(roleId)));
    await db.setUserBranchAccess(id, branches);
    return id;
  }

  ReportTransport transport(int? as) => (path, body) async {
        device.session = as == null ? null : ApiSessionToken.mint(as);
        final r = await device.post(path, body);
        return (r.status, r.json);
      };

  Future<int> status(String path, Map<String, Object?> body, int? as) async =>
      (await transport(as)(path, body)).$1;

  ReportRequest sales({List<String>? measures, int pageSize = 50}) =>
      ReportRequest(
        reportId: 'sales_main',
        period: ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 31)),
        columns: const ['document', 'date', 'branch'],
        measures: measures ?? const ['sales_total'],
        pageSize: pageSize,
      );

  ReportScheduleService service() =>
      ReportScheduleService(db, files: files, clock: () => now);

  /// كاتب سريع: الصيغ نفسها في `report_export_files_test`.
  Future<Uint8List> csv(ReportSheet sheet, ReportFileFormat format) async =>
      encodeReportCsv(sheet);

  ReportScheduleRunner runner({ReportFileWriter? write}) => ReportScheduleRunner(
      db,
      files: files,
      write: write ?? csv,
      clock: () => now);

  ReportScheduleDraft draft({
    String name = 'مبيعات أمس',
    String report = 'sales_main',
    ReportRelativePeriod period = ReportRelativePeriod.yesterday,
    ReportRecurrence recurrence = const ReportRecurrence(
        frequency: ReportFrequency.daily, minuteOfDay: 8 * 60),
    List<String> order = _columns,
    String? folder,
    String? id,
    int version = 0,
    bool isActive = true,
  }) =>
      ReportScheduleDraft(
        id: id,
        version: version,
        name: name,
        reportId: report,
        config: ReportViewConfig(relativePeriod: period, order: order),
        period: period,
        recurrence: recurrence,
        format: ReportFileFormat.csv,
        folder: folder,
        isActive: isActive,
      );

  /// جدولة واحدة لمستخدم جديد، بساعة 26-12 التاسعة صباحاً: أول موعد 27 الثامنة.
  Future<(int user, int role)> scheduled({
    Iterable<String> codes = _scheduler,
    List<int>? branches,
    ReportScheduleDraft? content,
  }) async {
    now = DateTime(2026, 12, 26, 9);
    final role = await newRole(codes);
    final who = await user(role, branches ?? [irbid]);
    await service().save(who, content ?? draft(), onHost: true);
    return (who, role);
  }

  Future<ReportSchedule> only(int who) async =>
      (await service().load(who, onHost: true)).schedules.single;

  Future<List<ReportRunState>> states(int who) async =>
      [for (final r in (await only(who)).runs) r.state];

  Future<List<NotificationData>> notices(int who) =>
      (db.select(db.notifications)..where((n) => n.userId.equals(who))).get();

  Matcher denies(String subject) => throwsA(isA<ReportRejected>()
      .having((e) => e.issues.single.code, 'code',
          ReportIssueCode.permissionDenied)
      .having((e) => e.issues.single.subject, 'subject', subject));
  Matcher rejects(ReportScheduleIssue issue) => throwsA(
      isA<ReportScheduleRejected>().having((e) => e.issue, 'issue', issue));

  setUpAll(() async {
    EffectiveEdition.debugOverride = 'full';
    host = await boot();
    db = host.db;
    disk = Directory.systemTemp.createTempSync('rp10_reports_');
    files = ReportFileStore(
        directory: () async => Directory(p.join(disk.path, 'store')));
    await db.syncAllPermissions();
    f = ReportingFixture(db);
    await f.seed();
    Future<int> branch(String name, String code) => db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: name, code: Value(code)));
    final main = await branch('ت11 الرئيسي', 'R11M');
    irbid = await branch('ت11 إربد', 'R11I');
    final zarqa = await branch('ت11 الزرقاء', 'R11Z');
    final stores = {
      main: await f.warehouse('ت11 م', main),
      irbid: await f.warehouse('ت11 إ', irbid),
      zarqa: await f.warehouse('ت11 ز', zarqa),
    };
    for (final (number, at, day, total, tax) in [
      ('100458', main, 27, 1444.5, 94.5),
      ('100457', irbid, 27, 877.4, 57.4),
      ('100456', main, 26, 2354.0, 154.0),
      ('100455', zarqa, 26, 567.1, 37.1),
      ('100454', zarqa, 25, 1048.6, 68.6),
      ('100453', irbid, 25, 1872.5, 122.5),
      ('100452', main, 24, 684.8, 44.8),
      ('100451', irbid, 24, 422.65, 27.65),
    ]) {
      await f.invoice(number, stores[at]!, DateTime(2026, 12, day, 12),
          total: total, tax: tax, cost: (total - tax) * 0.6);
    }
    owner = await user(
        (await (db.select(db.roles)
                      ..where((r) => r.name.equals('مدير النظام'))
                      ..limit(1))
                    .getSingleOrNull())
                ?.id ??
            await db.into(db.roles).insert(RolesCompanion.insert(
                name: 'مدير النظام', isSystemRole: const Value(true))),
        const []);
    device = LanDevice(host.direct, UuidV7.generate());
    final offer = await host.issue(kind: 'client', branchId: irbid);
    expect((await device.pair(offer.code, kind: 'client')).status, 200);
  });
  setUp(() async {
    ApiRateLimiter.reset();
    // كل اختبار بجداوله: المشغّل ينفّذ ما استحق لكل المستخدمين.
    await db.delete(db.reportRuns).go();
    await db.delete(db.reportSchedules).go();
    now = DateTime(2026, 12, 27, 9);
  });
  tearDownAll(() async {
    EffectiveEdition.debugOverride = null;
    await dispose();
    disk.deleteSync(recursive: true);
  });

  group('التصدير من الرئيسي', () {
    test('كل الصفوف لا صفحتها، بنطاق المستخدم، وسطر تدقيق', () async {
      final who = await user(await newRole(_exporter), [irbid]);
      final data = await RemoteReportExports(transport: transport(who))
          .load(sales(pageSize: 1), use: ReportUse.export);

      expect(data.result.rows, hasLength(3));
      expect(data.result.totals['sales_total'], 3172550);
      expect(data.branches, ['ت11 إربد']);
      final log = (await db.getActivityLogs(
              limit: 10, action: 'report_export', userId: who))
          .single;
      expect(jsonDecode(log.newValue!), containsPair('rows', 3));

      final all = await RemoteReportExports(transport: transport(owner))
          .load(sales(), use: ReportUse.export);
      expect(all.result.totals['sales_total'], 9271550);
      expect(all.branches, isNull);
    });

    test('بلا reports_export: التصدير 403، والطباعة متاحة وتُسجَّل', () async {
      final who = await user(
          await newRole(
              [PermissionCodes.reportsView, PermissionCodes.reportsSales]),
          [irbid]);
      final source = RemoteReportExports(transport: transport(who));
      await expectLater(source.load(sales(), use: ReportUse.export),
          denies(PermissionCodes.reportsExport));
      expect(
          await status(ReportExportWire.path,
              ReportExportWire.request(sales(), ReportUse.export, null), who),
          403);
      expect(
          await db.getActivityLogs(
              limit: 10, action: 'report_denied', userId: who),
          hasLength(2));

      final printed = await source.load(sales(), use: ReportUse.print);
      expect(printed.result.totals['sales_total'], 3172550);
      expect(
          await db.getActivityLogs(
              limit: 10, action: 'report_print', userId: who),
          hasLength(1));
    });

    test('التكلفة بلا صلاحيتها لا تصل إلى الملف', () async {
      final who = await user(await newRole(_exporter), [irbid]);
      final source = RemoteReportExports(transport: transport(who));
      await expectLater(
          source.load(sales(measures: ['sales_total', 'gross_profit']),
              use: ReportUse.export),
          denies('gross_profit'));
      final (_, body) = await transport(who)(
          ReportExportWire.path,
          {
            'report': 'sales_by_branch',
            'period': {'from': '2026-12-01', 'to': '2026-12-31'},
            'use': 'export',
          });
      expect(jsonEncode(body), isNot(contains('gross_profit')));
      expect(jsonEncode(body), isNot(contains('sales_cost')));
    });

    test('صفوف محددة: صلاحية وتدقيق بعددها، وبلا نقل كل الصفوف', () async {
      final who = await user(await newRole(_exporter), [irbid]);
      final data = await RemoteReportExports(transport: transport(who))
          .load(sales(), use: ReportUse.export, selectedRows: 2);
      expect(data.result.rows, hasLength(1));
      final log = (await db.getActivityLogs(
              limit: 10, action: 'report_export', userId: who))
          .single;
      expect(jsonDecode(log.newValue!),
          allOf(containsPair('rows', 2), containsPair('selected_only', true)));
    });

    test('بلا جلسة 401، واستعمال غير معروف 400', () async {
      final body = ReportExportWire.request(sales(), ReportUse.export, null);
      expect(await status(ReportExportWire.path, body, null), 401);
      for (final bad in [
        {...body, 'use': 'schedule'},
        {...body, 'selected': 0},
        {...body, 'selected': 'x'},
      ]) {
        expect(await status(ReportExportWire.path, bad, owner), 400);
      }
    });

    test('ملف الجهاز الفرعي هو ملف الرئيسي', () async {
      final request = sales();
      final remote = await RemoteReportExports(transport: transport(owner))
          .load(request, use: ReportUse.export);
      final sheet = buildReportSheet(
          data: remote, request: request, order: _columns);
      final lines = const LineSplitter()
          .convert(utf8.decode(encodeReportCsv(sheet)));
      expect(lines, hasLength(9));
      expect(lines.join('\n'), contains('100457,2026-12-27'));
      expect(lines.join('\n'), contains(',877.400'));
      expect(sheet.totals.last, 9271550);
    });
  });

  group('حفظ الجدولة', () {
    test('بلا reports_schedule: 403 لكل مسار، ومعها تعمل من جهاز فرعي',
        () async {
      final role = await newRole(_exporter);
      final who = await user(role, [irbid]);
      final body = ReportScheduleWire.draft(draft());
      for (final (path, sent) in [
        (ReportScheduleWire.loadPath, <String, Object?>{}),
        (ReportScheduleWire.savePath, body),
      ]) {
        expect(await status(path, sent, who), 403, reason: path);
        expect(await status(path, sent, null), 401, reason: path);
      }
      expect(await db.select(db.reportSchedules).get(), isEmpty);

      await setRole(role, _scheduler);
      final store = RemoteReportSchedules(transport: transport(who));
      await store.save(draft());
      final saved = (await store.load()).schedules.single;
      expect(saved.name, 'مبيعات أمس');
      expect(saved.period, ReportRelativePeriod.yesterday);
      expect(saved.recurrence.minuteOfDay, 480);
      expect(saved.nextRunAt, isNotNull);
      expect(saved.config.order, _columns);
      expect((await store.load()).canChooseFolder, isFalse);
    });

    test('بلا reports_export لا جدولة: التشغيل يكتب ملفاً', () async {
      final who = await user(
          await newRole([
            PermissionCodes.reportsView,
            PermissionCodes.reportsSales,
            PermissionCodes.reportsSchedule,
          ]),
          [irbid]);
      await expectLater(service().save(who, draft(), onHost: true),
          denies(PermissionCodes.reportsSchedule));
    });

    test('جدولة غيره: لا ترى ولا تُعدَّل ولا تُحذف ولا يُفتح ملفها', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 9);
      await runner().tick();
      final mine = await only(who);
      final store = RemoteReportSchedules(transport: transport(owner));
      expect((await store.load()).schedules, isEmpty);
      await expectLater(
          store.save(draft(id: mine.id, version: mine.version)),
          rejects(ReportScheduleIssue.notFound));
      await expectLater(store.delete(mine.id, version: mine.version),
          rejects(ReportScheduleIssue.notFound));
      await expectLater(store.file(mine.runs.single.id),
          rejects(ReportScheduleIssue.fileGone));
      expect((await only(who)).version, mine.version);
    });

    test('إصدار قديم 409، والمحذوفة تختفي', () async {
      final (who, _) = await scheduled();
      final first = await only(who);
      await service().save(
          who, draft(id: first.id, version: first.version, name: 'معدَّلة'),
          onHost: true);
      final body = {'id': first.id, 'version': first.version};
      expect(await status(ReportScheduleWire.deletePath, body, who), 409);
      final latest = await only(who);
      expect(latest.name, 'معدَّلة');
      await service().delete(who, latest.id, version: latest.version);
      expect((await service().load(who, onHost: true)).schedules, isEmpty);
    });

    test('مسوّدة لا تعمل تُرفض عند الحفظ', () async {
      final who = await user(await newRole(_scheduler), [irbid]);
      for (final bad in [
        draft(name: '  '),
        draft(
            recurrence: const ReportRecurrence(
                frequency: ReportFrequency.weekly, minuteOfDay: 480)),
        draft(
            recurrence: const ReportRecurrence(
                frequency: ReportFrequency.daily, minuteOfDay: 1440)),
      ]) {
        await expectLater(service().save(who, bad, onHost: true),
            rejects(ReportScheduleIssue.invalid));
      }
      await expectLater(
          service().save(who, draft(report: 'purch_main'), onHost: true),
          throwsA(isA<ReportRejected>()));
    });

    test('المجلد من الرئيسي وحده وبمجلد قائم، ويبقى عند تعديل من جهاز آخر',
        () async {
      final who = await user(await newRole(_scheduler), [irbid]);
      final folder = Directory(p.join(disk.path, 'share'))..createSync();
      final store = RemoteReportSchedules(transport: transport(who));
      await expectLater(store.save(draft(folder: folder.path)),
          rejects(ReportScheduleIssue.folderFromHostOnly));
      for (final bad in ['relative', p.join(disk.path, 'missing')]) {
        await expectLater(
            service().save(who, draft(folder: bad), onHost: true),
            rejects(ReportScheduleIssue.folderMissing));
      }
      await service().save(who, draft(folder: folder.path), onHost: true);
      final saved = await only(who);
      await store.save(draft(
          id: saved.id,
          version: saved.version,
          name: 'باسم آخر',
          folder: folder.path));
      expect((await only(who)).folder, folder.path);
    });
  });

  group('التشغيل', () {
    test('قبل موعدها لا شيء، وبعده ملف بفترة «أمس» وإشعار واحد', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 7, 59);
      await runner().tick();
      expect((await only(who)).runs, isEmpty);

      now = DateTime(2026, 12, 28, 8, 0);
      await db.delete(db.reportRuns).go();
      await (db.update(db.reportSchedules)).write(ReportSchedulesCompanion(
          nextRunAt: Value(DateTime(2026, 12, 28, 8))));
      await runner().tick();
      await runner().tick();
      final s = await only(who);
      expect(s.runs, hasLength(1));
      final run = s.runs.single;
      expect(run.state, ReportRunState.succeeded);
      expect((run.attempts, run.rowCount, run.hasFile), (1, 1, true));
      expect(s.nextRunAt, DateTime(2026, 12, 29, 8));
      // «أمس» من موعد 28 هو 27، ولإربد فيه فاتورة واحدة.
      final text = utf8.decode(await service().file(who, run.id));
      expect(text, contains('100457,2026-12-27,ت11 إربد,877.400'));
      expect(text, isNot(contains('100458')));
      final notice = (await notices(who)).single;
      expect(notice.title, contains('مبيعات أمس'));
      expect(notice.body, isNot(contains('877')));
    });

    test('مشغّلان متزامنان: تشغيل واحد وملف واحد وإشعار واحد', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      var written = 0;
      Future<Uint8List> slow(ReportSheet s, ReportFileFormat format) async {
        written++;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return encodeReportCsv(s);
      }

      await Future.wait([
        for (var i = 0; i < 4; i++) runner(write: slow).tick(),
      ]);
      expect(written, 1);
      expect(await states(who), [ReportRunState.succeeded]);
      expect((await only(who)).runs.single.attempts, 1);
      expect(await notices(who), hasLength(1));
    });

    test('عمليتان باتصالين مستقلين: كل موعد مرة واحدة', skip: peer == null,
        () async {
      final other = peer!();
      addTearDown(other.close);
      await other.customSelect('SELECT 1').get();
      final (who, _) = await scheduled();
      var written = 0;
      Future<Uint8List> slow(ReportSheet s, ReportFileFormat format) async {
        written++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return encodeReportCsv(s);
      }

      for (var day = 27; day <= 31; day++) {
        now = DateTime(2026, 12, day, 8);
        await Future.wait([
          for (final connection in [db, other, db, other])
            ReportScheduleRunner(connection,
                    files: files, write: slow, clock: () => now)
                .tick(),
        ]);
      }
      expect(written, 5);
      final runs = (await only(who)).runs;
      expect([for (final r in runs) (r.dueAt.day, r.state, r.attempts)], [
        for (var day = 31; day >= 27; day--)
          (day, ReportRunState.succeeded, 1),
      ]);
      expect(await notices(who), hasLength(5));
    });

    test('حجز متزامن للتشغيل نفسه: واحد ينجح', () async {
      await scheduled();
      now = DateTime(2026, 12, 27, 8);
      final schedule = (await db.dueReportSchedules(now)).single;
      await db.enqueueReportRuns(
        schedule,
        [
          ReportRunsCompanion.insert(
            globalId: Value(UuidV7.generate()),
            scheduleId: Value(schedule.id),
            reportKey: schedule.reportKey,
            dueAt: Value(now),
            userId: schedule.ownerUserId,
          ),
        ],
        next: DateTime(2026, 12, 28, 8),
      );
      final run = (await db.pendingReportRuns(now)).single;
      final won = await Future.wait([
        for (var i = 0; i < 5; i++)
          db.claimReportRun(run,
              now: now, leaseUntil: now.add(const Duration(minutes: 10))),
      ]);
      expect(won.where((w) => w), hasLength(1));

      // انتهى حجز الأولى فأخذته ثانية وما زالت تعمل: الأولى لا تكتب فوقها.
      final later = now.add(const Duration(minutes: 11));
      final stale = (await db.pendingReportRuns(later)).single;
      final until = later.add(const Duration(minutes: 10));
      expect(await db.claimReportRun(stale, now: later, leaseUntil: until),
          isTrue);
      const done = ReportRunsCompanion(status: Value('succeeded'));
      expect(await db.settleReportRun(run.id, 1, done), isFalse);
      expect(await db.renewReportRun(run.id, 1, until), isFalse);
      expect(await db.settleReportRun(run.id, 2, done), isTrue);
    });

    test('فشل ثم نجاح: محاولتان، والثانية بعد مهلتها لا قبلها', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      Future<Uint8List> broken(ReportSheet s, ReportFileFormat format) =>
          throw StateError('قرص ممتلئ');
      await runner(write: broken).tick();
      expect(await states(who), [ReportRunState.queued]);
      expect(await notices(who), isEmpty);

      now = now.add(const Duration(minutes: 14));
      await runner().tick();
      expect(await states(who), [ReportRunState.queued]);
      now = now.add(const Duration(minutes: 1));
      await runner().tick();
      final run = (await only(who)).runs.single;
      expect((run.state, run.attempts), (ReportRunState.succeeded, 2));
      expect(run.error, isNull);
    });

    test('ثلاثة إخفاقات: failed، ولا رابعة، وإشعار واحد', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      var tries = 0;
      Future<Uint8List> broken(ReportSheet s, ReportFileFormat format) {
        tries++;
        throw StateError('قرص ممتلئ');
      }

      for (var i = 0; i < 5; i++) {
        await runner(write: broken).tick();
        now = now.add(const Duration(minutes: 15));
      }
      final run = (await only(who)).runs.single;
      expect((run.state, run.attempts, tries), (ReportRunState.failed, 3, 3));
      expect(run.error, ReportRunError.generation);
      expect(run.hasFile, isFalse);
      expect(await notices(who), hasLength(1));
    });

    test('انقطاع أثناء التنفيذ: يُستعاد بعد انتهاء حجزه لا قبله', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      final schedule = (await db.dueReportSchedules(now)).single;
      await db.enqueueReportRuns(
          schedule,
          [
            ReportRunsCompanion.insert(
              globalId: Value(UuidV7.generate()),
              scheduleId: Value(schedule.id),
              reportKey: schedule.reportKey,
              dueAt: Value(now),
              userId: who,
            ),
          ],
          next: DateTime(2026, 12, 28, 8));
      final run = (await db.pendingReportRuns(now)).single;
      // العملية الأولى حجزت ثم أُغلقت قبل أن تكتب نتيجة.
      await db.claimReportRun(run,
          now: now, leaseUntil: now.add(ReportScheduleRunner.lease));

      now = now.add(const Duration(minutes: 9));
      await runner().tick();
      expect(await states(who), [ReportRunState.running]);
      now = now.add(const Duration(minutes: 2));
      await runner().tick();
      final after = (await only(who)).runs.single;
      expect((after.state, after.attempts), (ReportRunState.succeeded, 2));
      // الأولى تعود متأخرة: نتيجتها لا تُكتب فوق نتيجة الثانية.
      expect(
          await db.settleReportRun(run.id, 1,
              const ReportRunsCompanion(status: Value('failed'))),
          isFalse);
      expect(await states(who), [ReportRunState.succeeded]);
      expect(await notices(who), hasLength(1));
    });

    test('إغلاق 3 أيام: آخر موعد يُنفَّذ، واثنان missed', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 29, 10);
      await runner().tick();
      final s = await only(who);
      expect([
        for (final r in s.runs) (r.dueAt.day, r.state)
      ], [
        (29, ReportRunState.succeeded),
        (28, ReportRunState.missed),
        (27, ReportRunState.missed),
      ]);
      expect(s.nextRunAt, DateTime(2026, 12, 30, 8));
      expect(await notices(who), hasLength(1));
    });

    test('سحب الصلاحية: denied بلا ملف، والملف السابق لا يُفتح', () async {
      final (who, role) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      final first = (await only(who)).runs.single;
      expect(await service().file(who, first.id), isNotEmpty);

      await setRole(role, [
        PermissionCodes.reportsView,
        PermissionCodes.reportsExport,
        PermissionCodes.reportsSchedule,
      ]);
      now = DateTime(2026, 12, 28, 8);
      var written = 0;
      await runner(write: (s, format) async {
        written++;
        return encodeReportCsv(s);
      }).tick();
      final latest = (await only(who)).runs.first;
      expect((latest.state, latest.hasFile, written),
          (ReportRunState.denied, false, 0));
      await expectLater(service().file(who, first.id),
          denies(PermissionCodes.reportsSchedule));
      expect(
          await status(ReportScheduleWire.filePath, {'run': first.id}, who),
          403);

      await setRole(role, _scheduler);
      expect(await service().file(who, first.id), isNotEmpty);
    });

    test('سحب صلاحية التكلفة: عمودها يسقط، والملف القديم الذي فيه يُحجب',
        () async {
      final (who, role) = await scheduled(
        codes: [..._scheduler, PermissionCodes.productsCostView],
        content: draft(
            report: 'sales_by_branch',
            period: ReportRelativePeriod.thisMonth,
            order: ['branch', 'sales_total', 'gross_profit']),
      );
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      final costly = (await only(who)).runs.single;
      final head = ReportRegistry.standard.measure('gross_profit')!.label();
      expect(utf8.decode(await service().file(who, costly.id)), contains(head));

      await setRole(role, _scheduler);
      await expectLater(service().file(who, costly.id),
          denies(PermissionCodes.reportsSchedule));
      now = DateTime(2026, 12, 28, 8);
      await runner().tick();
      final cheap = (await only(who)).runs.first;
      expect(cheap.state, ReportRunState.succeeded);
      expect(utf8.decode(await service().file(who, cheap.id)),
          isNot(contains(head)));
    });

    test('حساب موقوف: denied', () async {
      final (who, _) = await scheduled();
      await (db.update(db.users)..where((u) => u.id.equals(who)))
          .write(const UsersCompanion(isActive: Value(false)));
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      expect(await states(who), [ReportRunState.denied]);
    });

    test('الموقوفة والمحذوفة لا تُنفَّذ، ومحاولتها المنتظرة تُلغى', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      await runner(write: (_, _) => throw StateError('x')).tick();
      final s = await only(who);
      await service().save(
          who, draft(id: s.id, version: s.version, isActive: false),
          onHost: true);
      now = DateTime(2026, 12, 29, 8);
      await runner().tick();
      expect(await states(who), [ReportRunState.cancelled]);
      expect((await only(who)).nextRunAt, isNull);
    });

    test('نسخة المجلد: اسم واحد لكل موعد، ومجلد مفقود يُعاد ثم partial',
        () async {
      final folder = Directory(p.join(disk.path, 'out'))..createSync();
      final (who, _) = await scheduled(content: draft(folder: folder.path));
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      final copy = folder.listSync().single;
      expect(p.basename(copy.path), endsWith('.csv'));

      folder.deleteSync(recursive: true);
      now = DateTime(2026, 12, 28, 8);
      for (var i = 0; i < 4; i++) {
        await runner().tick();
        now = now.add(const Duration(minutes: 15));
      }
      final run = (await only(who)).runs.first;
      expect((run.state, run.attempts, run.error),
          (ReportRunState.partial, 3, ReportRunError.folder));
      expect(run.hasFile, isTrue);
      expect(await service().file(who, run.id), isNotEmpty);
    });

    test('ملف تجاوز 30 يوماً يُحذف ويبقى سطره', () async {
      final (who, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      final run = (await only(who)).runs.single;
      final s = await only(who);
      await service().save(
          who, draft(id: s.id, version: s.version, isActive: false),
          onHost: true);
      now = DateTime(2027, 1, 27, 8);
      await runner().tick();
      expect((await only(who)).runs.single.hasFile, isFalse);
      expect(await files.read('${run.id}.csv'), isNull);
      await expectLater(service().file(who, run.id),
          rejects(ReportScheduleIssue.fileGone));
    });

    test('عطل في جدولة لا يوقف غيرها', () async {
      final (bad, _) = await scheduled();
      await (db.update(db.reportSchedules)
            ..where((s) => s.ownerUserId.equals(bad)))
          .write(const ReportSchedulesCompanion(frequency: Value('hourly')));
      final (good, _) = await scheduled();
      now = DateTime(2026, 12, 27, 8);
      await runner().tick();
      expect(await states(good), [ReportRunState.succeeded]);
    });

    test('الجهاز الفرعي لا يبدأ المهمة أصلاً', () async {
      final before = SyncInterceptor.instance;
      SyncInterceptor.instance = _ClientDevice();
      addTearDown(() => SyncInterceptor.instance = before);
      ReportScheduleJob.start(db, interval: const Duration(milliseconds: 1));
      expect(ReportScheduleJob.isScheduled, isFalse);
      SyncInterceptor.instance = before;
      ReportScheduleJob.start(db);
      expect(ReportScheduleJob.isScheduled, isTrue);
      ReportScheduleJob.stop();
      expect(ReportScheduleJob.isScheduled, isFalse);
    });
  });
}

class _ClientDevice implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
