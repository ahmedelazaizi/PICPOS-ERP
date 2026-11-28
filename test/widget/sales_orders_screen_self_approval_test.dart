// قرار الشركة م-14: الشاشة القديمة «طلبات البيع» تعتمد (تأكيد) بالصلاحية دون منعٍ
// ولا حوار سبب للاعتماد الذاتي ما دام محرك الموافقات معطَّلاً. (حُوِّل الاختبار
// بتعليمات القائد: كان يثبت رسالة الرفض وحوار السبب.)
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/i_sales_orders_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/screens/sales_orders_screen.dart';

import '../helpers/screenshot_fonts.dart';

class _Auth extends AuthNotifier {
  _Auth(this._s);
  final AuthState _s;
  @override
  AuthState build() => _s;
}

class _Repo implements ISalesOrdersRepository {
  _Repo(this.order);
  final SalesOrderData order;
  final calls = <({String status, String? reason})>[];

  @override
  Stream<List<SalesOrderData>> watchSalesOrders() => Stream.value([order]);

  @override
  Stream<Set<int>> watchSalesOrderIdsWithInvoicedQty() => Stream.value(const {});

  @override
  Future<void> updateSalesOrderStatus(int orderId, String newStatus,
      {String? reason, int? userId}) async {
    calls.add((status: newStatus, reason: reason));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Parties implements IPartiesRepository {
  @override
  Future<Party?> getPartyById(int id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadScreenshotFonts);

  late SalesOrderData order;
  late AuthState creatorAuth;
  late AuthState adminAuth;

  Future<void> prepare(WidgetTester t) async {
    await t.runAsync(() async {
      final db = AppDatabase.forTesting();
      final plain = await db.into(db.roles).insertReturning(
          RolesCompanion.insert(name: 'دور عادي', isSystemRole: const Value(false)));
      var adminRole = await (db.select(db.roles)..where((r) => r.name.equals('مدير النظام')))
          .getSingleOrNull();
      adminRole ??= await db.into(db.roles).insertReturning(
          RolesCompanion.insert(name: 'مدير النظام', isSystemRole: const Value(true)));
      final creator = await db.createUser(
          username: 'ui_creator', password: 'ui-pass-1', displayName: 'منشئ', roleId: plain.id);
      final admin = await db.createUser(
          username: 'ui_admin', password: 'ui-pass-2', displayName: 'مدير', roleId: adminRole.id);
      final wh = (await db.getDefaultWarehouse())!.id;
      final id = await db.createSalesOrder(
          warehouseId: wh, orderDate: DateTime(2026, 11, 20), items: const [], userId: creator);
      order = (await db.getSalesOrderById(id))!;
      Future<AuthState> sign(int uid, Role r) async => AuthState(
          isAuthenticated: true,
          userWithRole: UserWithRole(
              user: await (db.select(db.users)..where((x) => x.id.equals(uid))).getSingle(),
              role: r));
      creatorAuth = await sign(creator, plain);
      adminAuth = await sign(admin, adminRole);
      await db.close();
    });
  }

  Future<_Repo> confirmAs(WidgetTester t, AuthState auth) async {
    final repo = _Repo(order);
    t.view.physicalSize = const Size(1366, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        salesOrdersRepositoryProvider.overrideWithValue(repo),
        partiesRepositoryProvider.overrideWithValue(_Parties()),
        authProvider.overrideWith(() => _Auth(auth)),
      ],
      child: const MaterialApp(home: SalesOrdersScreen()),
    ));
    await t.pumpAndSettle();
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('تأكيد').last);
    await t.pumpAndSettle();
    return repo;
  }

  testWidgets('001 المنشئ غير المدير يعتمد طلبه: استدعاء مباشر بلا حوار ولا رسالة رفض', (t) async {
    await prepare(t);
    final repo = await confirmAs(t, creatorAuth);
    expect(find.byKey(const Key('picpos_doc_cancel_dialog')), findsNothing);
    expect(find.textContaining('بنفسك'), findsNothing);
    expect(repo.calls.single.status, 'confirmed');
    expect(repo.calls.single.reason, isNull);
  });

  testWidgets('002 مدير النظام المنشئ: استدعاء مباشر بلا حوار سبب', (t) async {
    await prepare(t);
    final repo = await confirmAs(t, adminAuth);
    expect(find.byKey(const Key('picpos_doc_cancel_dialog')), findsNothing);
    expect(repo.calls.single.status, 'confirmed');
  });
}
