// Shared DSL for the HTTP e2e suite: a "device POS" (real orchestrator on the
// device DB, client mode, real interceptor -> real HTTP -> PG server) plus
// SQL probes on the PG server and invariants.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/shift_open_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pg_e2e/pg_world.dart' show PgWorld;
import '../helpers/shift_drawer_fixture.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/server_login_throttle.dart';
import 'pg_fleet.dart';

export 'package:picpos_erp/domain/repositories/sales_repository.dart';
export 'package:picpos_erp/domain/entities/cart_item_entity.dart';

/// Server-side SQL probes (PG).
extension ServerSql on PgFleet {
  Future<List<Map<String, dynamic>>> rows(String sql) async =>
      [for (final r in await serverDb.customSelect(sql).get()) r.data];

  Future<double> num1(String sql) async {
    final r = await rows(sql);
    final v = r.single.values.single;
    return v == null ? 0 : (v is num ? v.toDouble() : double.parse('$v'));
  }

  Future<int> count(String table, [String where = 'true']) async =>
      (await num1('SELECT count(*) FROM $table WHERE $where')).toInt();

  Future<Map<String, dynamic>?> invoiceByNumber(String no) async {
    final r = await rows(
        "SELECT * FROM sales_invoices WHERE invoice_number='$no' AND NOT is_deleted");
    return r.isEmpty ? null : r.single;
  }

  Future<double> stockOf(int productId) =>
      num1('SELECT current_stock FROM products WHERE id=$productId');

  /// Journal entries of a document (any reference spelling), with balance.
  Future<List<Map<String, dynamic>>> journalOf(
      List<String> refTypes, int refId) {
    final t = refTypes.map((e) => "'$e'").join(',');
    return rows('SELECT e.id, e.entry_number, '
        'coalesce(sum(l.debit),0) d, coalesce(sum(l.credit),0) c '
        'FROM journal_entries e LEFT JOIN journal_entry_lines l ON l.entry_id=e.id '
        'WHERE NOT e.is_deleted AND e.reference_type IN ($t) AND e.reference_id=$refId '
        'GROUP BY e.id, e.entry_number');
  }

  /// Global invariants on the PG server (journey 12 + after every journey).
  Future<void> checkInvariants({String ctx = ''}) async {
    final unbalanced = await rows(
        'SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id '
        'WHERE NOT e.is_deleted GROUP BY e.id HAVING abs(sum(l.debit)-sum(l.credit))>0.005');
    expect(unbalanced, isEmpty, reason: '$ctx: every journal entry balances');
    expect(
        await num1('SELECT coalesce(sum(debit)-sum(credit),0) FROM journal_entry_lines l '
            'JOIN journal_entries e ON e.id=l.entry_id WHERE NOT e.is_deleted'),
        closeTo(0, 0.005),
        reason: '$ctx: sum(debit)=sum(credit)');
    final dupNo = await rows('SELECT invoice_number FROM sales_invoices '
        'WHERE NOT is_deleted GROUP BY invoice_number HAVING count(*)>1');
    expect(dupNo, isEmpty, reason: '$ctx: sales invoice numbers unique');
    final dupJe = await rows(
        "SELECT reference_id FROM journal_entries WHERE NOT is_deleted AND reference_type IN ('sale','sales_invoice') "
        'GROUP BY reference_id HAVING count(*)>1');
    expect(dupJe, isEmpty, reason: '$ctx: one journal entry per sales invoice');
    final dupPj = await rows(
        "SELECT reference_id FROM journal_entries WHERE NOT is_deleted AND reference_type IN ('purchase','purchase_invoice') "
        'GROUP BY reference_id HAVING count(*)>1');
    expect(dupPj, isEmpty, reason: '$ctx: one journal entry per purchase invoice');
    final dupPn = await rows('SELECT invoice_number FROM purchase_invoices '
        'WHERE NOT is_deleted GROUP BY invoice_number HAVING count(*)>1');
    expect(dupPn, isEmpty, reason: '$ctx: purchase numbers unique');
    // stock vs movements: signed sum of movements == products.current_stock - opening
    final drift = await rows(
        'SELECT p.id, p.current_stock cs, '
        '(SELECT coalesce(sum(m.quantity),0) FROM stock_movements m WHERE m.product_id=p.id) mv '
        'FROM products p WHERE p.track_inventory');
    for (final r in drift) {
      expect((r['cs'] as num).toDouble(), closeTo((r['mv'] as num).toDouble(), 0.001),
          reason: '$ctx: product ${r['id']} stock == movements');
    }
  }
}

/// Every device shares 127.0.0.1, so the per-IP rate limiter / login throttle
/// (meant for ONE client IP) would punish the whole fleet. Reset them before a
/// login; this is a single-IP test artifact, not a product finding.
extension FleetLogin on PgFleet {
  Future<dynamic> signIn(FleetDevice d, String user, String pw) async {
    await quiesce();
    ApiRateLimiter.reset();
    ServerLoginThrottle.reset();
    return login(d, user, pw);
  }
}

