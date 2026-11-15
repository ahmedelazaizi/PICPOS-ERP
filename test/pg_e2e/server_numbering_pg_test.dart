@Tags(['needs_postgres'])
library;

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'server rejects inconsistent empty sale and numbers valid colliding client sales idempotently',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final branch = (await w.db.getWarehouseById(w.warehouse))!.branchId!;
      await (w.db.update(w.db.branches)..where((b) => b.id.equals(branch)))
          .write(const BranchesCompanion(code: Value('PGQA')));
      final handler = ApiSalesHandler(w.db, {});
      Future<({int status, Map<String, dynamic> body})> post(
        String gid, {
        bool empty = false,
      }) async {
        final response = await handler.postSale(
          Request(
            'POST',
            Uri.parse('http://localhost/api/sales'),
            context: {ApiUserCtx.userIdKey: w.user},
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'globalId': gid,
              'invoiceNumber': 'POS-1',
              'clientIpSuffix': 'CL',
              'branchId': branch,
              'warehouseId': w.warehouse,
              'userId': w.user,
              'subtotal': 100.0,
              'total': 100.0,
              'paid': 100.0,
              'paymentMethod': 'cash',
              'cashSafeId': w.safe,
              'items': empty
                  ? []
                  : [
                      {
                        'productId': w.product,
                        'quantity': 1.0,
                        'unitPrice': 100.0,
                        'total': 100.0,
                        'costPrice': 60.0,
                      },
                    ],
            }),
          ),
        );
        return (
          status: response.statusCode,
          body: (jsonDecode(await response.readAsString()) as Map)
              .cast<String, dynamic>(),
        );
      }

      final invalid = await post('pg-invalid', empty: true);
      // ignore: avoid_print
      print(
        'PG_OLD_FIXTURE_EMPTY_ITEMS status=${invalid.status} body=${invalid.body}',
      );
      expect(
        invalid.status,
        422,
        reason: '100 total cannot be supported by zero lines',
      );
      expect(invalid.body['code'], 'totals_mismatch');
      // DEFECT-039: UTF-8 JSON must preserve the Arabic source text.
      expect(invalid.body['message'],
          'تغيرت أسعار أو ضرائب السلة. أعد المعاينة ثم أعد المحاولة.');
      final a = await post('pg-valid-A');
      final b = await post('pg-valid-B');
      expect(a.status, 200, reason: '${a.body}');
      expect(b.status, 200, reason: '${b.body}');
      expect(a.body['invoiceNumber'], 'PGQA-POS-1');
      expect(b.body['invoiceNumber'], 'PGQA-POS-2');
      final retry = await post('pg-valid-B');
      expect(retry.status, 200, reason: '${retry.body}');
      expect(retry.body['duplicate'], isTrue);
      expect(retry.body['serverId'], b.body['serverId']);
      expect(retry.body['invoiceNumber'], b.body['invoiceNumber']);
      expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 2);
      await w.balanced();
    },
  );
}
