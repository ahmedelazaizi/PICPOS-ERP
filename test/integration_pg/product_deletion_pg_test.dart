// DEL-1 on PostgreSQL, plus the race only a real second connection can show.
@Tags(['pg'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/product_deletion.dart';

import '../integration/_support/product_deletion_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  tearDown(() => fixture.tearDown());

  Future<void> boot() async {
    fixture = await bootPgTestSchema();
    await fixture.db.customSelect('SELECT 1').get();
  }

  group('rule', () {
    productDeletionTests(() async {
      await boot();
      return fixture.db;
    });
  });

  test('a document being saved on another connection is waited for and seen',
      () async {
    await boot();
    final db = fixture.db;
    final w = await DeletionWorld.create(db);
    final id = await w.product();
    final other = openExtraPgConnection();
    addTearDown(other.close);
    await other.customSelect('SELECT 1').get();
    final otherWorld = DeletionWorld(other)
      ..userId = w.userId
      ..warehouseId = w.warehouseId
      ..partyId = w.partyId
      ..branchId = w.branchId;

    final written = Completer<void>();
    final commit = Completer<void>();
    final document = other.transaction(() async {
      await otherWorld.quotation('Q-RACE', id);
      written.complete();
      await commit.future;
    });
    await written.future;

    var answered = false;
    final refused = expectLater(
      db.deleteProduct(id).whenComplete(() => answered = true),
      throwsA(isA<ProductInUseException>()
          .having((e) => e.message, 'message', contains('Q-RACE'))),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(answered, isFalse, reason: 'the delete waits for the open document');

    commit.complete();
    await document;
    await refused;
    expect((await w.row(id)).deletedAt, isNull);
  });
}
