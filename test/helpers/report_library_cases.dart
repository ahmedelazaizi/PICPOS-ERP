// «ت5 وت8» — المفضلة والعروض المحفوظة، ومسار التفاصيل والرسم والمقارنة، من
// الرئيسي لأجهزته، على المحرّكين.
//
// أسطول: الرئيسي بموجّهه ووسيطه الحقيقيين، وجهازان فرعيان، وهاتف كاشير.
// الفواتير الثماني من الصورة بعملائها، ومعها فاتورة نوفمبر بلا عميل.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/remote/remote_report_center.dart';
import 'package:picpos_erp/data/reporting/remote/report_document_wire.dart';
import 'package:picpos_erp/data/reporting/remote/report_library_wire.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/analysis/report_breakdown.dart';
import 'package:picpos_erp/presentation/reports_center/drill/report_drill.dart';
import 'package:picpos_erp/presentation/reports_center/library/report_library_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/report_session.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';

import 'lan_host_harness.dart';
import 'reporting_sales_fixture.dart';
import 'reports_center_fixture.dart' show FakeOptionSource, MemoryLayoutStore;

const _viewer = [PermissionCodes.reportsView, PermissionCodes.reportsSales];
const _everything = ReportAccess(can: _always);
bool _always(String code) => true;

void reportLibraryCases({
  required Future<LanHost> Function() boot,
  required Future<void> Function() dispose,
}) {
  late LanHost host;
  late AppDatabase db;
  late ReportingFixture f;
  late int main, irbid, zarqa, irbidStore;
  late int cashier, other, zarqaUser, owner, accountant;
  late LanDevice first, second, phone;
  final invoices = <String, int>{};
  var serial = 0;

  Future<void> setRole(int roleId, Iterable<String> codes) async {
    final wanted = codes.toSet();
    await db.setRolePermissions(roleId, [
      for (final p in await db.getAllPermissions())
        if (wanted.contains(p.code)) p.id,
    ]);
  }

  Future<int> newRole(Iterable<String> codes) async {
    final id = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'دور ت5 ${++serial}', isSystemRole: const Value(false)));
    await setRole(id, codes);
    return id;
  }

  Future<int> user(String name, int roleId, List<int> branches) async {
    final id = await db.createUser(
        username: name,
        password: 'Pw-$name-2026',
        displayName: name,
        roleId: roleId);
    await db.setUserBranchAccess(id, branches);
    return id;
  }

  Future<LanDevice> device(String id, {String kind = 'client', String? form}) async {
    final d = LanDevice(host.direct, id);
    final offer = await host.issue(kind: kind, branchId: irbid);
    expect((await d.pair(offer.code, kind: kind, form: form)).status, 200);
    return d;
  }

  Future<ApiResp> post(
    String path,
    Map<String, Object?> body, {
    int? as,
    LanDevice? from,
  }) {
    final d = from ?? first;
    d.session = as == null ? null : ApiSessionToken.mint(as);
    return d.post(path, body);
  }

  ReportTransport transport(int as, [LanDevice? from]) => (path, body) async {
        final r = await post(path, body, as: as, from: from);
        return (r.status, r.json);
      };
  RemoteReportLibrary library(int as, [LanDevice? from]) =>
      RemoteReportLibrary(transport: transport(as, from));

  ReportViewDraft draft(
    String name, {
    String? id,
    int version = 0,
    ReportViewVisibility visibility = ReportViewVisibility.private,
    int? branch,
    bool isDefault = false,
    String report = 'sales_main',
    ReportViewConfig? config,
  }) =>
      ReportViewDraft(
        id: id,
        version: version,
        reportId: report,
        name: name,
        visibility: visibility,
        branchId: branch,
        isDefault: isDefault,
        config: config ??
            const ReportViewConfig(
              relativePeriod: ReportRelativePeriod.thisMonth,
              filters: {
                'payment_method': ['cash'],
              },
              order: ['document', 'branch', 'sales_total'],
              hidden: {'branch'},
              groupBy: 'customer',
              sort: [ReportSort('sales_total', descending: true)],
            ),
      );

  Matcher rejects(ReportLibraryIssue issue) => throwsA(
      isA<ReportLibraryRejected>().having((e) => e.issue, 'issue', issue));
  Matcher refuses(ReportIssueCode code) => throwsA(isA<ReportRejected>()
      .having((e) => e.issues.single.code, 'code', code));

  Future<List<String>> names(int as) async =>
      [for (final v in (await library(as).load()).views) v.name];

  setUpAll(() async {
    EffectiveEdition.debugOverride = 'full';
    host = await boot();
    db = host.db;
    await db.syncAllPermissions();
    f = ReportingFixture(db);
    await f.seed();
    Future<int> branch(String name, String code) => db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: name, code: Value(code)));
    main = await branch('ت8 الرئيسي', 'R8M');
    irbid = await branch('ت8 إربد', 'R8I');
    zarqa = await branch('ت8 الزرقاء', 'R8Z');
    final stores = {
      main: await f.warehouse('ت8 م', main),
      irbid: await f.warehouse('ت8 إ', irbid),
      zarqa: await f.warehouse('ت8 ز', zarqa),
    };
    irbidStore = stores[irbid]!;
    for (final (number, at, day, customer, total, tax) in [
      ('100458', main, 27, 'شركة النور', 1444.5, 94.5),
      ('100457', irbid, 27, 'مؤسسة الخليج', 877.4, 57.4),
      ('100456', main, 26, 'شركة المدار', 2354.0, 154.0),
      ('100455', zarqa, 26, 'أسواق السلام', 567.1, 37.1),
      ('100454', zarqa, 25, 'مركز التوفير', 1048.6, 68.6),
      ('100453', irbid, 25, 'شركة الرائد', 1872.5, 122.5),
      ('100452', main, 24, 'مؤسسة الإتقان', 684.8, 44.8),
      ('100451', irbid, 24, 'أسواق البيان', 422.65, 27.65),
    ]) {
      invoices[number] = await f.invoice(
          number, stores[at]!, DateTime(2026, 12, day, 12),
          total: total,
          tax: tax,
          cost: (total - tax) * 0.6,
          customerId: await f.customer(customer));
    }
    for (final (number, customer) in [('N-1', null), ('N-2', 'عميل نوفمبر')]) {
      invoices[number] = await f.invoice(
          number, stores[irbid]!, DateTime(2026, 11, 10, 12),
          total: 500,
          customerId: customer == null ? null : await f.customer(customer));
    }
    Future<int> account(String purpose) async => (await f.account(purpose)).id;
    await db.accountingDao.createJournalEntry(
      description: 'بيع 100457',
      date: DateTime(2026, 12, 27, 12),
      referenceType: 'sale',
      referenceId: invoices['100457'],
      lines: [
        JournalLine(accountId: await account('cash'), debit: 877.4),
        JournalLine(accountId: await account('sales'), credit: 820),
        JournalLine(accountId: await account('output_vat'), credit: 57.4),
      ],
    );
    final role = await newRole(_viewer);
    cashier = await user('cashier_r8', role, [irbid]);
    other = await user('other_r8', role, [irbid]);
    zarqaUser = await user('zarqa_r8', role, [zarqa]);
    accountant = await user(
        'accountant_r8',
        await newRole([
          ..._viewer,
          PermissionCodes.salesView,
          PermissionCodes.accountingView,
          PermissionCodes.reportsShare,
        ]),
        [irbid]);
    owner = await user(
        'owner_r8',
        (await (db.select(db.roles)
                      ..where((r) => r.name.equals('مدير النظام'))
                      ..limit(1))
                    .getSingleOrNull())
                ?.id ??
            await db.into(db.roles).insert(RolesCompanion.insert(
                name: 'مدير النظام', isSystemRole: const Value(true))),
        const []);
    first = await device(UuidV7.generate());
    second = await device(UuidV7.generate());
    phone = await device('1f1e2d3c4b5a69788796a5b4c3d2e1f8',
        kind: 'pos', form: 'phone');
  });
  // محدِّد المعدّل حقيقي، وطلبات الملف كله من عنوان واحد.
  setUp(ApiRateLimiter.reset);
  tearDownAll(() {
    EffectiveEdition.debugOverride = null;
    return dispose();
  });

  group('المفضلة والأخيرة', () {
    test('لكل مستخدم مفضلته على الجهاز نفسه، وتظهر من جهاز آخر', () async {
      await library(cashier).setFavorite('sales_main', favorite: true);
      await library(cashier).setFavorite('sales_main', favorite: true);
      await library(cashier).markOpened('sales_summary');
      await library(cashier).markOpened('sales_main');

      final mine = await library(cashier, second).load();
      expect(mine.favorites, ['sales_main']);
      expect(mine.recent, ['sales_main', 'sales_summary']);
      expect((await library(cashier, phone).load()).favorites, ['sales_main']);
      final theirs = await library(other).load();
      expect(theirs.favorites, isEmpty);
      expect(theirs.recent, isEmpty);

      await library(cashier, second).setFavorite('sales_main', favorite: false);
      expect((await library(cashier).load()).favorites, isEmpty);
    });

    test('تقرير محجوب لا يُضاف، وما فُقدت صلاحيته يختفي ثم يعود', () async {
      await expectLater(
          library(cashier).setFavorite('purch_main', favorite: true),
          refuses(ReportIssueCode.permissionDenied));
      await expectLater(library(cashier).markOpened('nope'),
          refuses(ReportIssueCode.unknownReport));
      final role = await newRole([..._viewer, PermissionCodes.reportsPurchases]);
      final who = await user('changing_r8', role, [irbid]);
      await library(who).setFavorite('purch_main', favorite: true);
      await setRole(role, _viewer);
      expect((await library(who).load()).favorites, isEmpty);
      await setRole(role, [..._viewer, PermissionCodes.reportsPurchases]);
      expect((await library(who).load()).favorites, ['purch_main']);
    });

    test('بلا جلسة 401، وصيغة خاطئة 400', () async {
      for (final path in [
        ReportLibraryWire.loadPath,
        ReportLibraryWire.favoritePath,
        ReportLibraryWire.savePath,
        ReportLibraryWire.deletePath,
        ReportDocumentWire.path,
      ]) {
        expect((await post(path, const {})).status, 401, reason: path);
      }
      for (final (path, body) in [
        (ReportLibraryWire.favoritePath, {'key': 5, 'favorite': true}),
        (ReportLibraryWire.savePath, {'name': 'x'}),
        (
          ReportLibraryWire.savePath,
          {...ReportLibraryWire.draft(draft('x')), 'config': '{"v":99}'}
        ),
        (ReportDocumentWire.path, {'report': 'sales_main', 'id': '1 OR 1=1'}),
      ]) {
        final r = await post(path, body, as: cashier);
        expect(r.status, 400, reason: '$path $r');
      }
    });
  });

  group('العروض المحفوظة', () {
    test('كاشير بلا settings_edit يحفظ من جهاز فرعي ويراه من آخر', () async {
      expect(await db.getUserPermissionCodes(cashier),
          isNot(contains(PermissionCodes.settingsEdit)));
      final saved = await library(cashier).saveView(draft('  نقدي  '));
      expect((saved.name, saved.version, saved.isMine), ('نقدي', 1, true));

      final seen = (await library(cashier, second).load()).views.single;
      expect(seen.config.encode(), draft('').config.encode());
      expect(seen.id, saved.id);
      await library(cashier).deleteView(saved.id, version: 1);
      expect(await names(cashier), isEmpty);
    });

    test('حفظ أو حذف بإصدار قديم: 409، ولا يضيع التعديل الأول', () async {
      final v1 = await library(cashier).saveView(draft('متنازع'));
      final v2 = await library(cashier, second)
          .saveView(draft('من الثاني', id: v1.id, version: v1.version));
      expect(v2.version, 2);

      final stale = await post(ReportLibraryWire.savePath,
          ReportLibraryWire.draft(draft('من الأول', id: v1.id, version: 1)),
          as: cashier);
      expect(stale.status, 409);
      expect(stale.json['issue'], 'viewConflict');
      await expectLater(library(cashier).deleteView(v1.id, version: 1),
          rejects(ReportLibraryIssue.viewConflict));
      expect(await names(cashier), ['من الثاني']);
      await library(cashier).deleteView(v1.id, version: 2);
    });

    test('عرض خاص لا يصل إليه غيره بأي طلب مزوّر', () async {
      final secret = await library(cashier).saveView(draft('سر الكاشير'));
      for (final who in [other, owner]) {
        final all = await post(
            ReportLibraryWire.loadPath, {'user_id': cashier, 'userId': cashier},
            as: who);
        expect(all.status, 200);
        expect(all.body, isNot(contains('سر الكاشير')));
        expect(all.body, isNot(contains(secret.id)));
        for (final (path, body) in [
          (
            ReportLibraryWire.savePath,
            {
              ...ReportLibraryWire.draft(
                  draft('مسروق', id: secret.id, version: secret.version)),
              'user_id': cashier,
              'owner': 'cashier_r8',
              'mine': true,
            }
          ),
          (
            ReportLibraryWire.deletePath,
            {'id': secret.id, 'version': 1, 'user_id': cashier}
          ),
          (
            ReportLibraryWire.favoritePath,
            {'key': secret.key, 'favorite': true}
          ),
          (ReportLibraryWire.openedPath, {'key': secret.key}),
        ]) {
          final r = await post(path, body, as: who);
          expect(r.status, 404, reason: '$path $r');
          expect(r.body, isNot(contains('سر الكاشير')));
        }
      }
      final kept = (await library(cashier).load()).views.single;
      expect((kept.name, kept.version), ('سر الكاشير', 1));
      await library(cashier).deleteView(secret.id, version: 1);
    });

    test('المشاركة بصلاحيتها وحدها، والفرع لمستخدميه، ولا تعديل لغير المالك',
        () async {
      for (final (visibility, branch) in [
        (ReportViewVisibility.all, null),
        (ReportViewVisibility.branch, irbid),
      ]) {
        final r = await post(
            ReportLibraryWire.savePath,
            ReportLibraryWire.draft(
                draft('مدفوع', visibility: visibility, branch: branch)),
            as: cashier);
        expect((r.status, r.json['issue']), (403, 'shareDenied'));
      }
      final sharing = await library(accountant).load();
      expect(sharing.shareBranches, {irbid: 'ت8 إربد'});
      expect((await library(cashier).load()).canShare, isFalse);
      // فرع خارج نطاقه ولو ملك الصلاحية.
      await expectLater(
          library(accountant).saveView(draft('x',
              visibility: ReportViewVisibility.branch, branch: zarqa)),
          rejects(ReportLibraryIssue.shareDenied));

      final shared = await library(accountant).saveView(draft('مبيعات إربد',
          visibility: ReportViewVisibility.branch,
          branch: irbid,
          isDefault: true));
      final seen = (await library(cashier).load()).views.single;
      expect((seen.isMine, seen.ownerName), (false, 'accountant_r8'));
      expect(seen.isDefault, isFalse, reason: 'الافتراضي لمالكه وحده');
      expect(await names(zarqaUser), isEmpty);
      await library(cashier).setFavorite(seen.key, favorite: true);
      expect((await library(cashier).load()).favorites, [seen.key]);
      await expectLater(
          library(cashier).saveView(draft('y', id: seen.id, version: 1)),
          rejects(ReportLibraryIssue.viewNotFound));
      await expectLater(library(cashier).deleteView(seen.id, version: 1),
          rejects(ReportLibraryIssue.viewNotFound));

      final everyone = await library(accountant).saveView(draft('للجميع',
          id: shared.id,
          version: shared.version,
          visibility: ReportViewVisibility.all));
      expect(await names(zarqaUser), ['للجميع']);
      // سطر تدقيق لكل مشاركة.
      expect(await db.getActivityLogs(action: 'report_view_share'),
          hasLength(2));

      await library(accountant)
          .saveView(draft('للجميع', id: shared.id, version: everyone.version));
      expect(await names(zarqaUser), isEmpty);
      final after = await library(cashier).load();
      expect(after.views, isEmpty);
      expect(after.favorites, isEmpty, reason: 'سُحبت المشاركة');
      await library(accountant).deleteView(shared.id, version: 3);
    });

    test('عرض مشترك لتقرير محجوب لا يظهر لمن لا يفتحه', () async {
      final view = await library(owner).saveView(draft('مشتريات',
          report: 'purch_main',
          visibility: ReportViewVisibility.all,
          config: const ReportViewConfig(
              relativePeriod: ReportRelativePeriod.today)));
      expect(await names(cashier), isEmpty);
      await expectLater(
          library(cashier).saveView(draft('x',
              report: 'purch_main',
              config: const ReportViewConfig(
                  relativePeriod: ReportRelativePeriod.today))),
          refuses(ReportIssueCode.permissionDenied));
      await library(owner).deleteView(view.id, version: 1);
    });

    test('افتراضي واحد لكل تقرير، والاسم لا يتكرر، وفلتر غريب مرفوض',
        () async {
      final a = await library(cashier).saveView(draft('أ', isDefault: true));
      final b = await library(cashier).saveView(draft('ب', isDefault: true));
      final views = (await library(cashier).load()).views;
      expect([for (final v in views) (v.name, v.isDefault, v.version)],
          [('أ', false, 2), ('ب', true, 1)]);
      await expectLater(library(cashier).saveView(draft(' ب ')),
          rejects(ReportLibraryIssue.duplicateName));
      for (final bad in [
        draft('   '),
        draft('ن' * 81),
        draft('ج',
            config: const ReportViewConfig(
                relativePeriod: ReportRelativePeriod.today,
                filters: {
                  'nope': [1],
                })),
        draft('د', config: const ReportViewConfig()),
      ]) {
        await expectLater(library(cashier).saveView(bad),
            rejects(ReportLibraryIssue.invalidView));
      }
      await library(cashier).deleteView(a.id, version: 2);
      await library(cashier).deleteView(b.id, version: 1);
    });
  });

  // ── ت8 ───────────────────────────────────────────────────────────────────

  Future<(ReportsCenterController, ReportSession)> opened(
    int as, {
    DateTime? from,
    DateTime? to,
    String report = 'sales_main',
    String search = '',
    ReportAccess access = _everything,
  }) async {
    final center = ReportsCenterController(
      engine: RemoteReportCenter(transport: transport(as)),
      optionSource: FakeOptionSource(),
      layoutStore: MemoryLayoutStore(),
      access: access,
      environment: ReportEnvironment(
          isLite: false, featureEnabled: (_) => true, eInvoicePlatform: null),
      clock: () => DateTime(2026, 12, 27, 18),
    )..open(report);
    addTearDown(center.dispose);
    final session = center.current!;
    center.setDraft(session.draft.withPeriod(
        from: from ?? DateTime(2026, 12), to: to ?? DateTime(2026, 12, 31)));
    session.search = search;
    await center.run();
    expect(session.status, ReportRunStatus.ready, reason: session.failure);
    return (center, session);
  }

  /// يفتح في آخر مستوى الصف الذي اسمه [label]، ويعيد نتيجة المستوى التالي.
  Future<ReportResult> into(
    ReportsCenterController center,
    ReportSession session,
    ReportResult at,
    String label,
  ) {
    final path = center.drillPathOf(session);
    final level = session.analysis.drill.last;
    final row = at.rows.singleWhere((r) => r[level.dimension] == label);
    center.drillInto(
        session,
        ReportDrillStep(
          dimension: level.dimension,
          recordId: row['${level.dimension}.id'] as int? ?? kNoRecordId,
          label: label,
          amount: row[path.lead.id] as num?,
        ));
    return center.analyse(path.requestOf(session.analysis.drill.last));
  }

  Future<ReportResult> start(
      ReportsCenterController center, ReportSession session) {
    final path = center.drillPathOf(session);
    session.analysis.drill = [path.first];
    return center.analyse(path.requestOf(path.first));
  }

  group('مسار التفاصيل', () {
    test('شركة 9,271.550 ← إربد 3,172.550 ← الخليج 877.400 ← 100457 بأصنافها '
        'وقيودها', () async {
      final (center, session) = await opened(owner);
      final company = await start(center, session);
      expect(company.totals['sales_total'], 9271550);
      expect([for (final r in company.rows) r['sales_total']],
          [4483300, 3172550, 1615700]);

      final branch = await into(center, session, company, 'ت8 إربد');
      expect(branch.totals['sales_total'], 3172550);
      final customer = await into(center, session, branch, 'مؤسسة الخليج');
      expect(customer.totals['sales_total'], 877400);
      expect(customer.rows.single['document'], '100457');
      expect([for (final l in session.analysis.drill) l.dimension],
          ['branch', 'customer', 'document']);
      expect([for (final s in session.analysis.drill.last.steps) s.amount],
          [3172550, 877400]);

      final document = await RemoteReportDocuments(transport: transport(owner))
          .open('sales_main', customer.rows.single['document.id']! as int);
      expect((document.number, document.total, document.tax),
          ('100457', 877400, 57400));
      expect(document.party, 'مؤسسة الخليج');
      expect(document.branch, 'ت8 إربد');
      expect(document.lines.single.total, 877400);
      expect(document.lines.single.quantity, 10);
      expect(document.cost, 492000);
      final entry = document.entries!.single;
      expect([for (final l in entry.lines) (l.debit, l.credit)],
          [(877400, 0), (0, 820000), (0, 57400)]);
      expect(session.applied, session.draft);
      expect(session.page, 1);
    });

    test('فواتير بلا عميل تُفتح وحدها، لا مع بقية الفرع', () async {
      final (center, session) = await opened(cashier,
          from: DateTime(2026, 11), to: DateTime(2026, 11, 30));
      final branch = await into(center, session,
          await start(center, session), 'ت8 إربد');
      expect(branch.totals['sales_total'], 1000000);
      final cash = await into(center, session, branch, 'عميل نقدي');
      expect([for (final r in cash.rows) r['document']], ['N-1']);
      expect(cash.totals['sales_total'], 500000);
    });

    test('المعاينة حسب الصلاحية والفرع، والمحجوب كغير الموجود', () async {
      Future<ReportDocument> open(int as, int id, [String r = 'sales_main']) =>
          RemoteReportDocuments(transport: transport(as)).open(r, id);
      final mine = invoices['100457']!, foreign = invoices['100458']!;

      // يرى التقرير ولا يملك عرض الفواتير.
      await expectLater(
          open(cashier, mine), refuses(ReportIssueCode.permissionDenied));
      final seen = await open(accountant, mine);
      expect(seen.entries, hasLength(1));
      expect(seen.cost, isNull, reason: 'بلا products_cost_view');
      final raw = await post(
          ReportDocumentWire.path, {'report': 'sales_main', 'id': mine},
          as: accountant);
      expect(raw.json.keys, isNot(contains('cost')));

      for (final id in [foreign, 999999]) {
        final r = await post(
            ReportDocumentWire.path,
            {
              'report': 'sales_main',
              'id': id,
              'branch_id': main,
              'user_id': owner,
            },
            as: accountant);
        expect(r.status, 404, reason: '$r');
        expect(r.body, isNot(contains('100458')));
      }
      await expectLater(open(accountant, mine, 'purch_main'),
          refuses(ReportIssueCode.permissionDenied));
      await expectLater(open(owner, mine, 'tb_dummy'),
          refuses(ReportIssueCode.unknownReport));
      expect(
          await db.getActivityLogs(
              action: 'report_document_view', userId: accountant),
          hasLength(2));
      final noLedger = await user(
          'no_ledger_r8',
          await newRole([..._viewer, PermissionCodes.salesView]),
          [irbid]);
      expect((await open(noLedger, mine)).entries, isNull);
    });

    test('المشتريات: المسار بالمورد، والمعاينة بصلاحية المشتريات', () async {
      final supplier = await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'مورد الورق', isSupplier: const Value(true)));
      final id = await db.into(db.purchaseInvoices).insert(
          PurchaseInvoicesCompanion.insert(
              invoiceNumber: 'P-77',
              supplierId: supplier,
              warehouseId: irbidStore,
              invoiceDate: DateTime(2026, 12, 20, 9),
              subtotal: const Value(100),
              tax: const Value(7),
              total: const Value(107)));
      await db.into(db.purchaseInvoiceItems).insert(
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: id,
              productId: f.product,
              quantity: 4,
              unitCost: 25,
              total: 107,
              taxAmount: const Value(7)));

      final (center, session) = await opened(owner, report: 'purch_main');
      final branch = await into(center, session,
          await start(center, session), 'ت8 إربد');
      final papers = await into(center, session, branch, 'مورد الورق');
      expect(papers.rows.single['document'], 'P-77');
      final document = await RemoteReportDocuments(transport: transport(owner))
          .open('purch_main', papers.rows.single['document.id']! as int);
      expect((document.kind, document.party, document.beforeTax, document.total),
          (ReportDocumentKind.purchase, 'مورد الورق', 100000, 107000));
      expect(document.lines.single.unitPrice, 25000);
      expect(document.entries, isEmpty);
      expect(document.cost, isNull);
      final buyer = await user(
          'buyer_r8',
          await newRole([
            PermissionCodes.reportsView,
            PermissionCodes.reportsPurchases,
            PermissionCodes.salesView,
          ]),
          [irbid]);
      await expectLater(
          RemoteReportDocuments(transport: transport(buyer))
              .open('purch_main', id),
          refuses(ReportIssueCode.permissionDenied));
    });

    test('ت15: البحث برقم 100457 يجدها للمخوّل وحده، والمحجوب كغير الموجود',
        () async {
      Future<List<(String, String, int)>> find(int as, String number) async => [
            for (final m in await RemoteReportDocuments(transport: transport(as))
                .find(number))
              (m.reportId, m.number, m.id),
          ];
      final id = invoices['100457']!;
      final mine = ('sales_main', '100457', id);
      expect(await find(owner, '100457'), [mine]);
      expect(await find(accountant, ' ١٠٠٤٥٧ '), [mine]);
      expect(
          (await RemoteReportDocuments(transport: transport(accountant))
                  .open(mine.$1, mine.$3))
              .total,
          877400);

      // يفتح التقارير ولا يملك عرض الفواتير؛ ثم يملكه في فرع آخر.
      expect(await find(cashier, '100457'), isEmpty);
      final elsewhere = await user(
          'zarqa_sales_r8',
          await newRole([..._viewer, PermissionCodes.salesView]),
          [zarqa]);
      expect(await find(elsewhere, '100457'), isEmpty);
      expect(await find(elsewhere, '100455'), hasLength(1));
      final raw = await post(ReportDocumentWire.path,
          {'number': '100457', 'user_id': owner, 'branch_id': irbid},
          as: elsewhere);
      expect(raw.status, 200, reason: '$raw');
      expect(raw.json['matches'], isEmpty);
      expect((await post(ReportDocumentWire.path, {'number': '1'})).status, 401);

      // الرقم التسلسلي بلا بادئته، ولا جزء من رقم أطول، ولا نص يُنفَّذ.
      expect((await find(owner, '1')).map((m) => m.$2), ['N-1']);
      expect(await find(owner, '457'), isEmpty);
      expect(await find(owner, "' OR 1=1 --"), isEmpty);
      expect(await find(owner, '%'), isEmpty);
      expect(await find(owner, '  '), isEmpty);
    });
  });

  group('ت14: المصمم', () {
    ReportViewDraft design(
      String name,
      String source, {
      required List<String> order,
      List<String> rows = const [],
      List<ReportSort> sort = const [],
      Map<String, List<Object>> filters = const {},
      ReportViewVisibility visibility = ReportViewVisibility.private,
    }) =>
        ReportViewDraft(
          reportId: source,
          name: name,
          visibility: visibility,
          config: ReportViewConfig(
            relativePeriod: ReportRelativePeriod.thisMonth,
            order: order,
            rows: rows,
            sort: sort,
            filters: filters,
          ),
        );
    const byBranch = ['branch', 'sales_total', 'sales_count'];
    late int designer;

    setUpAll(() async {
      designer = await user(
          'designer_r14',
          await newRole([
            ..._viewer,
            PermissionCodes.reportsProducts,
            PermissionCodes.reportsDesign,
          ]),
          [irbid]);
    });

    test('بلا reports_design: الحفظ 403 ولا يُكتب شيء', () async {
      final r = await post(
          ReportLibraryWire.savePath,
          ReportLibraryWire.draft(design('ممنوع', 'sales_documents',
              order: byBranch, rows: const ['branch'])),
          as: cashier);
      expect(r.status, 403, reason: '$r');
      expect(await names(cashier), isEmpty);
    });

    test('كمية مع إجمالي الفاتورة: مرفوض عند الحفظ وعند التنفيذ', () async {
      for (final source in ['sales_lines', 'sales_documents']) {
        await expectLater(
            library(owner).saveView(design('خلط', source,
                order: const ['branch', 'sold_quantity', 'sales_total'],
                rows: const ['branch'])),
            throwsA(isA<ReportRejected>()));
        final run = await post(
            '/api/reports/run',
            {
              'report': source,
              'period': {'from': '2026-12-01', 'to': '2026-12-31'},
              'columns': ['branch'],
              'group_by': ['branch'],
              'measures': ['sold_quantity', 'sales_total'],
            },
            as: owner);
        expect(run.status, 422, reason: '$source $run');
        expect(run.body, isNot(contains('"totals"')));
      }
      // المصدر الذي فيه الكمية لا يعرض إجمالي الفاتورة أصلاً.
      final lines = CustomReportChoices.of(
              ReportRegistry.standard,
              _everything,
              ReportEnvironment(
                  isLite: false,
                  featureEnabled: (_) => true,
                  eInvoicePlatform: null))
          .firstWhere((c) => c.source.datasetId == 'sales_lines');
      final ids = [for (final m in lines.measures) m.id];
      expect(ids, contains('sold_quantity'));
      expect(ids, isNot(contains('sales_total')));
    });

    test('التكلفة بلا صلاحيتها مرفوضة في التصميم، ولا نص يصل استعلاماً',
        () async {
      for (final (order, rows, sort) in [
        (['branch', 'gross_profit'], ['branch'], const <ReportSort>[]),
        (byBranch, ['branch'], const [ReportSort('gross_profit')]),
        (["branch; DROP TABLE users", 'sales_total'], <String>[], const []),
        (byBranch, ['1=1) OR (1=1'], const []),
        (<String>[], <String>[], const []),
      ]) {
        final r = await post(
            ReportLibraryWire.savePath,
            ReportLibraryWire.draft(design('مرفوض', 'sales_documents',
                order: order, rows: rows, sort: [...sort])),
            as: designer);
        expect(r.status, inInclusiveRange(400, 422), reason: '$order $rows $r');
      }
      expect(await names(designer), isEmpty);
    });

    test('حفظ ثم فتح من جهاز آخر يعيد الفلاتر والصفوف والمقاييس والفرز',
        () async {
      final saved = await library(designer).saveView(design(
        'مبيعات العملاء',
        'sales_documents',
        order: const ['customer', 'sales_total', 'average_invoice'],
        rows: const ['customer'],
        sort: const [ReportSort('sales_total', descending: true)],
        filters: const {
          'document_kind': ['invoice'],
        },
      ));
      final row = await (db.select(db.reportViews)
            ..where((v) => v.globalId.equals(saved.id)))
          .getSingle();
      expect((row.kind, row.reportKey), ('custom', 'sales_documents'));

      final (center, _) = await opened(designer);
      final shelf = ReportLibraryController(
          store: library(designer, second), center: center);
      addTearDown(shelf.dispose);
      await shelf.load();
      shelf.open(saved.key);
      await pumpEventQueue(times: 200);
      final session = center.current!;
      while (session.isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(session.failure, isNull);
      expect(session.title, 'مبيعات العملاء');
      expect(session.definition.groupBy, ['customer']);
      expect([for (final c in session.visibleColumns) c.id],
          ['customer', 'sales_total', 'average_invoice']);
      expect(session.applied!.values, {
        'document_kind': ['invoice'],
      });
      expect(session.applied!.period, ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 27)));
      // إربد وحدها، مرتبة تنازلياً، وإجماليها كما في التقرير الجاهز.
      expect([for (final r in session.result!.rows) r['sales_total']],
          [1872500, 877400, 422650]);
      expect(session.result!.totals['sales_total'], 3172550);
      expect(center.captureView(relativePeriod: ReportRelativePeriod.thisMonth)
          .rows, ['customer']);
      await library(designer).deleteView(saved.id, version: 1);
    });

    test('المشترك يُفتح لمن يملك مصدره ولا يصمم، ولا يظهر لغيره', () async {
      final shared = await library(owner).saveView(design(
          'للجميع ت14', 'sales_documents',
          order: const ['branch', 'sales_total', 'gross_profit'],
          rows: const ['branch'],
          visibility: ReportViewVisibility.all));
      final stock = await library(owner).saveView(design(
          'مخزون ت14', 'stock_movements',
          order: const ['product', 'quantity_in'],
          rows: const ['product'],
          visibility: ReportViewVisibility.all));
      expect(await names(cashier), ['للجميع ت14']);

      final (center, _) =
          await opened(cashier, access: ReportAccess(can: _viewer.contains));
      center.openCustom(shared.reportId, shared.config);
      await center.run();
      final result = center.current!.result!;
      expect(result.totals['sales_total'], 3172550);
      expect(result.rows.single.keys, isNot(contains('gross_profit')));
      await library(owner).deleteView(shared.id, version: 1);
      await library(owner).deleteView(stock.id, version: 1);
    });

    test('كل مصدر بكل تقسيم يعرضه المصمم: مجموع صفوفه = إجماليه المفصّل',
        () async {
      final center = RemoteReportCenter(transport: transport(owner));
      final environment = ReportEnvironment(
          isLite: false, featureEnabled: (_) => true, eInvoicePlatform: null);
      final sources = CustomReportChoices.of(
          ReportRegistry.standard, _everything, environment);
      expect(sources, hasLength(customReportSources().length));
      for (final source in sources) {
        final base = source.base;
        ReportRequest request(List<String>? rows) => ReportRequest(
              reportId: base.id,
              period: base.timing == ReportTiming.period
                  ? ReportPeriod(DateTime(2026, 11), DateTime(2026, 12, 31))
                  : null,
              asOf: base.timing == ReportTiming.asOf
                  ? DateTime(2026, 12, 31)
                  : null,
              columns: rows ?? base.columns,
              groupBy: rows,
              measures: [for (final m in source.measures) m.id],
              sort: const [],
              allRows: true,
            );
        final detail = await center.run(request(null), access: _everything);
        for (final by in source.dimensions) {
          final grouped =
              await center.run(request([by.id]), access: _everything);
          final where = '${base.id} حسب ${by.id}';
          expect(grouped.totals, detail.totals, reason: where);
          for (final m in source.measures) {
            if (m.aggregation != ReportAggregation.sum) continue;
            final sum = grouped.rows
                .fold<num>(0, (total, r) => total + (r[m.id] as num? ?? 0));
            expect(sum, closeTo(detail.totals[m.id] ?? 0, 1e-6),
                reason: '$where ${m.id}');
          }
          ApiRateLimiter.reset();
        }
      }
    });
  });

  group('الرسم والمقارنة', () {
    test('مجموع الرسم = مجموع الجدول، بالبحث وبلا بحث ولكل حقل', () async {
      for (final search in ['', 'مؤسسة']) {
        final (center, session) = await opened(owner, search: search);
        final source = ReportBreakdowns(center.registry, session);
        final table = session.result!.totals['sales_total'];
        expect(table, search.isEmpty ? 9271550 : 877400 + 684800);
        expect(source.dimensions.length, greaterThan(3));
        for (final by in source.dimensions) {
          final result = await center.analyse(source.request(by));
          final data = source.read(result, by);
          num sum(Iterable<BreakdownItem> items) => items.fold(
              0, (total, i) => total + (i.totals['sales_total'] ?? 0));
          expect(data.totals['sales_total'], table, reason: by.id);
          expect(sum(data.items), table, reason: by.id);
          final top = topOf(data, 'sales_total', 3);
          expect(sum(top.top) + top.othersTotal, table, reason: by.id);
        }
        ApiRateLimiter.reset();
      }
    });

    test('مقارنة الفترة السابقة حسب الفرع، والمرجعي صفر غير قابل', () async {
      final (center, session) = await opened(owner);
      final source = ReportBreakdowns(center.registry, session);
      final by = source.dimension('branch')!;
      final measure = source.measure('sales_total', source.measures)!;
      final before = session.applied!.period!.previous;
      final rows = comparePeriods(
        source.read(await center.analyse(source.request(by)), by),
        source.read(
            await center.analyse(source.request(by, period: before)), by),
        measure,
      );
      expect([
        for (final r in rows)
          (r.label, r.current, r.reference, r.difference, r.change(measure)),
      ], [
        ('ت8 الرئيسي', 4483300, 0, 4483300, 'غير قابلة للاحتساب'),
        ('ت8 إربد', 3172550, 1000000, 2172550, '217.26%'),
        ('ت8 الزرقاء', 1615700, 0, 1615700, 'غير قابلة للاحتساب'),
      ]);
    });
  });
}
