// «ت4» — التقارير من الرئيسي لأجهزته، على المحرّكين.
//
// أسطول: الرئيسي بموجّهه ووسيطه الحقيقيين، وجهاز فرعي، وهاتف كاشير، وجهاز
// مخزن، وجهاز مزوّر. الفروع: الرئيسي 4,483.300 وإربد 3,172.550 والزرقاء
// 1,615.700.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/remote/remote_report_center.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/reporting/report_center_service.dart';
import 'package:picpos_erp/services/reporting/user_report_grants.dart';

import 'lan_host_harness.dart';
import 'reporting_sales_fixture.dart';

const _run = '/api/reports/run';
const _options = '/api/reports/options';
const _december = {'from': '2026-12-01', 'to': '2026-12-31'};
const _viewer = [
  PermissionCodes.reportsView,
  PermissionCodes.reportsSales,
  PermissionCodes.reportsProducts,
];

bool _always(String code) => true;

/// ما تدّعيه واجهة الجهاز؛ الرئيسي لا يقرؤه.
const _claimsAll = ReportAccess(can: _always);

void reportCenterServerCases({
  required Future<LanHost> Function() boot,
  required Future<void> Function() dispose,
}) {
  late LanHost host;
  late AppDatabase db;
  late ReportingFixture f;
  late int main, irbid, zarqa, mainWh, irbidWh, zarqaWh;
  late int role, viewer, owner;
  late LanDevice branchDevice;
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
        name: 'دور ت4 ${++serial}', isSystemRole: const Value(false)));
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

  Future<LanDevice> device(
    String id, {
    String kind = 'client',
    String? form,
  }) async {
    final d = LanDevice(host.direct, id);
    final offer = await host.issue(
        kind: kind,
        branchId: irbid,
        fingerprint: kind == 'warehouse' ? 'AA:BB' : null);
    final paired = await d.pair(offer.code, kind: kind, form: form);
    expect(paired.status, 200, reason: '$paired');
    return d;
  }

  Future<ApiResp> post(
    String path,
    Map<String, Object?> body, {
    int? as,
    LanDevice? from,
  }) {
    final d = from ?? branchDevice;
    d.session = as == null ? null : ApiSessionToken.mint(as);
    return d.post(path, body);
  }

  Map<String, Object?> sales([Map<String, Object?> extra = const {}]) =>
      {'report': 'sales_main', 'period': _december, ...extra};

  Object? codeOf(ApiResp r) =>
      ((r.json['issues'] as List?)?.single as Map?)?['code'];

  Future<List<ActivityLog>> audit(String action, int userId) =>
      db.getActivityLogs(limit: 1000, action: action, userId: userId);

  RemoteReportCenter remote(int as) => RemoteReportCenter(
        transport: (path, body) async {
          final r = await post(path, body, as: as);
          return (r.status, r.json);
        },
      );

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
    main = await branch('ت4 الرئيسي', 'R4M');
    irbid = await branch('ت4 إربد', 'R4I');
    zarqa = await branch('ت4 الزرقاء', 'R4Z');
    mainWh = await f.warehouse('ت4 م', main);
    irbidWh = await f.warehouse('ت4 إ', irbid);
    zarqaWh = await f.warehouse('ت4 ز', zarqa);
    for (final (number, warehouse, total, tax) in [
      ('100458', mainWh, 1444.5, 94.5),
      ('100451', mainWh, 1605.0, 105.0),
      ('100452', mainWh, 1433.8, 93.8),
      ('100457', irbidWh, 877.4, 57.4),
      ('100453', irbidWh, 1225.15, 80.15),
      ('100454', irbidWh, 1070.0, 70.0),
      ('100455', zarqaWh, 963.0, 63.0),
      ('100456', zarqaWh, 652.7, 42.7),
    ]) {
      await f.invoice(number, warehouse, DateTime(2026, 12, 10, 12),
          total: total, tax: tax, cost: (total - tax) * 0.6);
    }
    role = await newRole(_viewer);
    viewer = await user('irbid_viewer', role, [irbid]);
    final admin = await (db.select(db.roles)
          ..where((r) => r.name.equals('مدير النظام'))
          ..limit(1))
        .getSingleOrNull();
    owner = await user(
        'owner_r4',
        admin?.id ??
            await db.into(db.roles).insert(RolesCompanion.insert(
                name: 'مدير النظام', isSystemRole: const Value(true))),
        const []);
    branchDevice = await device(UuidV7.generate());
  });
  // محدِّد المعدّل حقيقي، وطلبات الملف كله من عنوان واحد.
  setUp(ApiRateLimiter.reset);
  tearDownAll(() {
    EffectiveEdition.debugOverride = null;
    return dispose();
  });

  group('نطاق الفرع', () {
    test('مستخدم إربد يرى 3,172.550 ولو طلب كل الفروع', () async {
      final r = await post(_run, sales(), as: viewer);

      expect(r.status, 200, reason: '$r');
      expect((r.json['kpis'] as Map)['sales_total'], 3172550);
      expect(r.json['row_count'], 3);
      final all = await post(_run, sales(), as: owner);
      expect((all.json['kpis'] as Map)['sales_total'], 9271550);
    });

    test('طلب فرع آخر بعينه مرفوض ولا يعيد رقماً', () async {
      for (final wanted in <Object>[
        main,
        [irbid, main],
      ]) {
        final r = await post(
            _run,
            sales({
              'filters': {'branch': wanted},
            }),
            as: viewer);
        expect(r.status, 403);
        expect(codeOf(r), 'branchOutOfScope');
        expect(r.body, isNot(contains('sales_total')));
      }
    });

    test('مستخدم بلا فروع لا يرى صفاً', () async {
      final lost = await user('no_branch', role, const []);
      final r = await post(_run, sales(), as: lost);
      expect((r.status, r.json['row_count']), (200, 0));
      expect((r.json['kpis'] as Map)['sales_total'], 0);
    });

    test('المطابقات الثلاث مرفوضة لنطاق محدود، ومتاحة لكل الشركة', () async {
      final everything = await newRole(
          [for (final p in PermissionCodes.masterList) p['code']!]);
      final limited =
          await user('all_codes_irbid', everything, [irbid, zarqa]);
      for (final (id, period) in [
        ('inv_gl_reconciliation', false),
        ('cust_reconciliation', false),
        ('tx_vat_recon', true),
      ]) {
        final body = {'report': id, if (period) 'period': _december};
        final refused = await post(_run, body, as: limited);
        expect(refused.status, 403, reason: '$id $refused');
        expect(codeOf(refused), 'branchOutOfScope');
        expect(refused.body, isNot(contains('amount')));
        final whole = await post(_run, body, as: owner);
        expect(whole.status, 200, reason: '$id $whole');
      }
    });

    test('منح الفروع: الفرع الممنوع لا يدخل، وتكلفة فرع لا تفتح تكلفة آخر',
        () async {
      final two = await user('two_branches', role, [irbid, zarqa]);
      Future<void> grant(int branch, String code, String effect) =>
          db.into(db.userBranchPermissions).insert(
              UserBranchPermissionsCompanion.insert(
                  userId: two,
                  branchId: Value(branch),
                  permissionCode: code,
                  effect: Value(effect),
                  createdAt: Value(DateTime.now()),
                  globalId: Value(UuidV7.generate())));
      final body = {'report': 'sales_by_branch', 'period': _december};

      await grant(irbid, PermissionCodes.productsCostView, 'allow');
      final both = await post(_run, body, as: two);
      expect((both.json['totals'] as Map)['sales_total'], 3172550 + 1615700);
      expect(both.body, isNot(contains('gross_profit')));

      await grant(zarqa, PermissionCodes.reportsSales, 'deny');
      final one = await post(_run, body, as: two);
      expect((one.json['totals'] as Map)['sales_total'], 3172550);
      expect((one.json['totals'] as Map)['gross_profit'], isNotNull);
      final asked = await post(
          _run,
          {
            ...body,
            'filters': {'branch': zarqa},
          },
          as: two);
      expect(asked.status, 403);
    });
  });

  group('الصلاحيات من قاعدة الرئيسي', () {
    test('بلا products_cost_view: لا حقل تكلفة ولا ربح في الرد', () async {
      final body = {
        'report': 'sales_by_branch',
        'period': _december,
        'subtotal_by': ['branch'],
      };
      final r = await post(_run, body, as: viewer);
      expect(r.status, 200, reason: '$r');
      for (final key in ['gross_profit', 'gross_margin', 'sales_cost']) {
        expect(r.body, isNot(contains(key)));
      }
      final asked = await post(
          _run,
          {
            ...body,
            'measures': ['gross_profit'],
          },
          as: viewer);
      expect((asked.status, codeOf(asked)), (403, 'permissionDenied'));
      final sorted = await post(
          _run,
          {
            ...body,
            'sort': [
              {'id': 'gross_profit', 'desc': true},
            ],
          },
          as: viewer);
      expect(sorted.status, 422);
      expect((await post(_run, body, as: owner)).body, contains('gross_profit'));
    });

    test('تغيير خلية في المصفوفة يسري على الطلب التالي بالجلسة نفسها',
        () async {
      final changing = await newRole(_viewer);
      final who = await user('changing', changing, [irbid]);
      final token = ApiSessionToken.mint(who);
      Future<int> status() async {
        branchDevice.session = token;
        return (await branchDevice.post(_run, sales())).status;
      }

      expect(await status(), 200);
      await setRole(changing, [PermissionCodes.reportsView]);
      expect(await status(), 403);
      await setRole(changing, [PermissionCodes.reportsSales]);
      expect(await status(), 403, reason: 'reports_view لازم');
      await setRole(changing, _viewer);
      expect(await status(), 200);
    });

    test('إطفاء «المشتريات» يغلق تقاريرها ويبقي المبيعات', () async {
      final buying =
          await newRole([..._viewer, PermissionCodes.reportsPurchases]);
      final who = await user('buyer', buying, [irbid]);
      final purchases = {'report': 'purch_main', 'period': _december};
      expect((await post(_run, purchases, as: who)).status, 200);

      await setRole(buying, _viewer);

      expect((await post(_run, purchases, as: who)).status, 403);
      expect((await post(_run, sales(), as: who)).status, 200);
      final access = (await UserReportGrants.load(db, who)).menu;
      final shown = {
        for (final d in ReportRegistry.standard.definitions)
          if (access.canOpen(d)) d.id,
      };
      expect(shown, contains('sales_main'));
      expect(shown, isNot(contains('purch_main')));
      expect(shown, isNot(contains('purchases_by_supplier')));
    });

    test('المنح المشروط يطلب موافقة، والحساب الموقوف 401', () async {
      final waiting = await newRole(_viewer);
      final who = await user('waiting', waiting, [irbid]);
      await db.customStatement(
        "UPDATE role_permissions SET grant_mode = 'conditional' "
        'WHERE role_id = ? AND permission_id = '
        '(SELECT id FROM permissions WHERE code = ?)',
        [waiting, PermissionCodes.reportsSales],
      );
      final r = await post(_run, sales(), as: who);
      expect((r.status, r.code), (403, 'approval_required'));
      expect(r.json['permission'], PermissionCodes.reportsSales);

      await db.setUserLocked(who, true);
      expect((await post(_run, sales(), as: who)).status, 401);
    });

    test('«لايت»: تقرير خارج الإصدار غير متاح ولو لمدير النظام', () async {
      EffectiveEdition.debugOverride = 'lite';
      addTearDown(() => EffectiveEdition.debugOverride = 'full');
      final r =
          await post(_run, {'report': 'cust_reconciliation'}, as: owner);
      expect((r.status, codeOf(r)), (404, 'unavailableReport'));
      expect((await post(_run, sales(), as: owner)).status, 200);
    });

    test('ت15: ما يخفيه «لايت» من القائمة يرفضه الخادم كله، ولا يُنفَّذ منه شيء',
        () async {
      EffectiveEdition.debugOverride = 'lite';
      addTearDown(() => EffectiveEdition.debugOverride = 'full');
      final environment = await ReportCenterService.hostEnvironment(db);
      final registry = ReportRegistry.standard;
      final hidden = [
        for (final d in registry.definitions)
          if (!environment.allows(d)) d.id,
      ];
      // الخمسة من القسم 2-و وما حلّ محلها.
      expect(
          hidden,
          containsAll([
            for (final legacy in [
              'an_financial', 'tx_vat_recon', 'inv_gl_reconciliation', //
              'cust_reconciliation', 'tx_einvoice',
            ])
              for (final d in registry.resolveLegacy(legacy)) d.id,
          ]));
      final before = (await audit('report_view', owner)).length;
      for (final id in hidden) {
        final r = await post(_run, {'report': id, 'period': _december},
            as: owner);
        expect((r.status, codeOf(r)), (404, 'unavailableReport'), reason: id);
      }
      expect(await audit('report_view', owner), hasLength(before));
    });

    test('سطر تدقيق لكل تنفيذ ولكل رفض', () async {
      final who = await user('audited', role, [irbid]);
      await post(_run, sales(), as: who);
      final second =
          await post(_run, sales({'page': 2, 'page_size': 2}), as: who);
      await post(_run, {'report': 'purch_main', 'period': _december}, as: who);

      final views = await audit('report_view', who);
      expect(views, hasLength(2));
      final details = [for (final v in views) jsonDecode(v.newValue!) as Map];
      expect(details.map((d) => d['execution_id']),
          contains(second.json['execution_id']));
      expect(details.every((d) => '${d['branches']}' == '[$irbid]'), isTrue);
      expect(views.first.userName, 'audited');
      expect(views.first.deviceInfo, isNotNull);
      final denied = await audit('report_denied', who);
      expect(denied.single.newValue, contains('purch_main'));
    });
  });

  group('الجهاز المزوّر', () {
    test('بلا جلسة أو بجلسة مزوّرة: 401', () async {
      expect((await post(_run, sales())).status, 401);
      expect((await post(_options, {'filter': 'branch'})).status, 401);
      final parts = ApiSessionToken.mint(viewer).split('.');
      final others = ApiSessionToken.mint(owner).split('.');
      expect(parts.length, greaterThan(1));
      for (final token in [
        'x',
        '${parts.join('.')}x',
        // هوية المدير بتوقيع جلسة المستخدم.
        [...others.take(others.length - 1), parts.last].join('.'),
      ]) {
        final r = await host.direct(
            'POST',
            _run,
            {
              ...branchDevice.headers(withSession: false),
              'x-session-token': token,
              'x-user-id': '$owner',
            },
            jsonEncode(sales()));
        expect(r.status, 401, reason: token);
      }
    });

    test('جهاز غير مقترن لا يصل ولو حمل رمز جهاز آخر وجلسة صحيحة', () async {
      final stranger = LanDevice(host.direct, UuidV7.generate())
        ..deviceToken = branchDevice.deviceToken;
      final r = await post(_run, sales(), as: owner, from: stranger);
      expect(r.status, anyOf(401, 403));
      expect(r.body, isNot(contains('sales_total')));
    });

    test('ما يدّعيه الجسم والترويسات من هوية ونطاق وصلاحية يُهمل', () async {
      branchDevice.session = ApiSessionToken.mint(viewer);
      final r = await host.direct(
          'POST',
          '$_run?branch_id=$main&user_id=$owner',
          {
            ...branchDevice.headers(),
            'x-user-id': '$owner',
            'x-branch-id': '$main',
          },
          jsonEncode(sales({
            'userId': owner,
            'user_id': owner,
            'allowed_branch_ids': null,
            'allowedBranchIds': [main, irbid, zarqa],
            'branch_id': main,
            'permissions': [PermissionCodes.productsCostView, '*'],
            'access': {'all': true},
            'approved': [PermissionCodes.productsCostView],
          })));

      expect(r.status, 200, reason: '$r');
      expect((r.json['kpis'] as Map)['sales_total'], 3172550);
      expect(r.body, isNot(contains('sales_cost')));
      final last = (await audit('report_view', viewer)).first;
      expect(last.newValue, contains('"branches":[$irbid]'));
    });

    test('صيغة خاطئة 400، وقيمة مرفوضة 422، وتقرير مجهول 404', () async {
      Future<int> status(Map<String, Object?> body) async =>
          (await post(_run, body, as: viewer)).status;
      Map<String, Object?> between(String from, String to) =>
          sales({
            'period': {'from': from, 'to': to},
          });
      expect(await status({'period': _december}), 400);
      expect(await status(sales({'page': 'x'})), 400);
      expect(
          await status(sales({
            'filters': {
              'branch': {'or': 1},
            },
          })),
          400);
      expect(await status(between('2026-02-31', '2026-03-01')), 400);
      expect(await status(between('2026-12-31', '2026-12-01')), 422);
      expect(await status(sales({'page_size': 100000})), 422);
      expect(await status({'report': 'no_such_report'}), 404);
      // نص في فلتر رقمي لا يصل إلى الاستعلام.
      expect(
          await status(sales({
            'filters': {'warehouse': '1 OR 1=1'},
          })),
          422);
    });

    test('هاتف الكاشير يقرأ بصلاحية صاحبه، وجهاز المخزن محجوب', () async {
      final phone = await device('0f1e2d3c4b5a69788796a5b4c3d2e1f0',
          kind: 'pos', form: 'phone');
      final r = await post(_run, sales(), as: viewer, from: phone);
      expect((r.json['kpis'] as Map?)?['sales_total'], 3172550, reason: '$r');

      final store = await device(UuidV7.generate(), kind: 'warehouse');
      final blocked = await post(_run, sales(), as: owner, from: store);
      expect((blocked.status, blocked.json['error']), (403, 'device_scope'));
    });
  });

  group('خيارات الفلاتر', () {
    Future<List<Map<String, dynamic>>> options(
      int as,
      String filter, [
      List<Object> parents = const [],
    ]) async {
      final r = await post(_options, {'filter': filter, 'parents': parents},
          as: as);
      expect(r.status, 200, reason: '$filter $r');
      return (r.json['options'] as List).cast<Map<String, dynamic>>();
    }

    Future<List<Object?>> values(
      int as,
      String filter, [
      List<Object> parents = const [],
    ]) async =>
        [for (final o in await options(as, filter, parents)) o['value']];

    test('الفروع والمستودعات داخل النطاق، والأب يضيّق ولا يوسّع', () async {
      expect(await values(viewer, 'branch'), [irbid]);
      expect(await values(viewer, 'warehouse'), [irbidWh]);
      expect(await values(viewer, 'warehouse', [main]), isEmpty);
      expect(await values(owner, 'warehouse', [zarqa]), [zarqaWh]);
      expect(await values(owner, 'branch'), containsAll([main, irbid, zarqa]));
    });

    test('العملاء بقاعدة ظهورهم، والهاتف لمن يفتح العملاء وحده', () async {
      Future<int> customer(String name, int onlyAt) =>
          db.into(db.parties).insert(PartiesCompanion.insert(
              name: name,
              isCustomer: const Value(true),
              phone: const Value('0790000000'),
              isGlobal: const Value(false),
              branchIds: Value('$onlyAt')));
      final here = await customer('عميل إربد', irbid);
      final there = await customer('عميل الرئيسي', main);

      final shown = await options(viewer, 'customer');
      expect([for (final o in shown) o['value']], contains(here));
      expect([for (final o in shown) o['value']], isNot(contains(there)));
      expect(shown.every((o) => o['detail'] == null), isTrue);
      final all = await options(owner, 'customer');
      expect([for (final o in all) o['value']], containsAll([here, there]));
      expect(all.firstWhere((o) => o['value'] == here)['detail'], '0790000000');
    });

    test('أسماء الموظفين والموردين مرفوضة لمن لا يفتح تقريراً بها', () async {
      for (final filter in ['employee', 'supplier', 'asset_category']) {
        final r = await post(_options, {'filter': filter}, as: viewer);
        expect(r.status, 403, reason: filter);
      }
      expect(
          (await post(_options, {'filter': 'nope'}, as: viewer)).status, 422);
    });

    test('تقريران مفتوحان في فرعين مختلفين: خيارات الفرعين معاً', () async {
      final split = await user('split_user',
          await newRole([PermissionCodes.reportsView]), [irbid, zarqa]);
      for (final (branch, code) in [
        (irbid, PermissionCodes.reportsSales),
        (zarqa, PermissionCodes.reportsPurchases),
      ]) {
        await db.into(db.userBranchPermissions).insert(
            UserBranchPermissionsCompanion.insert(
                userId: split,
                branchId: Value(branch),
                permissionCode: code,
                effect: const Value('allow'),
                createdAt: Value(DateTime.now()),
                globalId: Value(UuidV7.generate())));
      }
      expect(await values(split, 'branch'), unorderedEquals([irbid, zarqa]));
      expect(await values(split, 'warehouse'),
          unorderedEquals([irbidWh, zarqaWh]));
      final sales = await post(
          _run, {'report': 'sales_main', 'period': _december},
          as: split);
      expect((sales.json['kpis'] as Map)['sales_total'], 3172550);
    });

    test('كل فلتر في كل تقرير متاح تُحمَّل خياراته', () async {
      final environment = await ReportCenterService.hostEnvironment(db);
      final ids = {
        for (final d
            in ReportRegistry.standard.available(_claimsAll, environment))
          ...d.filters,
      };
      expect(ids.length, greaterThan(30));
      for (final id in ids) {
        await options(owner, id);
      }
    });
  });

  group('الجهاز الفرعي عبر RemoteReportCenter', () {
    test('كل تقرير يصل كما نُفّذ على الرئيسي', () async {
      final here = HostReportCenter(ReportCenterService(db), owner);
      final center = remote(owner);
      final environment = await ReportCenterService.hostEnvironment(db);
      final registry = ReportRegistry.standard;
      var compared = 0;
      for (final d in registry.available(_claimsAll, environment)) {
        final isPeriod = d.timing == ReportTiming.period;
        final request = ReportRequest(
          reportId: d.id,
          period: isPeriod
              ? ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 31))
              : null,
          asOf: d.timing == ReportTiming.asOf ? DateTime(2026, 12, 31) : null,
          filters: {
            ...d.defaults,
            for (final id in d.requiredFilters)
              if (!d.defaults.containsKey(id))
                id: (await center.load(registry.filter(id)!,
                        access: _claimsAll, parentValues: const []))
                    .first
                    .value,
          },
          comparison: isPeriod ? ReportComparison.previousPeriod : null,
          subtotalBy: d.columns.contains('branch') ? const ['branch'] : const [],
        );
        final local = await here.run(request, access: _claimsAll);
        final sent = await center.run(request, access: _claimsAll);
        compared++;
        expect(sent.reportId, d.id);
        expect(sent.executionId, isNot(local.executionId));
        // كل تنفيذ يضيف سطراً إلى سجل النشاط نفسه.
        if (d.datasetId == 'activity_log') continue;
        expect(sent.rows, local.rows, reason: d.id);
        expect(sent.totals, local.totals, reason: d.id);
        expect(sent.kpis, local.kpis, reason: d.id);
        expect(sent.referenceKpis, local.referenceKpis, reason: d.id);
        expect([for (final s in sent.subtotals) (s.keys, s.totals).toString()],
            [for (final s in local.subtotals) (s.keys, s.totals).toString()],
            reason: d.id);
        if (compared % 20 == 0) ApiRateLimiter.reset();
      }
      expect(compared, greaterThan(60));
    });

    test('الرفض يصل بأسبابه ولو ادّعت الواجهة كل شيء', () async {
      final request = ReportRequest(
        reportId: 'sales_main',
        period: ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 31)),
        filters: {'branch': main},
      );
      await expectLater(
        remote(viewer).run(request, access: _claimsAll),
        throwsA(isA<ReportRejected>().having((e) => e.issues.single.code,
            'code', ReportIssueCode.branchOutOfScope)),
      );
      final expired = RemoteReportCenter(
          transport: (_, _) async =>
              (401, <String, dynamic>{'code': 'session_required'}));
      await expectLater(expired.run(request, access: _claimsAll),
          throwsA(isA<ReportServerException>()));
    });

    test('عميلان باسم واحد: صفوف كلٍّ متجاورة ومجموعه وحده', () async {
      final first = await f.customer('أحمد علي');
      final second = await f.customer('أحمد علي');
      for (final (i, total) in [50.0, 40.0, 30.0, 20.0].indexed) {
        await f.invoice('SAME-$i', irbidWh, DateTime(2026, 11, 5, 10 + i),
            total: total, customerId: i.isEven ? first : second);
      }
      final r = await remote(viewer).run(
        ReportRequest(
          reportId: 'sales_main',
          period: ReportPeriod(DateTime(2026, 11), DateTime(2026, 11, 30)),
          sort: const [
            ReportSort('customer'),
            ReportSort('sales_total', descending: true),
          ],
          subtotalBy: const ['customer'],
        ),
        access: _claimsAll,
      );
      expect([
        for (final row in r.rows) (row['customer.id'], row['sales_total']),
      ], [
        (first, 50000), (first, 30000), (second, 40000), (second, 20000), //
      ]);
      expect([
        for (final s in r.subtotals)
          (s.keys['customer.id'], s.totals['sales_total']),
      ], [
        (first, 80000), (second, 60000), //
      ]);
    });
  });
}
