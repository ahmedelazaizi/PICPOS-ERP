// SEC-4 (العيب 324): منطقُ صلاحية ونطاق قراءة المخزون على سطح المكتب — يطابق
// منطقَ المضيف (`StockReadGuard`) الذي اعتمدته SEC-3، فلا يرى مستخدمٌ محلّيٌّ
// أرصدةَ/حركاتِ مستودعٍ خارج نطاقه، ويرى مديرُ النظام وصاحبُ النطاق الكلّيّ كلَّ شيء.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/stock_read_access.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/stock_read_scope_provider.dart';
import 'package:picpos_erp/services/api/stock_read_guard.dart';

class _UserAuth extends AuthNotifier {
  _UserAuth(this._user, this._role);
  final User _user;
  final Role _role;

  @override
  AuthState build() {
    final now = DateTime.now();
    return AuthState(
      userWithRole: UserWithRole(user: _user, role: _role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

void main() {
  group('الصلاحية (دوال خالصة)', () {
    test('الأرصدة بـ inventory_view وحدَها، والحركات بـ stock_view وحدَها', () {
      expect(StockReadAccess.balancesCode, PermissionCodes.inventoryView);
      expect(StockReadAccess.movementsCode, PermissionCodes.stockView);
      const clerk = ['inventory_view']; // موظف مخزن
      const keeper = ['inventory_view', 'stock_view']; // مخزني
      const custom = ['stock_view']; // مخصَّص بالحركات فقط
      expect(StockReadAccess.canViewBalances(clerk), isTrue);
      expect(StockReadAccess.canViewMovements(clerk), isFalse);
      expect(StockReadAccess.canViewBalances(keeper), isTrue);
      expect(StockReadAccess.canViewMovements(keeper), isTrue);
      expect(StockReadAccess.canViewBalances(custom), isFalse);
      expect(StockReadAccess.canViewMovements(custom), isTrue);
      expect(StockReadAccess.canViewBalances(const []), isFalse);
      expect(StockReadAccess.canViewMovements(const []), isFalse);
    });

    test('مدير النظام يرى الأرصدة والحركات حتى بلا الرمزين', () {
      expect(StockReadAccess.canViewBalances(const ['system_admin']), isTrue);
      expect(StockReadAccess.canViewMovements(const ['system_admin']), isTrue);
      expect(StockReadAccess.canViewMovements(const ['*']), isTrue);
    });
  });

  group('نطاق المستودع (دوال خالصة)', () {
    const wb = <int, int?>{1: 10, 2: 10, 3: 20, 4: null};

    test('بلا حصر فرع وبلا تخصيص ⇒ الكلّ (null)', () {
      expect(
        StockReadAccess.readableWarehouses(
            allowedBranchIds: null, warehouseBranch: wb, userWarehouseScope: null),
        isNull,
      );
    });

    test('حصر الفرع ⇒ مستودعات الفرع فقط، والمستودع بلا فرع لا يدخل', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: {20}, warehouseBranch: wb, userWarehouseScope: null);
      expect(r, {3});
    });

    test('فروعٌ شتّى ⇒ اتحادُ مستودعاتها', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: {10, 20}, warehouseBranch: wb, userWarehouseScope: null);
      expect(r, {1, 2, 3});
    });

    test('تخصيصُ مستودعات + حصر فرع ⇒ التقاطع', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: {10}, warehouseBranch: wb, userWarehouseScope: {2, 3});
      expect(r, {2});
    });

