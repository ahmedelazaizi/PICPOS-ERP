import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_party_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('006: host rejects dual role before natural-key deduplication', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.insertParty(const PartiesCompanion(
      name: Value('عميل'), phone: Value('01012345678'),
      isCustomer: Value(true), isSupplier: Value(false),
    ));
    final handler = ApiPartyHandler(db, {});
    final response = await handler.postParty(Request(
      'POST', Uri.parse('http://localhost/api/parties'),
      context: {ApiUserCtx.userIdKey: 1},
      body: jsonEncode({'name': 'عميل', 'phone': '01012345678',
        'isCustomer': true, 'isSupplier': true}),
    ));
    expect(response.statusCode, 422);
    expect(await response.readAsString(),
        contains('أنشئ العميل والمورد كجهتين منفصلتين بالاسم نفسه'));
  });
}
