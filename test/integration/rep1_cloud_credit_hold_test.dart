// REP-1 (ق-8 / ن-20 / ن-21 / ن-23): rep documents and the posting user.
//
//  (أ) a rep invoice over the credit limit is NOT posted on the strength of the
//      posting user's own `override_credit_limit`: it is held in the conflict
//      queue (reason `credit_limit_exceeded`), nothing is written;
//  (ب) an authorised user's approval posts it exactly once, under them; a
//      second approval is refused and a re-pull never posts it again;
//  (ج) a financial document the cloud took from a revoked device is kept
//      (conflict `device_revoked`), never posted automatically;
//  (هـ) a rep invoice within the limit posts exactly as before.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_rep_credit.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import 'package:uuid/uuid.dart';

import '../helpers/grant_sales_flow_permissions.dart';

const _uuid = Uuid();

void main() {
  setUp(() => SyncInterceptor.instance = null);
  tearDown(() => SyncInterceptor.instance = null);

  test('(أ) over-limit rep invoice is held although the posting user holds the override', () async {
    final fx = await _Fx.seed(postingUserHasOverride: true);
    addTearDown(fx.db.close);
    final cloud = _FakeCloud()..pending.add(fx.invoice('VS-1', total: 12.6));
    final sync = fx.service(cloud.client);

    final r = await sync.runOnce();

    expect(r.ok, isTrue, reason: r.error);
    expect(r.posted, 0);
    expect(r.conflicts, 1);
    expect(await fx.db.select(fx.db.salesInvoices).get(), isEmpty,
        reason: 'held, not posted, nothing written');
    final held = (await fx.db.listCloudSyncConflicts()).single;
    expect(held.reason, startsWith(kCreditLimitHoldCode));
    expect(cloud.failedAcks.values.single, startsWith(kCreditLimitHoldCode),
        reason: 'not silently dropped: the cloud keeps it pending with the reason');
    expect(cloud.postedAcks, isEmpty);

    // A plain retry by the operator does not carry an approval: held again.
    await fx.db.requestCloudSyncRetry(held.globalId);
    final again = await sync.runOnce();
    expect(again.conflicts, 1);
    expect(await fx.db.select(fx.db.salesInvoices).get(), isEmpty);
  });

  test('(ب) an authorised approval posts it once, a second approval is refused', () async {
    final fx = await _Fx.seed(postingUserHasOverride: false);
    addTearDown(fx.db.close);
    final doc = fx.invoice('VS-2', total: 12.6);
    final cloud = _FakeCloud()..pending.add(doc);
    final sync = fx.service(cloud.client);
    await sync.runOnce();
    final gid = doc['globalId'] as String;
    final approvals = CloudCreditApproval(fx.db);

    // No override → refused; nothing is approved.
    await expectLater(approvals.approve(gid, fx.plainUserId),
        throwsA(isA<CloudApprovalException>().having((e) => e.code, 'code', 'approver_not_authorized')));
    await sync.runOnce();
    expect(await fx.db.select(fx.db.salesInvoices).get(), isEmpty);

    await approvals.approve(gid, fx.approverId);
    await expectLater(approvals.approve(gid, fx.approverId),
        throwsA(isA<CloudApprovalException>().having((e) => e.code, 'code', 'already_approved')));

    final posted = await sync.runOnce();
    expect(posted.posted, 1);
    final invoices = await fx.db.select(fx.db.salesInvoices).get();
    expect(invoices, hasLength(1));
    expect(invoices.single.userId, fx.approverId, reason: 'posted under the approver');
    expect(invoices.single.globalId, gid);
    expect(cloud.postedAcks.keys, [gid]);
    expect((await fx.db.cloudSyncDocument(gid))!.isPosted, isTrue);
    final audit = await (fx.db.select(fx.db.activityLogs)
          ..where((a) => a.action.equals('credit_limit_override')))
        .get();
    expect(audit.single.userId, fx.approverId, reason: 'the approver is recorded');

    // Second approval after posting is refused; re-pulls never post it again.
    await expectLater(approvals.approve(gid, fx.approverId),
        throwsA(isA<CloudApprovalException>().having((e) => e.code, 'code', 'not_held')));
    cloud.dropAcks = true;
    cloud.postedAcks.clear();
    final replay = await sync.runOnce();
    expect(replay.posted, 0);
    expect(replay.reAcked, 1);
    expect(await fx.db.select(fx.db.salesInvoices).get(), hasLength(1));
  });

  test('(ج) a financial document from a revoked device is kept, not posted', () async {
    final fx = await _Fx.seed(postingUserHasOverride: false);
    addTearDown(fx.db.close);
    final invoice = fx.invoice('VS-3', total: 12.6, customer: fx.cashLimitCustomer)
      ..['heldForReview'] = 'device_revoked'
      ..['deviceId'] = 'dev-revoked';
    final collection = fx.collection(3)..['heldForReview'] = 'device_revoked';
    final visit = fx.visit()..['heldForReview'] = 'device_revoked';
    final cloud = _FakeCloud()..pending.addAll([invoice, collection, visit]);

    final r = await fx.service(cloud.client).runOnce();

    expect(r.conflicts, 2, reason: 'the two financial documents are held');
    expect(r.posted, 1, reason: 'a visit is not a financial document');
    expect(await fx.db.select(fx.db.salesInvoices).get(), isEmpty);
    expect(await fx.db.select(fx.db.safeTransactions).get(), isEmpty);
    final reasons = {
      for (final c in await fx.db.listCloudSyncConflicts()) c.kind: c.reason,
    };
    expect(reasons['sales_invoice'], startsWith('device_revoked'));
    expect(reasons['collection'], startsWith('device_revoked'));
    expect(cloud.postedAcks.keys, [visit['globalId']]);
  });

  test('(هـ) a rep invoice within the limit posts as before (no regression)', () async {
    final fx = await _Fx.seed(postingUserHasOverride: false);
    addTearDown(fx.db.close);
    final doc = fx.invoice('VS-4', total: 12.6, customer: fx.roomyCustomer);
    final cloud = _FakeCloud()..pending.add(doc);

    final r = await fx.service(cloud.client).runOnce();

    expect(r.posted, 1);
    expect(r.conflicts, 0);
    final inv = (await fx.db.select(fx.db.salesInvoices).get()).single;
    expect(inv.userId, fx.postingUserId);
    expect(inv.total, closeTo(12.6, 0.001));
    expect(cloud.postedAcks.keys, [doc['globalId']]);
  });
}

