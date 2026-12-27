// SYNC-001 (audit 2026-10-23): host-side client-schema handshake.
//  * a client that does not announce its schema (v195 and older) is served rows
//    WITHOUT the columns added after v195, so its upsert no longer fails and
//    silently drops the row;
//  * a client announcing >= v196 gets the full row;
//  * a client older than the supported minimum is refused with 426 (and the
//    client keeps its watermark);
//  * /api/health advertises the host schema and the minimum client schema.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';

void main() {
  late AppDatabase db;
  late ApiHandler handler;

  setUp(() async {
    db = AppDatabase.forTesting();
    handler = ApiHandler(db);
  });

  tearDown(() => db.close());

  Future<shelf.Response> pull(String table, {Map<String, String>? headers}) =>
      Future.value(handler.buildRouter().call(shelf.Request(
        'GET',
        Uri.parse('http://localhost/api/sync/pull?table=$table'),
        headers: headers,
        context: {ApiUserCtx.userIdKey: 1},
      )));

  Future<List<Map<String, dynamic>>> rowsOf(shelf.Response r) async {
    expect(r.statusCode, 200);
    final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
    return (body['rows'] as List).cast<Map<String, dynamic>>();
  }

  /// يُدرج عرض سعر بأعمدته الجديدة كلها (الـ11 المضافة في v201) خاماً.
  Future<void> seedQuotation() async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
      'INSERT INTO quotations (id, quotation_number, warehouse_id, user_id, '
      'quotation_date, global_id, last_modified_at, currency_id, '
      'exchange_rate, branch_id, prices_valid_until_expiry, '
      'prices_include_tax, rep_employee_id, customer_ref, cancel_reason, '
      'followup_status, cancelled_at, cancelled_by) '
      "VALUES (7001, 'Q-7001', 1, 1, 1700000000, 'q-gid-7001', 1700000001, "
      "1, 1.5, 1, 1, 0, 1, 'REF', 'why', 'sent', 1700000002, 1)",
    );
  }

  final v201Quotation =
      ClientSchemaGate.columnsAddedAt[201]!['quotations']!;

  test('no announced schema (legacy v195 client): v201 columns are withheld',
      () async {
    await seedQuotation();
    final rows = await rowsOf(await pull('quotations'));
    expect(rows, hasLength(1));
    for (final c in v201Quotation) {
      expect(rows.first.containsKey(c), isFalse,
          reason: 'a v195 client has no $c → its upsert would fail');
    }
    expect(rows.first['quotation_number'], 'Q-7001');
  });

  test('client announcing 200 is served WITHOUT the 11 quotation columns',
      () async {
    await seedQuotation();
    final rows = await rowsOf(await pull('quotations',
        headers: {ClientSchemaGate.headerName: '200'}));
    expect(v201Quotation, hasLength(11));
    expect(rows.first.keys.toSet().intersection(v201Quotation), isEmpty);
    expect(rows.first['global_id'], 'q-gid-7001');
  });

  test('client announcing the current schema receives every v201 column',
      () async {
    await seedQuotation();
    final rows = await rowsOf(await pull('quotations', headers: {
      ClientSchemaGate.headerName: '${db.schemaVersion}',
    }));
    expect(rows.first.keys.toSet().containsAll(v201Quotation), isTrue,
        reason: 'missing: '
            '${v201Quotation.difference(rows.first.keys.toSet())}');
    expect(rows.first['followup_status'], 'sent');
  });

  test('columnsAddedAt[201] is exactly the 38 added columns of kV201AddedColumns '
      '(minus user_branch_access.role_id; no new tables)', () {
    final gate = ClientSchemaGate.columnsAddedAt[201]!;
    expect(gate.values.fold<int>(0, (n, s) => n + s.length), 38);
    final fromSchema = <String, Set<String>>{
      for (final e in kV201AddedColumns.entries)
        if (e.key != 'user_branch_access')
          e.key: {for (final d in e.value) d.split(' ').first},
    };
    expect(gate, fromSchema);
    for (final t in const [
      'delivery_notes',
      'delivery_note_items',
      'user_branch_permissions',
      'user_branch_access',
    ]) {
      expect(gate.containsKey(t), isFalse, reason: '§10: $t is not stripped');
    }
    // 202 generation window (schema_202_design_v9 §4-ب check 22): the 202 key
    // joins on purpose; its content is pinned by schema_v202_columns_guard_test.
    // 203 likewise (schema_v203_columns_guard_test).
    expect(ClientSchemaGate.columnsAddedAt.keys, [201, 202, 203],
        reason: 'the v196 table_reservations.party_id entry is retired');
  });

  test('sales_orders / sales_order_items / sales_invoices / quotation_items: '
      'a 200 client never receives a 201-only column', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
        "INSERT INTO sales_orders (id, order_number, warehouse_id, "
        "order_date, global_id, last_modified_at, branch_id, cancel_reason) "
        "VALUES (7002, 'SO-7002', 1, 1700000000, 'so-gid', 1700000001, 1, 'x')");
    await db.customStatement(
        "INSERT INTO sales_order_items (id, order_id, product_id, quantity, "
        "unit_price, total, global_id, last_modified_at, invoiced_qty) "
        "VALUES (7003, 7002, 1, 2, 3, 6, 'soi-gid', 1700000001, 1.5)");
    final so = await rowsOf(await pull('sales_orders',
        headers: {ClientSchemaGate.headerName: '200'}));
    expect(so.single.keys.toSet().intersection(
        ClientSchemaGate.columnsAddedAt[201]!['sales_orders']!), isEmpty);
    final soi = await rowsOf(await pull('sales_order_items',
        headers: {ClientSchemaGate.headerName: '200'}));
    expect(soi.single.keys.toSet().intersection(
        ClientSchemaGate.columnsAddedAt[201]!['sales_order_items']!), isEmpty);
    final soNew = await rowsOf(await pull('sales_order_items', headers: {
      ClientSchemaGate.headerName: '${db.schemaVersion}',
    }));
    expect(soNew.single['invoiced_qty'], 1.5);
  });

  test('client older than the supported minimum is refused with 426',
      () async {
    final r = await pull('parties', headers: {
      ClientSchemaGate.headerName: '${ClientSchemaGate.minSupported - 1}',
    });
    expect(r.statusCode, 426);
    final body = jsonDecode(await r.readAsString()) as Map;
    expect(body['code'], 'client_upgrade_required');
    expect(body['minClientSchema'], ClientSchemaGate.minSupported);
  });

  test('health advertises schemaVersion and minClientSchema', () async {
    final r = await handler.buildRouter().call(
        shelf.Request('GET', Uri.parse('http://localhost/api/health')));
    final body = jsonDecode(await r.readAsString()) as Map;
    expect(body['schemaVersion'], db.schemaVersion);
    expect(body['minClientSchema'], ClientSchemaGate.minSupported);
  });

  test('unparseable header is treated as legacy, never as newest', () {
    expect(ClientSchemaGate.parse('abc'), ClientSchemaGate.legacySchema);
    expect(ClientSchemaGate.parse(null), ClientSchemaGate.legacySchema);
    expect(ClientSchemaGate.parse('196'), 196);
  });
}