    test('تخصيصٌ خارج الفرع ⇒ لا شيء (فارغة لا null)', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: {10}, warehouseBranch: wb, userWarehouseScope: {3});
      expect(r, isNotNull);
      expect(r, isEmpty);
    });

    test('تخصيصٌ بلا حصر فروع ⇒ التخصيصُ وحدَه', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: null, warehouseBranch: wb, userWarehouseScope: {4});
      expect(r, {4});
    });

    test('فروعٌ مسموحة فارغة ⇒ لا شيء', () {
      final r = StockReadAccess.readableWarehouses(
          allowedBranchIds: <int>{}, warehouseBranch: wb, userWarehouseScope: null);
      expect(r, isEmpty);
    });

    test('غيابُ التخصيص: يبقى حصرُ الفرع، ويُقفل على جهاز عميل/مرآة فقط', () {
      final open = StockReadAccess.readableWarehouses(
          allowedBranchIds: {10},
          warehouseBranch: wb,
          userWarehouseScope: <int>{});
      expect(open, {1, 2});
      final closed = StockReadAccess.readableWarehouses(
          allowedBranchIds: {10},
          warehouseBranch: wb,
          userWarehouseScope: <int>{},
          closeOnNoGrant: true);
      expect(closed, isEmpty);
    });

    test('inScope: null = كلّ المستودعات', () {
      expect(StockReadAccess.inScope(null, 99), isTrue);
      expect(StockReadAccess.inScope({1}, 1), isTrue);
      expect(StockReadAccess.inScope({1}, 2), isFalse);
      expect(StockReadAccess.inScope(<int>{}, 1), isFalse);
    });
  });

  group('المزوّد على قاعدة حقيقية — مطابقٌ لمضيف SEC-3', () {
    late AppDatabase db;
    late int brA, brB, whA1, whA2, whB1;
    var seq = 0;

    setUp(() async {
      db = AppDatabase.forTesting();
      seq = 0;
      brA = await db.into(db.branches).insert(BranchesCompanion.insert(
          name: 'A', globalId: const Value('s4-br-a')));
      brB = await db.into(db.branches).insert(BranchesCompanion.insert(
          name: 'B', globalId: const Value('s4-br-b')));
      Future<int> wh(String n, int b) => db.into(db.warehouses).insert(
          WarehousesCompanion.insert(
              name: n, branchId: Value(b), globalId: Value('s4-wh-$n')));
      whA1 = await wh('A1', brA);
      whA2 = await wh('A2', brA);
      whB1 = await wh('B1', brB);
    });
    tearDown(() => db.close());

    Future<int> makeUser({
      List<int> branches = const [],
      String role = 'دور مخصَّص',
    }) async {
      final n = ++seq;
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: '$role $n', isSystemRole: const Value(false)));
      final id = await db.createUser(
          username: 'sec4_user_$n',
          password: 'Passw0rd!x$n',
          displayName: 'sec4 user $n',
          roleId: roleId);
      await db.setUserBranchAccess(id, branches);
      return id;
    }

    Future<ProviderContainer> containerFor(int userId) async {
      final user = await (db.select(db.users)..where((u) => u.id.equals(userId)))
          .getSingle();
      final role = await (db.select(db.roles)..where((r) => r.id.equals(user.roleId!)))
          .getSingle();
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(() => _UserAuth(user, role)),
      ]);
      addTearDown(c.dispose);
      // مزوّدات autoDispose: نُبقيها حيّةً بين القراءات.
      c.listen(readableStockWarehouseIdsProvider, (_, _) {});
      for (final w in [null, whA1, whA2, whB1]) {
        c.listen(scopedStockMapProvider(w), (_, _) {});
      }
      return c;
    }

    /// ما يقرؤه المضيف لنفس المستخدم (مرجعُ SEC-3).
    Future<Set<int>?> host(int userId) async {
      final branchIds = await db.getUserAccessibleBranchIds(userId);
      final privileged = await db.isFullBranchAccessUser(userId);
      final scope = branchIds.isEmpty ? (privileged ? null : <int>[-1]) : branchIds;
      final r = await StockReadGuard.allowedWarehouses(db,
          userId: userId, branchScope: scope);
      return r?.where((i) => i != kStockReadNoAccess).toSet();
    }

    Future<Set<int>?> desktop(int userId) async =>
        (await containerFor(userId)).read(readableStockWarehouseIdsProvider.future);

    test('مستخدم فرع ب لا يرى مستودعات فرع أ — ويطابق المضيف', () async {
      final u = await makeUser(branches: [brB]);
      expect(await desktop(u), {whB1});
      expect(await desktop(u), await host(u));
    });

    test('مستخدم الفرعين يرى مستودعاتهما', () async {
      final u = await makeUser(branches: [brA, brB]);
      expect(await desktop(u), {whA1, whA2, whB1});
      expect(await desktop(u), await host(u));
    });

    test('تخصيصُ مستودعٍ واحد يقصر القراءة عليه — ويطابق المضيف', () async {
      final u = await makeUser(branches: [brA]);
      await db.into(db.userWarehouseAccess).insert(
          UserWarehouseAccessCompanion.insert(userId: u, warehouseId: whA1));
      expect(await desktop(u), {whA1});
      expect(await desktop(u), await host(u));
    });

    test('مستخدمٌ بلا فرع ولا امتياز ⇒ لا شيء (فشل مقفول)', () async {
      final u = await makeUser(branches: const []);
      expect(await desktop(u), isEmpty);
      expect(await desktop(u), await host(u) ?? <int>{});
    });

    test('صاحب النطاق الكلّيّ (المدير id=1) ⇒ null (كلّ المستودعات)', () async {
      expect(await desktop(1), isNull);
    });

    test('خريطة الأرصدة المقصورة: مستودع خارج النطاق ⇒ فارغة، وبلا حصر ⇒ null',
        () async {
      final p = await db.into(db.products).insert(
          ProductsCompanion.insert(name: 'p', code: 'S4-1', globalId: const Value('s4-p')));
      for (final e in {whA1: 5.0, whB1: 7.0}.entries) {
        await db.into(db.inventoryBalances).insert(InventoryBalancesCompanion.insert(
            productId: p, warehouseId: e.key, quantity: Value(e.value)));
      }
      final u = await makeUser(branches: [brB]);
      final c = await containerFor(u);
      expect(await c.read(scopedStockMapProvider(whA1).future), isEmpty);
      expect(await c.read(scopedStockMapProvider(whB1).future), {p: 7.0});
      expect(await c.read(scopedStockMapProvider(null).future), {p: 7.0});

      final admin = await containerFor(1);
      expect(await admin.read(scopedStockMapProvider(null).future), isNull);
      expect(await admin.read(scopedStockMapProvider(whA1).future), {p: 5.0});
    });
  });
}
