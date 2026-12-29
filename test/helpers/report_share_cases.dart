// «ت12-ب» — مشاركة التقارير بالبريد وواتساب على المحرّكين، بخادم SMTP محلي.
//
// الرئيسي بموجّهه ووسيطه الحقيقيين، وجهاز فرعي. الفواتير الثماني من الصورة:
// 9,271.550 لكل الشركة.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/remote/remote_report_center.dart';
import 'package:picpos_erp/data/reporting/remote/report_schedule_wire.dart';
import 'package:picpos_erp/data/reporting/remote/report_share_wire.dart';
import 'package:picpos_erp/domain/reporting/report_share.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/mail/mime_message.dart';
import 'package:picpos_erp/services/mail/smtp_account_store.dart';
import 'package:picpos_erp/services/mail/smtp_client.dart';
import 'package:picpos_erp/services/reporting/delivery/report_mailer.dart';
import 'package:picpos_erp/services/reporting/delivery/report_share_service.dart';
import 'package:picpos_erp/services/reporting/delivery/report_share_text.dart';
import 'package:picpos_erp/services/reporting/export/report_csv.dart';
import 'package:picpos_erp/services/reporting/export/report_export_service.dart';
import 'package:picpos_erp/services/reporting/export/report_sheet.dart';
import 'package:picpos_erp/services/reporting/report_center_service.dart';
import 'package:picpos_erp/services/reporting/schedule/report_file_store.dart';
import 'package:picpos_erp/services/reporting/schedule/report_schedule_runner.dart';
import 'package:picpos_erp/services/reporting/schedule/report_schedule_service.dart';
import 'package:picpos_erp/services/secret_store.dart';

import 'fake_smtp_server.dart';
import 'lan_host_harness.dart';
import 'reporting_sales_fixture.dart';

const _password = 'سر-1234';
const _exporter = [
  PermissionCodes.reportsView,
  PermissionCodes.reportsSales,
  PermissionCodes.reportsExport,
];
const _sharer = [
  ..._exporter,
  PermissionCodes.reportsShare,
  PermissionCodes.reportsSchedule,
];