/// Polls [probe] until it returns true (bounded) - for fire-and-forget writes.
Future<bool> eventually(Future<bool> Function() probe,
    {Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (await probe()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
  return probe();
}

/// A device's POS: the production orchestrator/repositories on the device DB.
class DevicePos {
  DevicePos(this.f, this.d, this.username) {
    container = PgWorld.services(d.db);
    addTearDown(container.dispose);
  }
  final PgFleet f;
  final FleetDevice d;
  final String username;
  late final ProviderContainer container;

  int get userId => f.userIds[username]!;

  SalesTransactionOrchestrator get sales => SalesTransactionOrchestrator(
      d.db, container.read(accountingServiceProvider));

  CartItemEntity line(int productId, String name, String code, double price,
          {double qty = 1}) =>
      CartItemEntity(
          productId: productId,
          productName: name,
          productCode: code,
          quantity: qty,
          unitPrice: price);

  CartItemEntity lineA({double qty = 1}) =>
      line(f.productA, 'صنف أ', 'HTTP-A', 100, qty: qty);
  CartItemEntity lineB({double qty = 1}) =>
      line(f.productB, 'صنف ب', 'HTTP-B', 50, qty: qty);

  String get password => username == 'cashier' ? kCashPw : kMgrPw;

  /// Switches the process to this device; after a switch the device signs in
  /// again (switching clears the in-memory session token, like an app restart).
  Future<void> on() async {
    await f.quiesce();
    // سباق مقيس (j11.2 ≈ 1/4): `hostIsolation` يحفظ الوضعَ العامّ عند أوّل طلبٍ
    // على الخادم ويستعيده عند آخره؛ فطلبٌ بدأ قبل تبديل الجهاز وانتهى بعده
    // يعيد وضعاً قديماً (server بلا interceptor) فيقع البيعُ «محلّياً» بلا رصيدٍ
    // على الجهاز («غير متوفر في أي مستودع»). الجهازُ النشطُ بوضعٍ server
    // وضعٌ فاسدٌ ⇒ نعيد تفعيله من جديد.
    final stale = f.isActive(d) && NetworkService.instance.mode == NetworkMode.server;
    if (stale) f.forgetActive();
    final switched = !f.isActive(d);
    await f.use(d);
    if (switched) await f.signIn(d, username, password);
    SyncInterceptor.currentUserId = userId;
  }

  Future<SaleResult> sell({
    List<CartItemEntity>? items,
    String method = 'cash',
    double? total,
    double? paid,
    double? cash,
    double? bank,
    int? customerId,
    double redeem = 0,
    bool preVerified = false,
    int? approver,
    String? globalId,
  }) async {
    await on();
    items ??= [lineA()];
    final t = total ?? items.fold<double>(0, (s, i) => s + i.quantity * i.unitPrice);
    final isCredit = method == 'credit';
    final p = paid ?? (isCredit ? 0 : t);
    return sales.completeSalesTransaction(SaleRequest(
      items: items,
      customerId: customerId ?? (isCredit ? f.customerId : null),
      warehouseId: f.warehouseId,
      userId: userId,
      branchId: f.branch1,
      paymentMethod: method,
      paidAmount: p,
      cashAmount: cash ?? (method == 'cash' ? p : 0),
      bankAmount: bank ?? (method == 'card' ? p : 0),
      cashSafeId: f.cashSafeId,
      bankSafeId: f.bankSafeId,
      taxEnabled: false,
      loyaltyRedeemValue: redeem,
      permissionsPreVerified: preVerified,
      approverUserId: approver,
      globalId: globalId,
    ));
  }

  Future<void> openShift({double opening = 0}) async {
    await on();
    await giveTill(f.serverDb, userId);
    await giveTill(d.db, userId);
    await openShiftAndSync(container.read(treasuryRepositoryProvider), userId,
        opening, branchId: f.branch1);
  }

  /// The server row of a sale this device just made, found by the invoice's
  /// GLOBAL id (never by number: the number may be re-assigned by the server).
  Future<Map<String, dynamic>?> serverRowOf(SaleResult r) async {
    final id = (r as SaleSuccess).invoiceId;
    final local = await (d.db.select(d.db.salesInvoices)
          ..where((s) => s.id.equals(id)))
        .getSingle();
    final rows = await f.rows("SELECT * FROM sales_invoices WHERE global_id='${local.globalId}'");
    return rows.isEmpty ? null : rows.single;
  }

  /// The number the DEVICE shows on the receipt (the local row's number).
  Future<String> localNumber(SaleResult r) async => (await (d.db.select(d.db.salesInvoices)
            ..where((s) => s.id.equals((r as SaleSuccess).invoiceId)))
          .getSingle())
      .invoiceNumber;

  Future<List<SyncOutboxItem>> outbox() => d.db.select(d.db.syncOutbox).get();
  Future<int> localInvoices() async =>
      (await d.db.select(d.db.salesInvoices).get()).length;
}

String failureOf(SaleResult r) => r is SaleFailure ? r.error : '';
