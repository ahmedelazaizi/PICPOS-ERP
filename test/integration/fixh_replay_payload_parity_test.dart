// FIX-H (1): for one write, what the outbox replays is what the connected path
// sent. The main records the request, answers 503 (so the write is queued), then
// answers 200 to the replay; the two requests are compared.
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/approval/approval_proof_carrier.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Sent = ({String line, Map<String, dynamic> body, String? proof});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late AppDatabase db;
  late HttpServer server;
  late List<_Sent> seen;
  var down = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    seen = [];
    down = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach((req) async {
      final raw = await utf8.decoder.bind(req).join();
      final path = req.uri.path;
      if (req.method != 'GET' && !path.startsWith('/api/auth/')) {
        seen.add((
          line: '${req.method} $path',
          body: raw.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(raw) as Map<String, dynamic>,
          proof: req.headers.value('X-Approval-Proof'),
        ));
      }
      req.response
        ..statusCode = down ? 503 : 200
        ..headers.contentType = ContentType.json
        ..write(down
            ? '{"error":"busy"}'
            : '{"success":true,"serverId":7,"id":7,"shiftId":7}');
      await req.response.close();
    }));
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance.setServerAddress('http://127.0.0.1:${server.port}');
    ServerProxy.instance.setApiToken('tok');
  });

  tearDown(() async {
    ApprovalProofCarrier.instance.debugReset();
    await server.close(force: true);
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    await db.close();
  });

  test('every typed replay sends what the connected call sent', () async {
    final w = SyncInterceptor.instance!;
    // label -> the write. One method + path each, so the two requests pair up.
    final writes = <String, Future<Object?> Function()>{
      'expense': () => ClientWriteInterceptor.createExpense(
          amount: 12.375,
          category: 'supplier_payment',
          description: 'd',
          safeId: 1,
          userId: 1,
          costCenterId: 2,
          branchId: 3,
          globalId: 'g-exp',
          paperType: 'cheque'),
      'expense delete': () =>
          ClientWriteInterceptor.deleteExpense(5, reason: 'r'),
      'receipt': () => ClientWriteInterceptor.createReceipt(
          amount: 13.125,
          category: 'other',
          description: 'd',
          safeId: 1,
          userId: 1,
          branchId: 3,
          costCenterId: 2,
          linkedAccountId: 9,
          globalId: 'g-rcp',
          paperType: 'cheque'),
      'safe transaction': () => w.submitSafeTransaction(
          safeId: 1,
          transactionType: 'receipt',
          amount: 7.5,
          category: 'other',
          description: 'd',
          userId: 1,
          referenceType: 'x',
          referenceId: 4,
          globalId: 'g-safe-tx',
          voucherNumber: 'V-1',
          safeGlobalId: 'g-safe',
          costCenterId: 2,
          partyId: 11,
          partyGlobalId: 'g-party',
          currencyId: 2,
          exchangeRate: 0.708,
          foreignAmount: 10.593),
      'safe transfer': () => ClientWriteInterceptor.submitSafeTransfer(
          fromSafeId: 1, toSafeId: 2, amount: 3.5, userId: 1, description: 'd'),
      'category insert': () => ClientWriteInterceptor.createCategory(
          name: 'n',
          color: 'c',
          printerId: 1,
          iconName: 'i',
          isGlobal: false,
          branchIds: const [2, 3]),
      'category update': () => ClientWriteInterceptor.updateCategory(
          id: 4,
          name: 'n',
          color: 'c',
          isGlobal: false,
          branchIds: const [2]),
      'category delete': () =>
          ClientWriteInterceptor.deleteCategory(6, moveToCategoryId: 2),
      'user insert': () => w.createUser(
          username: 'u',
          password: 'Secret#123456',
          displayName: 'U',
          roleId: 2,
          branchIds: const [1],
          globalId: 'g-user',
          cardCode: 'CARD-9'),
      'user update': () =>
          ClientWriteInterceptor.updateUser(20, {'displayName': 'x'}),
      'user password': () =>
          ClientWriteInterceptor.updateUserPassword(21, 'Secret#123456'),
      'user pin': () => ClientWriteInterceptor.updateUserPin(22, '4321'),
      'region insert': () => w.createRegion(
          name: 'n', address: 'a', phone: 'p', costCenterId: 2),
      'region update': () => w.updateRegion(
          id: 3, name: 'n', address: 'a', phone: 'p', costCenterId: 2),
      'role insert': () =>
          w.createRole(name: 'n', description: 'd', isSystemRole: false),
      'role permissions': () => w.setRolePermissions(4, const ['a'],
          roleGlobalId: 'g-role', roleName: 'n'),
      'shift open': () => ClientWriteInterceptor.openShift(1, 50.125,
          branchId: 2, globalId: 'g-shift'),
      'stock adjust': () => ClientWriteInterceptor.adjustStock(
          productId: 1,
          warehouseId: 1,
          quantity: 2,
          type: 'in',
          notes: 'n',
          adjustmentEventGid: 'g-adj'),
      'stock transfer': () => ClientWriteInterceptor.submitStockTransfer(
          fromWarehouseId: 1,
          toWarehouseId: 2,
          items: const [
            {'productId': 1, 'quantity': 2}
          ],
          userId: 1,
          notes: 'n',
          globalId: 'g-stock'),
      'journal': () => w.submitJournalEntry(
          description: 'd',
          date: DateTime(2026, 12, 1),
          lines: const [
            {'accountId': 1, 'debit': 1.0, 'credit': 0.0},
            {'accountId': 2, 'debit': 0.0, 'credit': 1.0},
          ],
          referenceType: 'x',
          referenceId: 4,
          isAutoPosted: true,
          costCenterId: 2,
          branchId: 3,
          globalId: 'g-je'),
      'safe close': () => ClientWriteInterceptor.closeSafe(1,
          userId: 1,
          cashAmount: 4,
          bankAmount: 5,
          notes: 'n',
          closeEventGid: 'g-close'),
      'default safe': () =>
          ClientWriteInterceptor.submitSetDefaultSafe(safeId: 2),
      'branch delete': () => ClientWriteInterceptor.deleteBranch(8,
          reassignUsersToBranchId: 1),
      'region access': () =>
          ClientWriteInterceptor.setUserRegionAccess(1, const [2]),
      'paper renew': () => ClientWriteInterceptor.renewCommercialPaper(
          31, DateTime(2027, 1, 1),
          changedBy: 1, notes: 'n'),
      'paper endorse': () => ClientWriteInterceptor.endorseCommercialPaper(
          32, 4,
          changedBy: 1, notes: 'n'),
      'paper deposit': () => ClientWriteInterceptor.depositPaperForCollection(
          33, 2,
          changedBy: 1, notes: 'n'),
      'paper reissue': () => ClientWriteInterceptor.reissueCommercialPaper(
          34, 4,
          changedBy: 1, notes: 'n'),
      'paper status': () => ClientWriteInterceptor.updateCommercialPaperStatus(
          35, 'collected',
          changedBy: 1, notes: 'n', counterAccountId: 9),
      'quotation status': () =>
          w.updateQuotationStatus(41, 'accepted', convertedInvoiceId: 5),
      'quotation delete': () => w.deleteQuotation(42),
      'purchase order status': () =>
          w.updatePurchaseOrderStatus(43, 'approved'),
      'purchase order delete': () => w.deletePurchaseOrder(44),
      'sales order status': () =>
          w.updateSalesOrderStatus(45, 'cancelled', reason: 'r'),
      'sales order delete': () => w.deleteSalesOrder(46),
    };

    // The approval a manager gave travels with the write it approved.
    ApprovalProofCarrier.instance.hold('proof-1', permission: 'x');
    final sent = <String, _Sent>{};
    for (final e in writes.entries) {
      seen.clear();
      await e.value();
      expect(seen, isNotEmpty, reason: '${e.key}: nothing was sent');
      sent[e.key] = seen.first;
    }
    final rows = await db.select(db.syncOutbox).get();
    expect(rows, hasLength(writes.length), reason: 'every write is queued');

    // The proof is gone from memory by the time the link returns.
    ApprovalProofCarrier.instance.clear();
    down = false;
    seen = [];
    OfflineSyncWorker.instance.initialize(db);
    for (var i = 0; i < 100; i++) {
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      if ((await db.getPendingSyncItems(limit: 1)).isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // initialize() looks at the outbox once more a second later.
    await Future<void>.delayed(const Duration(milliseconds: 1300));

    Map<String, dynamic> clean(Map<String, dynamic> body) =>
        {...body}..remove('idempotency_key');
    final differs = <String>[];
    for (final e in sent.entries) {
      final replay = seen.where((s) => s.line == e.value.line).firstOrNull;
      if (replay == null) {
        differs.add('${e.key}: replay never sent ${e.value.line} '
            '(sent ${seen.map((s) => s.line).toSet()})');
        continue;
      }
      final a = clean(e.value.body), b = clean(replay.body);
      for (final k in {...a.keys, ...b.keys}) {
        // Stamped on the queued row for the host's user lookup; not a loss.
        if (k == 'createdByUsername' && !a.containsKey(k)) continue;
        if (jsonEncode(a[k]) != jsonEncode(b[k]) ||
            a.containsKey(k) != b.containsKey(k)) {
          differs.add('${e.key}: $k connected=${a[k]} replay=${b[k]}');
        }
      }
      if (e.value.proof != replay.proof) {
        differs.add('${e.key}: X-Approval-Proof connected=${e.value.proof} '
            'replay=${replay.proof}');
      }
    }
    expect(differs, isEmpty, reason: differs.join('\n'));
  });
}