void reportShareCases({
  required Future<LanHost> Function() boot,
  required Future<void> Function() dispose,
}) {
  late LanHost host;
  late AppDatabase db;
  late LanDevice device;
  late FakeSmtpServer server;
  late MemorySecretStore secrets;
  late Directory disk;
  late ReportFileStore files;
  late int irbid;
  late DateTime now;
  var serial = 0;

  Future<int> user(Iterable<String> codes) async {
    final wanted = codes.toSet();
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'دور ت12 ${++serial}', isSystemRole: const Value(false)));
    await db.setRolePermissions(role, [
      for (final p in await db.getAllPermissions())
        if (wanted.contains(p.code)) p.id,
    ]);
    final name = 'user_r12_${++serial}';
    final id = await db.into(db.users).insert(UsersCompanion.insert(
        username: name,
        passwordHash: 'x',
        displayName: name,
        roleId: Value(role)));
    await db.setUserBranchAccess(id, [irbid]);
    return id;
  }

  ReportTransport transport(int? as) => (path, body) async {
        device.session = as == null ? null : ApiSessionToken.mint(as);
        final r = await device.post(path, body);
        return (r.status, r.json);
      };

  ReportRequest sales() => ReportRequest(
        reportId: 'sales_main',
        period: ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 31)),
        columns: const ['document', 'date', 'branch'],
        measures: const ['sales_total'],
      );

  ReportShare share(List<String> to) => ReportShare(
      request: sales(), recipients: to, format: ReportFileFormat.csv);

  Future<Uint8List> csv(ReportSheet sheet, ReportFileFormat format) async =>
      encodeReportCsv(sheet);

  ReportScheduleRunner runner() => ReportScheduleRunner(db,
      files: files, write: csv, clock: () => now);

  ReportScheduleDraft draft(List<String> emails) => ReportScheduleDraft(
        name: 'مبيعات أمس',
        reportId: 'sales_main',
        config: const ReportViewConfig(
            relativePeriod: ReportRelativePeriod.yesterday),
        period: ReportRelativePeriod.yesterday,
        recurrence: const ReportRecurrence(
            frequency: ReportFrequency.daily, minuteOfDay: 8 * 60),
        format: ReportFileFormat.csv,
        emails: emails,
      );

  /// جدولة حان موعدها لمستخدم جديد.
  Future<int> due(List<String> emails) async {
    final who = await user(_sharer);
    now = DateTime(2026, 12, 27, 7);
    await ReportScheduleService(db, files: files, clock: () => now)
        .save(who, draft(emails), onHost: true);
    now = DateTime(2026, 12, 27, 9);
    return who;
  }

  Future<ReportRunData> onlyRun() async =>
      (await db.select(db.reportRuns).get()).single;

  Map<String, String> statuses(ReportRunData run) => {
        for (final d in jsonDecode(run.deliveriesJson!) as List<Object?>)
          if (d case {'channel': 'email', 'address': final String a})
            a: (d as Map)['status'] as String,
      };

  Future<List<String?>> auditOf(int who, String action) async => [
        for (final log in await db.getActivityLogs(
            limit: 50, action: action, userId: who))
          log.description,
      ];

  Future<void> saveAccount({String password = _password}) =>
      SmtpAccountStore(secrets).save(
        SmtpAccountSettings(
          host: 'localhost',
          port: server.port,
          security: SmtpSecurity.implicitTls,
          username: 'shop@example.com',
          from: MailAddress('shop@example.com', name: 'متجر النور'),
        ),
        password: password,
      );

  setUpAll(() async {
    EffectiveEdition.debugOverride = 'full';
    host = await boot();
    db = host.db;
    disk = Directory.systemTemp.createTempSync('rp12_share_');
    files = ReportFileStore(
        directory: () async => Directory(p.join(disk.path, 'store')));
    await db.syncAllPermissions();
    final f = ReportingFixture(db);
    await f.seed();
    Future<int> branch(String name, String code) => db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: name, code: Value(code)));
    final main = await branch('ت12 الرئيسي', 'R12M');
    irbid = await branch('ت12 إربد', 'R12I');
    final zarqa = await branch('ت12 الزرقاء', 'R12Z');
    final stores = {
      main: await f.warehouse('ت12 م', main),
      irbid: await f.warehouse('ت12 إ', irbid),
      zarqa: await f.warehouse('ت12 ز', zarqa),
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
    device = LanDevice(host.direct, UuidV7.generate());
    final offer = await host.issue(kind: 'client', branchId: irbid);
    expect((await device.pair(offer.code, kind: 'client')).status, 200);
  });

  setUp(() async {
    ApiRateLimiter.reset();
    await db.delete(db.reportRuns).go();
    await db.delete(db.reportSchedules).go();
    server = await FakeSmtpServer.start(implicitTls: true);
    secrets = MemorySecretStore();
    await saveAccount();
    ReportMailer.debugStandard = ReportMailer(
      accounts: SmtpAccountStore(secrets),
      client: SmtpClient(
        timeout: const Duration(seconds: 10),
        deliveryTimeout: const Duration(seconds: 10),
        trust: server.clientTrust,
      ),
    );
  });
  tearDown(() async {
    ReportMailer.debugStandard = null;
    await server.close();
  });
  tearDownAll(() async {
    EffectiveEdition.debugOverride = null;
    await dispose();
    disk.deleteSync(recursive: true);
  });

  test('فرعي يرسل عبر الرئيسي، وكلمة المرور لا تغادر مخزنه', () async {
    final who = await user(_sharer);
    final remote = RemoteReportShares(transport: transport(who));
    expect(await remote.emailReady(), isTrue);

    final outcome = await remote.email(share(['a@example.com']));

    expect(outcome.deliveries.single.status, ReportDeliveryStatus.sent);
    final mail = latin1.decode(server.messages.single);
    expect(mail, contains('To: <a@example.com>'));
    expect(mail, contains("filename*=UTF-8''"));
    expect(await auditOf(who, 'report_share'),
        [contains('a@example.com')]);
    for (final row in await db.select(db.settings).get()) {
      expect('${row.key} ${row.value}', isNot(contains(_password)));
      expect(row.key, isNot('mail_smtp_account'));
    }
    device.session = ApiSessionToken.mint(who);
    final settings = await device.get('/api/settings');
    expect(jsonEncode(settings.json), isNot(contains(_password)));
    for (final log in await db.getActivityLogs(limit: 100)) {
      expect('${log.description} ${log.newValue}',
          isNot(contains(_password)));
    }
  });

  test('مستلم مرفوض: لكلٍّ نتيجته وسطر تدقيقه، ولا يرى غيره', () async {
    final who = await user(_sharer);
    server.recipientCodes = {'no@example.com': 550};

    final outcome = await RemoteReportShares(transport: transport(who))
        .email(share(['a@example.com', 'no@example.com']));

    expect({for (final d in outcome.deliveries) d.address: d.status}, {
      'a@example.com': ReportDeliveryStatus.sent,
      'no@example.com': ReportDeliveryStatus.rejected,
    });
    expect(server.messages, hasLength(1));
    expect(latin1.decode(server.messages.single),
        isNot(contains('no@example.com')));
    expect(await auditOf(who, 'report_share'), hasLength(2));
  });

  test('بلا reports_share: 403 على المسارات الثلاثة ولا اتصال', () async {
    final who = await user(_exporter);
    Future<int> status(String path, Map<String, Object?> body) async =>
        (await transport(who)(path, body)).$1;

    expect(await status(ReportShareWire.statusPath, const {}), 403);
    expect(
        await status(ReportShareWire.emailPath,
            ReportShareWire.share(share(['a@example.com']))),
        403);
    expect(
        await status(ReportShareWire.whatsappPath, {
          'request': const {'report': 'sales_main'},
          'phone': '962790000000',
        }),
        403);
    expect(server.connections, 0);
    expect(await auditOf(who, 'report_share'), isEmpty);
  });

  test('عنوان فيه سطر ترويسة مرفوض قبل الاتصال', () async {
    final who = await user(_sharer);
    await expectLater(
        RemoteReportShares(transport: transport(who))
            .email(share(['a@example.com\r\nBcc: x@example.com'])),
        throwsA(isA<ReportShareRejected>().having(
            (e) => e.issue, 'issue', ReportShareIssue.invalidRecipient)));
    expect(server.connections, 0);
  });

  test('واتساب: سطر تدقيق، ونص الملخص بمجموع 9,271.550', () async {
    final who = await user(_sharer);
    final request = sales();
    await RemoteReportShares(transport: transport(who))
        .recordWhatsapp(request, '962790000000');
    expect(await auditOf(who, 'report_share'),
        [contains('962790000000')]);

    final data = await ReportExportService(ReportCenterService(db))
        .load(request, use: ReportUse.export, userId: 1);
    final text = reportShareSummary(
      registry: ReportRegistry.standard,
      definition: ReportRegistry.standard.report('sales_main')!,
      request: request,
      data: data,
    );
    expect(text, contains('9,271.550'));
  });

  test('535 في المشاركة: محاولة واحدة وتنبيه المدير', () async {
    final who = await user(_sharer);
    server.loginCode = 535;

    final outcome = await ReportShareService(ReportCenterService(db),
            write: csv, retryDelay: Duration.zero)
        .email(who, share(['a@example.com', 'b@example.com']));

    expect(outcome.issue, ReportShareIssue.accountRejected);
    expect(server.connections, 1);
    final alerts = await (db.select(db.notifications)
          ..where((n) => n.relatedEntityType.equals('mail_account')))
        .get();
    expect(alerts, isNotEmpty);
  });

  test('الجدولة: مستلمان أحدهما مرفوض ← partial', () async {
    server.recipientCodes = {'no@example.com': 550};
    await due(['a@example.com', 'no@example.com']);

    await runner().tick();

    final run = await onlyRun();
    expect(run.status, 'partial');
    expect(run.errorCode, 'mail');
    expect(statuses(run),
        {'a@example.com': 'sent', 'no@example.com': 'rejected'});
  });

  test('الجدولة: 451 ثم نجاح ← محاولتان، ولا يتكرر على من وصله', () async {
    server.recipientCodes = {'later@example.com': 451};
    await due(['a@example.com', 'later@example.com']);

    await runner().tick();
    var run = await onlyRun();
    expect((run.status, run.attempts), ('queued', 1));
    expect(server.messages, hasLength(1));

    server.recipientCodes = {};
    now = now.add(const Duration(minutes: 16));
    await runner().tick();

    run = await onlyRun();
    expect((run.status, run.attempts), ('succeeded', 2));
    expect(statuses(run),
        {'a@example.com': 'sent', 'later@example.com': 'sent'});
    expect(server.messages, hasLength(2));
    expect(latin1.decode(server.messages.last),
        contains('To: <later@example.com>'));
  });

  test('الجدولة: 535 ← محاولة واحدة وتنبيه، ولا إعادة', () async {
    server.loginCode = 535;
    await due(['a@example.com', 'b@example.com']);

    await runner().tick();
    now = now.add(const Duration(hours: 1));
    await runner().tick();

    final run = await onlyRun();
    expect((run.status, run.attempts, run.errorCode),
        ('partial', 1, 'mailAccount'));
    expect(server.connections, 1);
    expect(run.filePath, isNotNull);
  });

  test('الجدولة: قطع بعد المحتوى ← unknown وصفر إعادة', () async {
    server.dropAfterContent = true;
    await due(['a@example.com']);

    await runner().tick();
    now = now.add(const Duration(hours: 1));
    await runner().tick();

    final run = await onlyRun();
    expect((run.status, run.attempts), ('partial', 1));
    expect(statuses(run), {'a@example.com': 'unknown'});
    expect(server.messages, hasLength(1));
  });

  test('الجدولة: انقطاع البرنامج أثناء الإرسال لا يعيد من سُجل مجهولاً',
      () async {
    await due(['a@example.com', 'b@example.com']);
    await runner().tick();
    server.messages.clear();
    final run = await onlyRun();
    // كما تتركه عملية قُتلت بعد بدء رسالة الأول.
    await (db.update(db.reportRuns)..where((r) => r.id.equals(run.id))).write(
        ReportRunsCompanion(
            status: const Value('running'),
            leaseUntil: Value(now),
            deliveriesJson: Value(jsonEncode([
              {
                'channel': 'email',
                'address': 'a@example.com',
                'status': 'unknown'
              },
            ]))));
    now = now.add(const Duration(minutes: 11));

    await runner().tick();

    expect(statuses(await onlyRun()),
        {'a@example.com': 'unknown', 'b@example.com': 'sent'});
    expect(server.messages, hasLength(1));
  });

  test('جدولة ببريد: تحتاج reports_share وحساباً، وتعود عبر الشبكة', () async {
    final without = await user([..._exporter, PermissionCodes.reportsSchedule]);
    final service = ReportScheduleService(db, files: files);
    await expectLater(
        service.save(without, draft(['a@example.com']), onHost: true),
        throwsA(isA<ReportRejected>()));

    final who = await user(_sharer);
    final remote = RemoteReportSchedules(transport: transport(who));
    await remote.save(draft(['a@example.com']));
    expect((await remote.load()).schedules.single.emails, ['a@example.com']);

    await SmtpAccountStore(secrets).delete();
    await expectLater(
        remote.save(draft(['a@example.com'])),
        throwsA(isA<ReportScheduleRejected>().having((e) => e.issue, 'issue',
            ReportScheduleIssue.mailNotConfigured)));
  });
}
