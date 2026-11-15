@Tags(['needs_postgres'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/document_sequence_allocator.dart';
import 'package:postgres/postgres.dart' as pg;
import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('two pooled application connections: document numbering', () {
    late AppDatabase a, b;
    setUpAll(() async {
      a = await freshPg();
      b = extraPg();
      addTearDown(b.close);
      await b.customSelect('SELECT 1').get();
      final pids = await Future.wait(
        [a, b].map(
          (db) => db.customSelect('SELECT pg_backend_pid() AS pid').getSingle(),
        ),
      );
      expect(pids[0].data['pid'], isNot(pids[1].data['pid']));
    });

    for (final spec in [
      (
        key: 'JE-2099',
        prefix: 'JE-2099-',
        table: 'journal_entries',
        column: 'entry_number',
        width: 5,
      ),
      (
        key: 'SO-',
        prefix: 'SO-',
        table: 'sales_orders',
        column: 'order_number',
        width: 5,
      ),
      (
        key: 'PO-',
        prefix: 'PO-',
        table: 'purchase_orders',
        column: 'order_number',
        width: 5,
      ),
      (
        key: 'Q-20990101-',
        prefix: 'Q-20990101-',
        table: 'quotations',
        column: 'quotation_number',
        width: 0,
      ),
      (
        key: 'BND',
        prefix: 'BND-',
        table: 'inventory_bonds',
        column: 'bond_number',
        width: 0,
      ),
    ]) {
      test(
        '${spec.table}: 32 concurrent allocations are unique and contiguous; rollback reuses number',
        () async {
          Future<String> alloc(AppDatabase db) => allocateDocumentNumber(
            db,
            prefix: spec.prefix,
            sequenceKey: spec.key,
            table: spec.table,
            column: spec.column,
            width: spec.width,
          );
          final issued = await Future.wait(
            List.generate(32, (i) => alloc(i.isEven ? a : b)),
          );
          expect(issued.toSet(), hasLength(32));
          final tails =
              issued
                  .map((n) => int.parse(n.substring(spec.prefix.length)))
                  .toList()
                ..sort();
          expect(tails, List.generate(32, (i) => i + 1));
          String? rolledBack;
          await expectLater(
            a.transaction(() async {
              rolledBack = await alloc(a);
              throw StateError('injected document insert failure');
            }),
            throwsStateError,
          );
          expect(
            await alloc(b),
            rolledBack,
            reason: 'Rolled-back allocation must not consume a number',
          );
        },
      );
    }

    test(
      'first-use race reaches ON CONFLICT simultaneously without 23505',
      () async {
        final gate = Completer<void>();
        var entered = 0;
        Future<int> seed() async {
          if (++entered == 2) gate.complete();
          await gate.future.timeout(const Duration(seconds: 10));
          return 0;
        }

        final numbers = await Future.wait(
          [a, b].map(
            (db) => allocateDocumentSequence(db, 'PG-FIRST-USE', seedMax: seed),
          ),
        );
        expect(
          entered,
          2,
          reason: 'Both sessions must have observed an absent sequence row',
        );
        expect(numbers.toSet(), {1, 2});
      },
    );

    test(
      'allocator respects FOR UPDATE held by another real session',
      () async {
        await allocateDocumentSequence(a, 'PG-LOCK', seedMax: () async => 0);
        final locker = await rawPg();
        addTearDown(locker.close);
        await locker.execute('BEGIN');
        await locker.execute(
          "SELECT 1 FROM document_sequences WHERE prefix='PG-LOCK' FOR UPDATE",
        );
        final pid =
            (await b.customSelect('SELECT pg_backend_pid() p').getSingle())
                .data['p'];
        var finished = false;
        final pending =
            allocateDocumentSequence(b, 'PG-LOCK', seedMax: () async => 0).then(
              (value) {
                finished = true;
                return value;
              },
            );
        // Observe the server's lock wait, not a scheduler-based timing guess.
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        var observed = false;
        try {
          while (DateTime.now().isBefore(deadline)) {
            await locker.execute('SELECT pg_stat_clear_snapshot()');
            final waiting = await locker.execute(
              'SELECT wait_event_type FROM pg_stat_activity WHERE pid=$pid',
            );
            if (waiting.single.single == 'Lock') {
              observed = true;
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          expect(
            observed,
            isTrue,
            reason: 'The second session must block on the sequence row lock',
          );
          expect(finished, isFalse);
        } finally {
          await locker.execute('ROLLBACK');
          expect(await pending, 2);
        }
      },
    );
  });

  test(
    'journal SQL failure rolls sale, inventory, cash and numbering back atomically',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final before = <double>[
        await w.scalar('SELECT count(*) FROM sales_invoices'),
        await w.scalar('SELECT count(*) FROM journal_entries'),
        await w.scalar('SELECT count(*) FROM stock_movements'),
        (await w.db.getProductById(w.product))!.currentStock,
        (await w.db.getSafeById(w.safe))!.balance,
      ];
      // Real PostgreSQL trigger fails at the persistence boundary, after invoice writes.
      await w.db.customStatement(
        r'''CREATE FUNCTION qa_fail_journal() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'QA injected journal write failure'; END; $$''',
      );
      await w.db.customStatement(
        'CREATE TRIGGER qa_fail_journal BEFORE INSERT ON journal_entries '
        'FOR EACH ROW EXECUTE FUNCTION qa_fail_journal()',
      );
      final result = await w.sell();
      expect(
        result.isFailure,
        isTrue,
        reason: 'A sale must not survive a failed journal write',
      );
      expect(
        result.errorMessage,
        contains('QA injected journal write failure'),
      );
      expect(<double>[
        await w.scalar('SELECT count(*) FROM sales_invoices'),
        await w.scalar('SELECT count(*) FROM journal_entries'),
        await w.scalar('SELECT count(*) FROM stock_movements'),
        (await w.db.getProductById(w.product))!.currentStock,
        (await w.db.getSafeById(w.safe))!.balance,
      ], before);
      await w.db.customStatement(
        'DROP TRIGGER qa_fail_journal ON journal_entries',
      );
      final success = await w.sell();
      expect(success.isSuccess, isTrue, reason: success.errorMessage);
      expect(
        (await w.db.getSalesInvoiceById(success.invoiceId!))!.invoiceNumber,
        'SINV-1',
      );
      await w.balanced();
    },
  );

  test(
    'nested SQL failure rolls back savepoint and leaves outer transaction usable',
    () async {
      final db = await freshPg();
      await db.transaction(() async {
        await db.setSetting('qa_outer', 'kept');
        await expectLater(
          db.transaction(() async {
            await db.setSetting('qa_inner', 'discarded');
            await db.customStatement('SELECT 1/0');
          }),
          throwsA(
            isA<pg.ServerException>().having(
              (e) => e.code,
              'SQLSTATE',
              '22012',
            ),
          ),
        );
        await db.setSetting('qa_after', 'kept');
      });
      expect(await db.getSettingValue('qa_outer'), 'kept');
      expect(await db.getSettingValue('qa_after'), 'kept');
      expect(await db.getSettingValue('qa_inner'), isNull);
    },
  );

  for (final rollbackOuter in [false, true]) {
    test(
      'four nested application transactions ${rollbackOuter ? 'roll back with outer failure' : 'commit together'}',
      () async {
        final db = await freshPg();
        Future<void> nested(int level) => db.transaction(() async {
          await db.setSetting('qa_level_$level', 'written');
          if (level < 4) await nested(level + 1);
          if (level == 1 && rollbackOuter) throw StateError('outer failure');
        });
        if (rollbackOuter) {
          await expectLater(nested(1), throwsStateError);
        } else {
          await nested(1);
        }
        final reader = extraPg();
        addTearDown(reader.close);
        for (var level = 1; level <= 4; level++) {
          expect(
            await reader.getSettingValue('qa_level_$level'),
            rollbackOuter ? isNull : 'written',
          );
        }
        expect(db.isInTransaction, isFalse);
      },
    );
  }

  test(
    'swallowed SQL error poisons PG transaction with 25P02 and rolls it back',
    () async {
      final db = await freshPg();
      await expectLater(
        db.transaction(() async {
          await db.setSetting('qa_poisoned', 'must roll back');
          try {
            await db.customStatement('SELECT 1/0');
          } on pg.ServerException catch (e) {
            expect(e.code, '22012');
          }
          await db.customSelect('SELECT 1').get();
        }),
        throwsA(
          isA<pg.ServerException>().having((e) => e.code, 'SQLSTATE', '25P02'),
        ),
      );
      expect(await db.getSettingValue('qa_poisoned'), isNull);
    },
  );

  test(
    '[DEFECT-038] loyalty optional lookup SQL failure must not poison enclosing application transaction',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final sale = await w.sell();
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      await w.db
          .into(w.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'PG loyalty',
              pointsPerUnit: 1,
              redemptionRate: .01,
            ),
          );
      // Missing ledger reproduces a failed pre-savepoint lookup; DDL is rolled back.
      await w.db.transaction(() async {
        await w.db.customStatement(
          'ALTER TABLE loyalty_transactions RENAME TO qa_hidden_loyalty_transactions',
        );
        await w.db.awardLoyaltyForSale(
          invoiceId: sale.invoiceId!,
          customerId: w.customer,
          total: 100,
          invoiceGlobalId: 'pg-poison-probe',
        );
        await w.db.setSetting('qa_loyalty_survived', 'yes');
        await w.db.customStatement(
          'ALTER TABLE qa_hidden_loyalty_transactions RENAME TO loyalty_transactions',
        );
      });
      expect(await w.db.getSettingValue('qa_loyalty_survived'), 'yes');
    },
  );
}
