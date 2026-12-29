// CON-AN (batch 2): reversing a POSTED sales return of shape (a) — an office
// form/draft return with no document — as ONE atomic operation. Scenario of
// SRET-3: sale of 3 items, phone return of item 3, then an office return of the
// same item 3 (the cap forbids it today, so the phone document is hidden while
// the office return is written and restored right after: a direct injection).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';

import '../scenarios/scenario_world.dart';

const _codes = ['4211', '2121', '111-00001', '1136', '5211', '4318', '6217'];

void main() {
  late ScenarioWorld w;
  late int approver, p1, p3, invoiceId, shiftId;
  late String sret1, sret3, phoneDocNumber;

  setUp(() async {
    w = await ScenarioWorld.create();
    approver = await _user(w, 'approver', [PermissionCodes.accountingJournalApprove]);
  });
  tearDown(() => w.dispose());

  Future<List<QueryRow>> q(String sql, [List<Variable> v = const []]) =>
      w.db.customSelect(sql, variables: v).get();
  Future<int> n(String table, [String where = '1=1']) async =>
      (await q('SELECT COUNT(*) AS n FROM $table WHERE $where')).single.read<int>('n');
  Future<Map<String, int>> counts() async => {
        for (final t in ['journal_entries', 'journal_entry_lines', 'stock_movements', 'activity_logs', 'safe_transactions'])
          t: await n(t),
      };
  Future<Map<String, double>> nets() async =>
      {for (final c in _codes) c: await w.accountNet(c)};

  /// Sale of 3 items (price 5 + 14% tax = 5.7 each, cost 4) → SRET-1 (item 1, office)
  /// → phone return of item 3 → SRET-N (item 3 again, office) → close the shift
  /// with [surplus] more cash than the system expects.
  Future<void> build({double surplus = 5.7}) async {
    p1 = await w.addProduct('RV-1', price: 5, cost: 4, stock: 10);
    final p2 = await w.addProduct('RV-2', price: 5, cost: 4, stock: 10);
    p3 = await w.addProduct('RV-3', price: 5, cost: 4, stock: 10);
    final sale = await w.sell(
        [w.line(p1, 1, 5), w.line(p2, 1, 5), w.line(p3, 1, 5)], tax: true, paid: 100);
    invoiceId = sale.invoiceId!;
    expect(await w.returnItems(invoiceId, p1, 1), isTrue);
    sret1 = await _lastVoucher(w);
    final orig = (await w.db.getSalesInvoiceById(invoiceId))!;
    final docId = await w.db.transaction(() async {
      final id = await w.db.createSalesInvoice(
        deferAutoPost: true, warehouseId: w.warehouseId, userId: w.userId,
        subtotal: 5, discount: 0, tax: 0, total: 5, paid: 5,
        paymentMethod: 'cash', saleType: 'return',
        notes: localReturnLinkNote(orig.id, originalGlobalId: orig.globalId),
        items: [SalesInvoiceItemsCompanion.insert(invoiceId: 0, productId: p3,
            quantity: 1, unitPrice: 5, total: 5, costPrice: const Value(4))],
      );
      await w.db.reverseAndPostReturnLeg(original: orig, returnId: id);
      return id;
    });
    phoneDocNumber = (await q('SELECT invoice_number AS v FROM sales_invoices WHERE id = ?',
            [Variable<int>(docId)])).single.read<String>('v');
    await w.db.customStatement('UPDATE sales_invoices SET is_deleted = 1 WHERE id = $docId');
    expect(await w.returnItems(invoiceId, p3, 1), isTrue); // the over-return
    await w.db.customStatement('UPDATE sales_invoices SET is_deleted = 0 WHERE id = $docId');
    sret3 = await _lastVoucher(w);
    expect(await w.db.getReturnedBaseQtyByProduct(invoiceId), {p1: 1.0, p3: 2.0});
    shiftId = (await w.db.select(w.db.shifts).get()).single.id;
    await w.db.customStatement('UPDATE products SET cost_price = 9'); // today's cost differs
    await w.db.closeShiftWithAudit(shiftId, (await w.safeBalance()) + surplus);
  }

  ReturnReversalRequest req(String voucher,
          {ReturnReversalCashSide side = ReturnReversalCashSide.shiftSurplus,
          String reason = 'إرجاع زائد سمح به خلل حد الكمية',
          int? by, int? exec}) =>
      ReturnReversalRequest(
        originalInvoiceId: invoiceId, returnVoucher: voucher, cashSide: side,
        reason: reason, executedBy: exec ?? w.userId, approvedBy: by ?? approver,
        shiftId: shiftId, evidence: 'الوردية فُتحت برصيد 0');
  SalesReturnReversalService svc({Future<void> Function()? hook}) =>
      SalesReturnReversalService(w.db, debugAfterStockWrite: hook);

  test('SRET-3: reverse(option d) = mirror R1 + R2 on 4318 + -1 at historical cost', () async {
    await build();
    final before = await nets();
    final stockBefore = await w.stock(p3), safeBefore = await w.safeBalance();
    final orig = (await q("SELECT id, global_id FROM journal_entries WHERE global_id LIKE 'je-saleret-%-post' AND reference_id = $invoiceId ORDER BY id"))
        .map((r) => r.read<int>('id')).toList();
    final res = await svc().reverse(req(sret3));

    final r1 = await _lines(w, res.mirrorEntryId), r2 = await _lines(w, res.cashEntryId);
    final src = await _lines(w, orig[1]); // SRET-3's own posting (SRET-1 is [0])
    expect(r1.length, src.length);
    for (var i = 0; i < src.length; i++) {
      expect(r1[i], (acc: src[i].acc, d: src[i].c, c: src[i].d), reason: 'line $i is a literal mirror');
    }
    expect(r2, [(acc: '4318', d: 5.7, c: 0.0), (acc: '111-00001', d: 0.0, c: 5.7)]);
    final after = await nets();
    // Expected vs actual deltas (design §5.2): contra-revenue/tax/stock legs reversed, cash and
    // safe unchanged, the over-booked surplus 4318 down by 5, item 3 stock 1 lower.
    final expected = {'4211': -5.0, '2121': -0.7, '111-00001': 0.0, '1136': -4.0, '5211': 4.0, '4318': 5.7, '6217': 0.0};
    for (final c in _codes) {
      expect(after[c]! - before[c]!, closeTo(expected[c]!, 0.0005), reason: 'account $c');
    }
    expect(await w.safeBalance(), closeTo(safeBefore, 0.0005));
    expect(await w.stock(p3), stockBefore - 1);
    final mv = (await q("SELECT * FROM stock_movements WHERE movement_type = 'return_cancel'")).single;
    expect([mv.read<double>('quantity'), mv.read<double>('unit_cost'), mv.read<String>('reference_type'), mv.read<int>('reference_id')],
        [-1.0, 4.0, 'return_cancel', invoiceId], reason: 'historical cost 4, never today\'s 9; ref = original');
    expect(mv.read<String>('reverses_movement_global_id'), isNotEmpty);
    expect(await w.db.getReturnedBaseQtyByProduct(invoiceId), {p1: 1.0, p3: 1.0});
    expect(await n('journal_entries', "reference_type = 'adjustment'"), 0);
    expect(await w.unbalancedEntries(), isEmpty);
    // The original is untouched, and the audit trail is complete.
    expect(await n('journal_entries', 'id = ${orig[1]} AND is_posted = 1 AND is_deleted = 0'), 1);
    final je = (await q('SELECT created_by, approved_by, approved_at, reference, description FROM journal_entries WHERE id = ?',
        [Variable<int>(res.mirrorEntryId)])).single;
    expect([je.read<int>('created_by'), je.read<int>('approved_by')], [w.userId, approver]);
    expect(je.read<int?>('approved_at'), isNotNull);
    expect(je.read<String>('reference'), startsWith('$sret3|'));
    final log = (await q("SELECT user_id, entity_id, description, new_value FROM activity_logs WHERE action = 'sales_return_reversed'")).single;
    expect(log.read<int>('user_id'), w.userId);
    expect(log.read<String>('new_value'), allOf(contains('"reason"'), contains('"approvedBy":$approver'), contains(sret3), contains('evidence')));
  });

  test('second attempt throws explicitly and changes no count', () async {
    await build();
    await svc().reverse(req(sret3));
    final before = await counts(), stock = await w.stock(p3), safe = await w.safeBalance();
    await expectLater(svc().reverse(req(sret3)), throwsA(isA<ReturnAlreadyReversedException>()));
    expect(await counts(), before);
    expect(await w.stock(p3), stock);
    expect(await w.safeBalance(), safe);
  });

  test('targets the exact voucher, not the latest return', () async {
    await build(surplus: 10);
    final res = await svc().reverse(req(sret1, side: ReturnReversalCashSide.operatingLoss));
    final mv = (await q('SELECT product_id FROM stock_movements WHERE id = ?', [Variable<int>(res.movementIds.single)])).single;
    expect(mv.read<int>('product_id'), p1);
    expect(await w.db.getReturnedBaseQtyByProduct(invoiceId), {p3: 2.0});
    expect(await w.accountNet('6217'), closeTo(5.7, 0.0005), reason: 'option c: loss account');
    expect(await w.accountNet('4318'), closeTo(-10, 0.0005), reason: 'surplus untouched by option c');
  });

  test('option d never exceeds the recorded shift surplus', () async {
    await build(surplus: 2);
    final before = await counts();
    await expectLater(svc().reverse(req(sret3)), throwsA(isA<ReturnReversalSurplusExceededException>()));
    expect(await counts(), before);
  });

  test('a partially consumed surplus is not reused (cumulative cap)', () async {
    await build(surplus: 5.7);
    await svc().reverse(req(sret3));
    await expectLater(svc().reverse(req(sret1)), throwsA(isA<ReturnReversalSurplusExceededException>()));
  });

  test('atomicity: a failure after the stock write leaves zero new rows', () async {
    await build();
    final before = await counts(), nets0 = await nets(), stock = await w.stock(p3);
    await expectLater(svc(hook: () async => throw StateError('boom')).reverse(req(sret3)), throwsStateError);
    expect(await counts(), before);
    expect(await nets(), nets0);
    expect(await w.stock(p3), stock);
    expect(await n('stock_movements', 'reverses_movement_global_id IS NOT NULL'), 0);
    await svc().reverse(req(sret3)); // and the retry works: nothing half-written blocks it
  });

  test('rejections write nothing', () async {
    await build();
    final nobody = await _user(w, 'nobody', []);
    final before = await counts();
    for (final bad in [
      req(sret3, by: nobody),
      req(sret3, by: w.userId),
      req(sret3, reason: '  '),
      req(sret3, exec: nobody),
    ]) {
      await expectLater(svc().reverse(bad), throwsA(isA<ReturnReversalException>()));
    }
    expect(await counts(), before);
  });

  test('source guard: the stock write never posts a settlement journal', () {
    final src = File('lib/services/returns/sales_return_reversal_service.dart')
        .readAsStringSync();
    // 'return_cancel', or the recipe materials consumed again.
    expect(src, contains('type: _db.undoneMovementType(m)'));
    expect(src, contains('postAdjustmentJournal: false'));
  });

  test('shape (b) phone return document is "not supported yet"', () async {
    await build();
    await expectLater(svc().reverse(req(phoneDocNumber)),
        throwsA(isA<ReturnReversalUnsupportedException>().having((e) => e.message, 'message', contains('غير مدعوم بعد'))));
  });
}

