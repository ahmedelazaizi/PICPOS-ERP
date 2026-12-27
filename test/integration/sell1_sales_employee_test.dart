// SELL-1 — «موظف البيع» في فاتورة المبيعات A4 على المسارات الحقيقية: القائمةُ
// (لايت/كاملة)، الحفظُ على الرئيسي ومن جهاز العميل، الصادر، السحب، التعديل،
// المرتجعُ والعمولة، وبياناتُ الطباعة.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sales_employee_link.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/hr_payroll.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';
import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late ScenarioWorld w;
  late int product;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SyncInterceptor.instance = null;
    EffectiveEdition.debugOverride = kEditionFull;
    w = await ScenarioWorld.create();
    product = await w.addProduct('SELL1', stock: 100);
  });
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    await w.dispose();
  });

  Future<int> employee(String name) => w.db
      .into(w.db.employees)
      .insert(EmployeesCompanion.insert(name: name));

  Future<({int customer, int route, int rep})> routedCustomer() async {
    final rep = await employee('مندوب المسار');
    final route =
        await w.db.saveDistributionRoute(name: 'خط', repEmployeeId: rep);
    final customer = await w.addCustomer('عميل المسار');
    await w.db.assignCustomerToRoute(customerId: customer, routeId: route);
    return (customer: customer, route: route, rep: rep);
  }

  /// ما تبنيه الشاشةُ عند الحفظ (`_saveInvoice`).
  Future<int> sell(int customer, {int? salesEmployee}) async {
    final stamp = await w.db.salesEmployeeStamp(salesEmployee, customer);
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(product, 1, 100)],
      customerId: customer,
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: 'credit',
      paidAmount: 0,
      taxEnabled: false,
      repEmployeeId: stamp.repEmployeeId,
      routeId: stamp.routeId,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }

  Future<(int?, int?)> stampOf(int invoiceId) async {
    final s = await w.db.getDocumentRepStamp('sales_invoices', invoiceId);
    return (s.repEmployeeId, s.routeId);
  }

  group('قائمةُ الموظفين', () {
    test('لايت: المستخدمون النشطون، بمعرّف الموظف المربوط لا بمعرّف المستخدم',
        () async {
      EffectiveEdition.debugOverride = kEditionLite;
      await employee('موظف بلا مستخدم'); // يزيح المعرّفات ولا يُعرض في لايت
      final role = (await w.db.select(w.db.roles).get()).first.id;
      final off = await w.db.createUser(
          username: 'sell1_off',
          password: 'Qz#Sell1-Pass',
          displayName: 'موقوف',
          roleId: role);
      await (w.db.update(w.db.users)..where((u) => u.id.equals(off)))
          .write(const UsersCompanion(isActive: Value(false)));

      final options = await w.db.salesEmployeeOptions();
      final mine =
          options.singleWhere((o) => o.name == 'مستخدم السيناريو');
      expect(mine.id, await w.db.employeeIdForUser(w.userId));
      expect(mine.id, isNot(w.userId));
      expect(options.map((o) => o.name), isNot(contains('موقوف')));
      expect(options.map((o) => o.name), isNot(contains('موظف بلا مستخدم')));

      final count = (await w.db.select(w.db.employees).get()).length;
      expect(await w.db.salesEmployeeOptions(), options);
      expect((await w.db.select(w.db.employees).get()).length, count,
          reason: 'الفتحُ الثاني لا يُنشئ موظفاً آخر');
      expect(await w.db.currentRepForUser(w.userId), isNull,
          reason: 'الربطُ لا يجعل المستخدمَ مندوبَ توزيع');
    });

    test('لايت: حصرُ الفروع، ومن بلا إسنادٍ يعمل في كلّها', () async {
      EffectiveEdition.debugOverride = kEditionLite;
      final branch = await w.db
          .into(w.db.branches)
          .insert(BranchesCompanion.insert(name: 'فرع آخر'));
      await w.db.setUserBranchAccess(w.userId, [branch]);
      Future<Iterable<String>> names(Set<int> branches) async =>
          (await w.db.salesEmployeeOptions(allowedBranchIds: branches))
              .map((o) => o.name);
      expect(await names({branch}), contains('مستخدم السيناريو'));
      expect(await names({branch + 50}), isNot(contains('مستخدم السيناريو')));
      expect(await names({branch + 50}), isNotEmpty,
          reason: 'المديرُ بلا إسنادِ فروع');
    });

    test('الكاملة: الموظفون النشطون، ولا يُنشأ شيء', () async {
      final active = await employee('سلمى');
      final gone = await employee('مغادر');
      await (w.db.update(w.db.employees)..where((e) => e.id.equals(gone)))
          .write(const EmployeesCompanion(isActive: Value(false)));
      expect(await w.db.salesEmployeeOptions(), [(id: active, name: 'سلمى')]);
      expect(await w.db.employeeIdForUser(w.userId), isNull);
    });
  });

  group('الحفظُ على الرئيسي', () {
    test('المختارُ يغلب مندوبَ المسار ويبقى المسار، و«البائع» هو المستخدم',
        () async {
      final r = await routedCustomer();
      final chosen = await employee('سلمى');
      final id = await sell(r.customer, salesEmployee: chosen);
      expect(await stampOf(id), (chosen, r.route));
      expect((await w.db.getSalesInvoiceById(id))!.userId, w.userId);
    });

    test('بلا اختيار: الملءُ الآليّ من المسار كما كان', () async {
      final r = await routedCustomer();
      expect(await stampOf(await sell(r.customer)), (r.rep, r.route));
      final plain = await w.addCustomer('بلا مسار');
      expect(await stampOf(await sell(plain)), (null, null));
    });
  });

  test('المرتجعُ يُخصم من المختار لا من مندوب المسار', () async {
    final r = await routedCustomer();
    final chosen = await employee('سلمى');
    await w.db.saveCommissionPlan(
        const CommissionPlan(name: 'افتراضية', salesRatePct: 10));
    final id = await sell(r.customer, salesEmployee: chosen);
    final today = DateTime.now();
    expect((await w.db.commissionStatement(chosen, today, today)).total, 10);

    expect(await w.returnItems(id, product, 1), isTrue);

    final mine = await w.db.commissionStatement(chosen, today, today);
    expect((mine.sales, mine.returns, mine.total), (100, 100, 0));
    final routeRep = await w.db.commissionStatement(r.rep, today, today);
    expect((routeRep.sales, routeRep.returns), (0, 0));
  });

  group('تعديلُ الفاتورة', () {
    Future<int> entries() async =>
        (await w.db.select(w.db.journalEntries).get()).length;

    Future<void> edit(int id, int customer, {required int? employee}) async {
      await w.grant(PermissionCodes.modifyLockedInvoice);
      await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
              invoiceId: id,
              userId: w.userId,
              customerId: customer,
              warehouseId: w.warehouseId,
              paid: 0,
              paymentMethod: 'credit',
              items: [w.line(product, 1, 100)],
              changeSalesEmployee: true,
              salesEmployeeId: employee,
            );
    }

    test('تغييرُ الموظف وحدَه لا يعكس قيداً ولا يعيد ترحيله', () async {
      final r = await routedCustomer();
      final a = await employee('أ');
      final b = await employee('ب');
      final id = await sell(r.customer, salesEmployee: a);
      final before = await entries();
      await edit(id, r.customer, employee: b);
      expect(await stampOf(id), (b, r.route));
      expect(await entries(), before);
      await edit(id, r.customer, employee: null);
      expect(await stampOf(id), (r.rep, r.route),
          reason: 'إلغاءُ الاختيار يعيد مندوبَ المسار');
    });

    test('سياسةُ القفل تمنع تغييرَه', () async {
      final customer = await w.addCustomer('ع');
      final a = await employee('أ');
      final id = await sell(customer, salesEmployee: a);
      await w.db.setSetting('invoice_edit_policy', 'locked');
      await expectLater(
          edit(id, customer, employee: await employee('ب')), throwsA(anything));
      expect(await stampOf(id), (a, null));
    });
  });

  group('جهازُ العميل', () {
    test('الخادمُ يحفظ ما اختاره العميل', () async {
      final r = await routedCustomer();
      final chosen = await employee('سلمى');
      final response = await ApiSalesHandler(w.db, {}).postSale(shelf.Request(
        'POST',
        Uri.parse('http://localhost/api/sales'),
        headers: {'Content-Type': 'application/json'},
        context: {ApiUserCtx.userIdKey: 1},
        body: jsonEncode({
          'globalId': 'sell1-api-1',
          'invoiceNumber': 'SELL1-API-1',
          'subtotal': 100.0,
          'discount': 0.0,
          'tax': 0.0,
          'total': 100.0,
          'paid': 0.0,
          'paymentMethod': 'credit',
          'customerId': r.customer,
          'warehouseId': w.warehouseId,
          'userId': w.userId,
          'repEmployeeId': chosen,
          'routeId': r.route,
          'items': [
            {'productId': product, 'quantity': 1.0, 'unitPrice': 100.0, 'total': 100.0},
          ],
        }),
      ));
      expect(response.statusCode, 200, reason: await response.readAsString());
      final saved = await (w.db.select(w.db.salesInvoices)
            ..where((s) => s.globalId.equals('sell1-api-1')))
          .getSingle();
      expect(await stampOf(saved.id), (chosen, r.route));
    });

    test('الرئيسي مقطوع: الاختيارُ في الصادر وعلى الفاتورة المحلّية', () async {
      final r = await routedCustomer();
      final chosen = await employee('سلمى');
      final gone = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = gone.port;
      await gone.close(force: true);
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(w.db);
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      NetworkService.instance.setServerAddress('http://127.0.0.1:$port');
      addTearDown(TlsTrust.resetSharedClientForTest);

      final id = await sell(r.customer, salesEmployee: chosen);

      expect(await stampOf(id), (chosen, r.route));
      // الإرسالُ لا يحجب الحفظَ، فالصفُّ يدخل الصادرَ بعد فشل الاتصال.
      Future<List<SyncOutboxItem>> outbox() async => [
            for (final o in await w.db.getAllSyncItems())
              if (o.targetTable == 'sales') o,
          ];
      for (var i = 0; i < 150 && (await outbox()).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final queued = (await outbox()).single;
      final payload = jsonDecode(queued.payload) as Map<String, dynamic>;
      expect(payload['repEmployeeId'], chosen);
      expect(payload['routeId'], r.route);
    });

    test('لايت: السحبُ يُنشئ الربطَ على الرئيسي ويصل العميلَ بالمعرّف نفسِه',
        () async {
      EffectiveEdition.debugOverride = kEditionLite;
      Future<List<Map<String, dynamic>>> pull(String table) async {
        final res = await ApiHandler(w.db).buildRouter().call(shelf.Request(
            'GET', Uri.parse('http://localhost/api/sync/pull?table=$table'),
            context: {ApiUserCtx.userIdKey: 1}));
        final body = await res.readAsString();
        expect(res.statusCode, 200, reason: body);
        return ((jsonDecode(body) as Map)['rows'] as List)
            .cast<Map<String, dynamic>>();
      }

      final employees = await pull('employees');
      final users = await pull('users');
      final hostEmployee = await w.db.employeeIdForUser(w.userId);
      expect(hostEmployee, isNotNull, reason: 'رُبط عند السحب بلا فتح الشاشة');

      final client = AppDatabase.forTesting();
      addTearDown(() {
        DeltaPullService.instance.initialize(w.db);
        return client.close();
      });
      DeltaPullService.instance.initialize(client);
      for (final u in users) {
        // دورُ المستخدم ليس ما يُقاس هنا، ومجموعاتُه لم تُسحب بعد.
        await DeltaPullService.instance
            .upsertRowForTest('users', {...u, 'role_id': null});
      }
      for (final e in employees) {
        await DeltaPullService.instance.upsertRowForTest('employees', e);
      }
      ClientWriteInterceptor.setup();
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      final before = (await client.select(client.employees).get()).length;
      final options = await client.salesEmployeeOptions();
      expect(options, contains((id: hostEmployee!, name: 'مستخدم السيناريو')));
      expect((await client.select(client.employees).get()).length, before,
          reason: 'العميلُ لا يُنشئ موظفين');
    });
  });

  group('الطباعةُ A4', () {
    test('بياناتُ الطباعة تحمل الموظفَ والبائعَ كلّاً باسمه', () async {
      final customer = await w.addCustomer('ع');
      final id =
          await sell(customer, salesEmployee: await employee('سلمى حداد'));
      final data = (await w.container
          .read(salesRepositoryProvider)
          .getSalesPrintData(id))!;
      expect(data.salesEmployeeName, 'سلمى حداد');
      expect(data.cashierName, 'مستخدم السيناريو');
      final none = (await w.container
          .read(salesRepositoryProvider)
          .getSalesPrintData(await sell(customer)))!;
      expect(none.salesEmployeeName, isNull);
    });

    test('الورقةُ بقالب A4 المبذور تذكر «موظف البيع» واسمَه حين يُختار فقط',
        () async {
      await w.db.seedDefaultTemplates();
      Future<String> paper(String? salesEmployee) async {
        final out = await TemplatedInvoiceService.printWithTemplate(
          db: w.db,
          debugBuildOnly: true,
          type: 'a4',
          category: 'invoice',
          documentType: 'sales_invoice',
          invoiceNumber: 'INV-1',
          date: DateTime(2026, 12, 27),
          customerName: 'عميل',
          customerPhone: null,
          customerAddress: null,
          items: const [
            {'name': 'صنف', 'quantity': 1.0, 'price': 100.0, 'total': 100.0},
          ],
          subtotal: 100,
          discount: 0,
          tax: 0,
          deliveryFee: 0,
          total: 100,
          paid: 0,
          companyName: 'PicPos',
          companyAddress: '',
          companyPhone: '',
          companyTaxId: '',
          salesEmployee: salesEmployee,
        );
        return deshapeArabic(
            probePdf(out.bytes).allTexts.map((t) => t.text).join(' '));
      }

      final printed = await paper('سلمى');
      expect(printed, contains(deshapeArabic('سلمى')));
      expect(printed, contains(deshapeArabic('موظف')));
      expect(printed, contains(deshapeArabic('البيع')));
      expect(await paper(null), isNot(contains(deshapeArabic('البيع'))));
    });
  });
}