// ─────────────────────────────── fixture ───────────────────────────────

class _Fx {
  _Fx(this.db, this.accounting, this.postingUserId, this.approverId, this.plainUserId,
      this.rep, this.route, this.van, this.safe, this.book, this.water, this.bread,
      this.tightCustomer, this.roomyCustomer, this.cashLimitCustomer);
  final AppDatabase db;
  final AccountingService accounting;
  final int postingUserId, approverId, plainUserId;
  final String rep, route, van, safe, book, water, bread;

  /// credit limit 10 (a 12.6 credit invoice exceeds), 500 (does not), 0 (none).
  final String tightCustomer, roomyCustomer, cashLimitCustomer;

  static Future<_Fx> seed({required bool postingUserHasOverride}) async {
    final db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    if ((await db.select(db.fiscalYears).get()).isEmpty) {
      final now = DateTime.now();
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
            name: '${now.year}',
            startDate: DateTime(now.year, 1, 1),
            endDate: DateTime(now.year, 12, 31),
            isClosed: const Value(false),
          ));
    }
    await db.setSetting('tax_rate', '16');
    final accounting = AccountingService(DriftAccountingRepository(db), _StubParties(),
        _RealisticTreasury(db), _StubProducts(), _StubInventory(), _StubSettings(), _StubAudit());

    Future<int> user(String name, {required bool override}) async {
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'rep1_$name', isSystemRole: const Value(false)));
      await grantSalesFlowPermissions(db, roleId);
      if (override) {
        final p = await (db.select(db.permissions)
              ..where((x) => x.code.equals(PermissionCodes.overrideCreditLimit)))
            .getSingle();
        await db.addPermissionToRole(roleId, p.id);
      }
      return db.createUser(
          username: 'rep1_$name', password: 'pw-$name-48151623', displayName: name, roleId: roleId);
    }

    final postingUserId = await user('poster', override: postingUserHasOverride);
    final approverId = await user('approver', override: true);
    final plainUserId = await user('plain', override: false);

    final repId = await db.into(db.employees).insert(EmployeesCompanion.insert(name: 'Rep A'));
    final vanId = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'Van A'));
    final safeId = await db.into(db.safes).insert(SafesCompanion.insert(name: 'Custody A'));
    Future<int> customer(String name, double limit) => db.into(db.parties).insert(
        PartiesCompanion.insert(
            name: name, isCustomer: const Value(true), creditLimit: Value(limit)));
    final tight = await customer('Tight', 10);
    final roomy = await customer('Roomy', 500);
    final noLimit = await customer('NoLimit', 0);
    final routeId = await db.saveDistributionRoute(
        name: 'Route A', repEmployeeId: repId, visitDays: const [1, 3]);
    for (final c in [tight, roomy, noLimit]) {
      await db.assignCustomerToRoute(customerId: c, routeId: routeId, at: DateTime(2020));
    }
    await db.saveRepResources(employeeId: repId, vanWarehouseId: vanId, custodySafeId: safeId);
    final bookId = await db.createVoucherBook(
        type: 'receipt', rangeFrom: 1, rangeTo: 50, prefix: 'Q-', holderEmployeeId: repId);
    final waterId = await db.insertProduct(ProductsCompanion.insert(
      code: 'W-1',
      name: 'Water',
      salePrice: const Value(2.5),
      costPrice: const Value(1.0),
      taxRate: const Value(16),
      trackInventory: const Value(true),
    ));
    final breadId = await db.insertProduct(ProductsCompanion.insert(
      code: 'B-1',
      name: 'Bread',
      salePrice: const Value(1.0),
      costPrice: const Value(0.4),
      trackInventory: const Value(true),
    ));
    await db.setProductTaxExempt(breadId, true);
    await db.adjustStock(
        productId: waterId, warehouseId: vanId, quantity: 50, type: 'purchase', unitCost: 1);
    await db.adjustStock(
        productId: breadId, warehouseId: vanId, quantity: 20, type: 'purchase', unitCost: 0.4);

    Future<String> gid(String table, int id) async {
      final row = await db
          .customSelect('SELECT global_id FROM $table WHERE id = ?', variables: [Variable<int>(id)])
          .getSingle();
      final existing = row.data['global_id'] as String?;
      if (existing != null && existing.isNotEmpty) return existing;
      final fresh = _uuid.v4();
      await db.customUpdate('UPDATE $table SET global_id = ? WHERE id = ?',
          variables: [Variable<String>(fresh), Variable<int>(id)]);
      return fresh;
    }

    return _Fx(
      db, accounting, postingUserId, approverId, plainUserId,
      await gid('employees', repId), await gid('sales_routes', routeId),
      await gid('warehouses', vanId), await gid('safes', safeId),
      await gid('voucher_books', bookId), await gid('products', waterId),
      await gid('products', breadId), await gid('parties', tight),
      await gid('parties', roomy), await gid('parties', noLimit),
    );
  }

  CloudSyncService service(http.Client client) => CloudSyncService(
        db: db,
        api: CloudLinkApi(
            const CloudLinkCredentials(baseUrl: 'http://fake', linkId: 'l', secret: 's'),
            client: client),
        accounting: accounting,
        postingUserId: postingUserId,
      );

  /// 4 × water @2.5 (16 %) + 1 × bread @1 (exempt) = 12.6, all on credit.
  Map<String, Object?> invoice(String number, {required double total, String? customer}) => {
        'kind': 'sales_invoice',
        'globalId': _uuid.v4(),
        'number': number,
        'date': DateTime.now().toUtc().toIso8601String(),
        'customerGlobalId': customer ?? tightCustomer,
        'repEmployeeGlobalId': rep,
        'routeGlobalId': route,
        'warehouseGlobalId': van,
        'safeGlobalId': safe,
        'subtotal': 11.0,
        'discount': 0.0,
        'tax': 1.6,
        'total': total,
        'paid': 0.0,
        'lines': [
          {'productGlobalId': water, 'quantity': 4, 'unitPrice': 2.5, 'discount': 0, 'taxRate': 16,
            'taxAmount': 1.6, 'total': 11.6},
          {'productGlobalId': bread, 'quantity': 1, 'unitPrice': 1, 'discount': 0, 'taxRate': 0,
            'taxAmount': 0, 'total': 1.0},
        ],
      };

  Map<String, Object?> collection(double amount) => {
        'kind': 'collection',
        'globalId': _uuid.v4(),
        'number': 'Q-7',
        'customerGlobalId': roomyCustomer,
        'repEmployeeGlobalId': rep,
        'routeGlobalId': route,
        'safeGlobalId': safe,
        'amount': amount,
        'bookGlobalId': book,
        'bookNumber': 7,
      };

  Map<String, Object?> visit() => {
        'kind': 'visit',
        'globalId': _uuid.v4(),
        'date': DateTime.now().toUtc().toIso8601String(),
        'customerGlobalId': roomyCustomer,
        'repEmployeeGlobalId': rep,
        'routeGlobalId': route,
        'outcome': 'no_sale',
        'noSaleReason': 'closed',
      };
}