typedef _Line = ({String acc, double d, double c});

Future<List<_Line>> _lines(ScenarioWorld w, int entryId) async => [
      for (final r in await w.db.customSelect(
          'SELECT a.code AS code, l.debit AS d, l.credit AS c FROM journal_entry_lines l '
          'JOIN accounts a ON a.id = l.account_id WHERE l.entry_id = ? ORDER BY l.id',
          variables: [Variable<int>(entryId)]).get())
        (acc: r.read<String>('code'), d: r.read<double>('d'), c: r.read<double>('c')),
    ];

Future<String> _lastVoucher(ScenarioWorld w) async => (await w.db.customSelect(
        "SELECT voucher_number AS v FROM safe_transactions WHERE reference_type = 'sales_return' ORDER BY id DESC LIMIT 1")
    .getSingle()).read<String>('v');

Future<int> _user(ScenarioWorld w, String name, List<String> codes) async {
  final role = await w.db.into(w.db.roles)
      .insert(RolesCompanion.insert(name: 'rv-$name', isSystemRole: const Value(false)));
  for (final c in codes) {
    final p = await (w.db.select(w.db.permissions)..where((x) => x.code.equals(c))).getSingle();
    await w.db.addPermissionToRole(role, p.id);
  }
  return w.db.createUser(username: 'rv_$name', password: 'rv-pw-$name-9', displayName: name, roleId: role);
}
