// FYA-D / d7 on PostgreSQL (disposable container, temporary database only):
// the same cases as test/unit/fiscal_activation/fiscal_year_pending_test.dart.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../unit/fiscal_activation/fy_pending_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  late AppDatabase db;
  late int userId;

  setUpAll(() async {
    fx = await bootPgTestSchema();
    db = fx.db;
    await db.customSelect('SELECT 1').get();
    userId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingleOrNull())
        ?.id ??
        (await (db.select(db.users)..limit(1)).get()).first.id;
  });
  tearDownAll(() async => fx.tearDown());

  definePendingCases('PostgreSQL', () => db, () => userId);
}