/// In-memory cloud speaking the `/desktop/*` contract.
class _FakeCloud {
  final List<Map<String, Object?>> pending = [];
  final Map<String, String?> postedAcks = {};
  final Map<String, String> failedAcks = {};
  bool dropAcks = false;

  http.Client get client => MockClient((req) async {
        Map<String, Object?> body() => (jsonDecode(req.body) as Map).cast<String, Object?>();
        http.Response json(Object o) =>
            http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'});
        switch ('${req.method} ${req.url.path}') {
          case 'GET /desktop/documents/pending':
            return json({
              'documents': [
                for (final d in pending)
                  if (!postedAcks.containsKey(d['globalId'])) d,
              ],
            });
          case 'POST /desktop/documents/ack':
            final results = (body()['results'] as List).cast<Map>();
            if (!dropAcks) {
              for (final r in results) {
                if (r['status'] == 'posted') {
                  postedAcks[r['globalId'] as String] = r['desktopNumber'] as String?;
                } else {
                  failedAcks[r['globalId'] as String] = r['reason'] as String;
                }
              }
            }
            return json({
              'results': [for (final r in results) {'globalId': r['globalId'], 'status': 'ok'}],
            });
          case 'POST /desktop/master':
            return json({'applied': {}, 'skipped': []});
        }
        return http.Response('{"error":"not_found"}', 404);
      });
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #getPartyById) return Future<Null>.value(null);
    throw UnsupportedError('parties repo not used here');
  }
}

class _RealisticTreasury implements ITreasuryRepository {
  _RealisticTreasury(this.db);
  final AppDatabase db;

  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
      String referenceType, int referenceId) async {
    final rows = await (db.select(db.safeTransactions)
          ..where((t) =>
              t.referenceType.equals(referenceType) &
              t.referenceId.equals(referenceId) &
              t.transactionType.equals('receipt')))
        .get();
    final out = <Map<String, dynamic>>[];
    for (final r in rows) {
      final safe = await (db.select(db.safes)..where((s) => s.id.equals(r.safeId))).getSingle();
      final accountId = safe.linkedAccountId ??
          (await db.getAccountByCode(safe.safeType == 'bank' ? '1112' : '1111'))?.id;
      if (accountId != null) {
        out.add({'accountId': accountId, 'amount': r.amount, 'safeName': safe.name});
      }
    }
    return out;
  }

  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('treasury repo: ${inv.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('products not used here');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('inventory not used here');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('settings not used here');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('audit not used here');
}
