// Server-side twins of UI-only permission codes (owner decision «نعم أضيف
// الحارس», .agents/permission_audit/report.md §iii).
//
// Real middleware + real router on an in-memory DB (WhHarness). For every
// guarded route: a user WITHOUT the code → 403 naming the code and NOTHING is
// written; a user WITH the code → 200 and the row exists.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_ui_code_guards.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

import '../helpers/wh_api_harness.dart';

/// One guarded route: how to call it, which grants are required (ALL of
/// [required]) or sufficient (ANY of [anyOf]), and how to count its side effect.
class _Case {
  _Case(this.name, this.method, this.path, this.body, this.table,
      {this.required = const [], this.anyOf = const []});
  final String name;
  final String method;
  final String Function() path;
  final Object Function(int seq) body;
  final String table;
  final List<String> required;
  final List<String> anyOf;
}

void main() {
  late WhHarness h;
  var seq = 0;

  Future<int> userWith(List<String> codes) async {
    final n = 'pg-${seq++}';
    final role = await h.db.into(h.db.roles).insert(RolesCompanion.insert(name: 'role-$n'));
    for (final c in codes) {
      final perm = await (h.db.select(h.db.permissions)..where((p) => p.code.equals(c))).getSingle();
      await h.db.into(h.db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: role, permissionId: perm.id));
    }
    final id = await h.db.into(h.db.users).insert(UsersCompanion.insert(
        username: n, passwordHash: 'x', displayName: 'U $n', roleId: Value(role)));
    await h.db.into(h.db.userBranchAccess)
        .insert(UserBranchAccessCompanion.insert(userId: id, branchId: h.branchA));
    return id;
  }

  Future<int> count(String table) async =>
      (await h.db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle()).data['c'] as int;

  late int invoiceCounter;
  // SEC-1 (ن-18): POST /api/users refuses a user without a role, so the created
  // user names an explicit EMPTY role (no permission in it: nothing to escalate).
  late int emptyRole;
  setUp(() async {
    h = await WhHarness.create();
    await h.pairKind('pos-1', 'pos');
    emptyRole = await h.db.into(h.db.roles).insert(RolesCompanion.insert(name: 'بلا صلاحيات (test)'));
    invoiceCounter = 0;
    // A purchase invoice the landed-cost sheet can attach to.
    final supplier = await h.db.into(h.db.parties).insert(PartiesCompanion.insert(name: 'Sup'));
    final invId = await h.db.into(h.db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
        invoiceNumber: 'PI-1',
        supplierId: supplier,
        warehouseId: h.a1,
        invoiceDate: DateTime(2026, 8, 20),
        globalId: const Value('inv-gid-1')));
    final prod = await h.product('LC-P1');
    await h.db.customStatement("UPDATE products SET global_id = 'prod-gid-1' WHERE id = $prod");
    await h.db.into(h.db.purchaseInvoiceItems).insert(PurchaseInvoiceItemsCompanion.insert(
        invoiceId: invId,
        productId: prod,
        quantity: 10,
        unitCost: 10,
        total: 100,
        globalId: const Value('pitem-gid-1')));
  });
  tearDown(() => h.dispose());

  final cases = <_Case>[
    _Case(
      'POST /api/landed-costs/apply (purchases_edit AND landed_cost_apply)',
      'POST',
      () => '/api/landed-costs/apply',
      (i) => {
            'globalId': 'sheet-gid-$i',
            'purchaseInvoiceGlobalId': 'inv-gid-1',
            'sheetNumber': 'LC-$i',
            'items': [
              {'globalId': 'lci-$i', 'costType': 'shipping', 'description': 'sea', 'amount': 100.0},
            ],
            'allocations': [
              {
                'globalId': 'lca-$i',
                'productGlobalId': 'prod-gid-1',
                'purchaseItemGlobalId': 'pitem-gid-1',
                'originalCost': 10.0,
                'allocatedAmount': 100.0,
                'newUnitCost': 20.0,
                'quantity': 10.0,
              },
            ],
          },
      'landed_cost_sheets',
      required: [PermissionCodes.purchasesEdit, PermissionCodes.landedCostApply],
    ),
    _Case(
      'POST /api/op-expenses (pos_expense OR expenses_manage OR expenses_approve)',
      'POST',
      () => '/api/op-expenses',
      (i) => {
            'globalId': 'opx-gid-$i',
            'category': {'globalId': 'cat-gid-1', 'name': 'Rent'},
            'amount': 25.0,
            'description': 'test',
          },
      'op_expenses',
      anyOf: [PermissionCodes.posExpense, PermissionCodes.expensesManage, PermissionCodes.expensesApprove],
    ),
    _Case(
      'POST /api/users from a paired desktop client (users_manage AND users_manage_cross_branch)',
      'POST',
      () => '/api/users',
      (i) => {'username': 'new-$i', 'password': 'Passw0rd!xyz', 'displayName': 'New $i', 'globalId': 'usr-gid-$i', 'roleId': emptyRole},
      'users',
      required: [PermissionCodes.usersManage, PermissionCodes.usersManageCrossBranch],
    ),
  ];

  for (final c in cases) {
    group(c.name, () {
      Future<WhReply> call(int user) =>
          h.call(c.method, c.path(), user: user, body: c.body(invoiceCounter++), device: 'pos-1');

      // Every grant set that must be refused: for ALL-of, each strict subset
      // that drops one code; for ANY-of, a user holding none of them.
      final denied = <String, List<String>>{
        if (c.required.isNotEmpty)
          for (final missing in c.required)
            'lacking $missing': c.required.where((x) => x != missing).toList(),
        if (c.anyOf.isNotEmpty) 'holding none of them': [PermissionCodes.productsView],
      };
      // Every grant set that must be accepted.
      final allowed = <String, List<String>>{
        if (c.required.isNotEmpty) 'holding all of ${c.required.join(' + ')}': c.required,
        for (final one in c.anyOf) 'holding only $one': [one],
      };

      denied.forEach((label, grants) {
        test('403 and nothing written — user $label', () async {
          final u = await userWith(grants);
          final before = await count(c.table);
          final r = await call(u);
          expect(r.status, 403, reason: r.text);
          expect(r.error, contains('lacks permission'));
          final named = c.required.isNotEmpty
              ? c.required.where((x) => !grants.contains(x))
              : c.anyOf;
          for (final code in named) {
            expect(r.error, contains(code), reason: 'the 403 body names the missing code');
          }
          expect(await count(c.table), before, reason: 'no side effect before the gate');
        });
      });

      allowed.forEach((label, grants) {
        test('200 and the row is written — user $label', () async {
          final u = await userWith(grants);
          final before = await count(c.table);
          final r = await call(u);
          expect(r.status, 200, reason: r.text);
          expect(r.json['success'], isTrue, reason: r.text);
          expect(await count(c.table), before + 1);
        });
      });

      test('admin (catch-all) keeps working', () async {
        final before = await count(c.table);
        final r = await call(h.admin);
        expect(r.status, 200, reason: r.text);
        expect(await count(c.table), before + 1);
      });
    });
  }

  group('PUT /api/users — identity edit needs users_manage_cross_branch on a paired client', () {
    late int target;
    setUp(() async => target = await userWith([]));

    Future<String> nameOf(int id) async =>
        (await h.db.customSelect('SELECT username FROM users WHERE id = $id').getSingle()).data['username'] as String;

    test('rename without the code → 403, username unchanged', () async {
      final u = await userWith([PermissionCodes.usersManage]);
      final before = await nameOf(target);
      final r = await h.call('PUT', '/api/users/$target', user: u, body: {'username': 'renamed'}, device: 'pos-1');
      expect(r.status, 403, reason: r.text);
      expect(r.error, contains(PermissionCodes.usersManageCrossBranch));
      expect(await nameOf(target), before);
    });

    test('rename with both codes → 200 and renamed', () async {
      final u = await userWith([PermissionCodes.usersManage, PermissionCodes.usersManageCrossBranch]);
      final r = await h.call('PUT', '/api/users/$target', user: u, body: {'username': 'renamed'}, device: 'pos-1');
      expect(r.status, 200, reason: r.text);
      expect(await nameOf(target), 'renamed');
    });

    test('a non-identity edit (isActive) still needs only users_manage', () async {
      final u = await userWith([PermissionCodes.usersManage]);
      final r = await h.call('PUT', '/api/users/$target', user: u, body: {'isActive': false}, device: 'pos-1');
      expect(r.status, 200, reason: r.text);
    });
  });

  group('requireAny / requireCrossBranchUserWrite contracts', () {
    Request req(int? user, {String? kind}) => Request('POST', Uri.parse('http://x/api/op-expenses'),
        context: {
          if (user != null) ApiUserCtx.userIdKey: user,
          if (kind != null) 'lanDeviceKind': kind,
        });

    test('orAlsoAny: no session stays 401 (the extra codes never rescue a missing identity)', () async {
      final denied = await ApiUserCtx.requirePermission(req(null), h.db, 'pos_expense');
      final r = await ApiUiCodeGuards.orAlsoAny(req(null), h.db, denied, 'pos_expense', const ['expenses_manage']);
      expect(r, isNotNull);
      expect(r!.statusCode, 401);
    });

    test('orAlsoAny: an allowed primary passes through untouched', () async {
      expect(await ApiUiCodeGuards.orAlsoAny(req(1), h.db, null, 'pos_expense', const ['expenses_manage']), isNull);
    });

    test('cross-branch rule applies only to the paired desktop (pos) device', () async {
      final u = await userWith([PermissionCodes.usersManage]);
      expect(await ApiUiCodeGuards.requireCrossBranchUserWrite(req(u), h.db), isNull,
          reason: 'host / web / mirror callers are unchanged');
      expect(await ApiUiCodeGuards.requireCrossBranchUserWrite(req(u, kind: 'mirror'), h.db), isNull);
      final denied = await ApiUiCodeGuards.requireCrossBranchUserWrite(req(u, kind: 'pos'), h.db);
      expect(denied?.statusCode, 403);
    });
  });

  // Client-mode contract: the client write path (ClientWriteInterceptor →
  // ServerProxy) must reach exactly the routes guarded above, so a UI user who
  // passes the screen gate but lacks the grant gets the server's 403 rather
  // than silently writing locally.
  group('client write path targets the guarded routes', () {
    String read(String p) => File(p).readAsStringSync();
    final proxy = Directory('lib/services/server_proxy')
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .join('\n');
    final interceptors = Directory('lib/services/interceptor')
        .listSync()
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .join('\n');

    test('server_proxy posts landed cost, op-expense and user writes to the guarded paths', () {
      expect(proxy, contains("'/api/landed-costs/apply'"));
      expect(proxy, contains("'/api/op-expenses'"));
      expect(proxy, contains("'/api/users"));
    });

    test('the interceptor forwards these writes through the proxy', () {
      expect(interceptors, contains('_proxy.submitLandedCostApply('));
      expect(interceptors, contains('_proxy.submitOperationalExpense('));
      expect(interceptors, contains('_proxy.createUser('));
    });

    test('the routes are registered', () {
      final golden = read('test/golden/api_routes.txt');
      for (final r in const ['POST /api/landed-costs/apply', 'POST /api/op-expenses', 'POST /api/users', 'PUT /api/users/<id>']) {
        expect(golden, contains(r));
      }
    });
  });
}
