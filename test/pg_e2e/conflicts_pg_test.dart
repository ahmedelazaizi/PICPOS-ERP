@Tags(['needs_postgres'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_error_classifier.dart';
import 'package:postgres/postgres.dart' as pg;
import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real 40001 serialization conflict is classified as retryable busy',
    () async {
      final a = await rawPg();
      final b = await rawPg();
      addTearDown(a.close);
      addTearDown(b.close);
      await a.execute(
        'CREATE TABLE qa_serialization (id integer PRIMARY KEY, n integer NOT NULL)',
      );
      addTearDown(() => a.execute('DROP TABLE qa_serialization'));
      await a.execute('INSERT INTO qa_serialization VALUES (1,0)');
      await a.execute('BEGIN ISOLATION LEVEL REPEATABLE READ');
      try {
        await a.execute('SELECT * FROM qa_serialization');
        await b.execute('UPDATE qa_serialization SET n=n+1 WHERE id=1');
        Object? conflict;
        try {
          await a.execute('UPDATE qa_serialization SET n=n+1 WHERE id=1');
        } catch (e) {
          conflict = e;
        }
        expect(
          conflict,
          isA<pg.ServerException>().having((e) => e.code, 'SQLSTATE', '40001'),
        );
        expect(classifyWhFailure(conflict!).code, 'busy');
        expect(classifyWhFailure(conflict).status, 503);
        // ignore: avoid_print
        print('PG_CONFLICT SQLSTATE=40001 classified=503/busy');
      } finally {
        await a.execute('ROLLBACK');
      }
    },
  );

  test('real 40P01 deadlock victim is classified as retryable busy', () async {
    final a = await rawPg();
    final b = await rawPg();
    addTearDown(a.close);
    addTearDown(b.close);
    await a.execute(
      'CREATE TABLE qa_deadlock (id integer PRIMARY KEY, n integer NOT NULL)',
    );
    addTearDown(() => a.execute('DROP TABLE qa_deadlock'));
    await a.execute('INSERT INTO qa_deadlock VALUES (1,0),(2,0)');
    await a.execute('BEGIN');
    await b.execute('BEGIN');
    await a.execute('UPDATE qa_deadlock SET n=n+1 WHERE id=1');
    await b.execute('UPDATE qa_deadlock SET n=n+1 WHERE id=2');
    Future<Object?> update(pg.Connection c, int row) async {
      try {
        await c.execute('UPDATE qa_deadlock SET n=n+1 WHERE id=$row');
        return null;
      } catch (e) {
        return e;
      } finally {
        await c.execute('ROLLBACK');
      }
    }

    final errors = (await Future.wait([
      update(a, 2),
      update(b, 1),
    ])).whereType<pg.ServerException>().toList();
    expect(errors, hasLength(1));
    expect(errors.single.code, '40P01');
    expect(classifyWhFailure(errors.single).code, 'busy');
    expect(classifyWhFailure(errors.single).status, 503);
    // ignore: avoid_print
    print('PG_CONFLICT SQLSTATE=40P01 classified=503/busy');
  });
}
