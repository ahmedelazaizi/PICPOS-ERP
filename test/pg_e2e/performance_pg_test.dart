@Tags(['needs_postgres'])
@Timeout(Duration(minutes: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:postgres/postgres.dart' as pg;
import 'pg_world.dart';

// Server-observed waits, sampled every 50 ms; not an assertion that shorter
// waits never occur. Counters are relative to each smoke test's own baseline.
class _LoadProbe {
  _LoadProbe(this.connection, this.beforeDeadlocks);
  final pg.Connection connection;
  final int beforeDeadlocks;
  Timer? timer;
  Future<void>? pending;
  bool sampling = false;
  int maxLockWaiters = 0;

  static Future<_LoadProbe> start() async {
    final c = await rawPg();
    addTearDown(c.close);
    final baseline =
        (await c.execute(
              'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()',
            )).single.single
            as int;
    final probe = _LoadProbe(c, baseline);
    probe.timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (probe.sampling) return;
      probe.sampling = true;
      probe.pending = probe.sample();
    });
    addTearDown(() async {
      probe.timer?.cancel();
      await probe.pending;
    });
    return probe;
  }

  Future<void> sample() async {
    try {
      final rows = await connection.execute(
        "SELECT count(*) FROM pg_stat_activity "
        "WHERE datname=current_database() AND wait_event_type='Lock'",
      );
      final count = rows.single.single as int;
      if (count > maxLockWaiters) maxLockWaiters = count;
    } finally {
      sampling = false;
    }
  }

  Future<String> finish() async {
    timer?.cancel();
    await pending;
    final after =
        (await connection.execute(
              'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()',
            )).single.single
            as int;
    return 'max_lock_waiters=$maxLockWaiters deadlock_delta=${after - beforeDeadlocks}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PG performance smoke: 1000 sequential sales then 50 real-session shift/sale writers',
    () async {
      final w = await PgWorld.seed(await freshPg(), stock: 5000);
      {
        final probe = await _LoadProbe.start();
        final watch = Stopwatch()..start();
        for (var i = 0; i < 1000; i++) {
          final sale = await w.sell();
          expect(
            sale.isSuccess,
            isTrue,
            reason: 'sale=$i ${sale.errorMessage}',
          );
          if ((i + 1) % 100 == 0) {
            // ignore: avoid_print
            print(
              'PG_PERF sequential_completed=${i + 1} elapsed_ms=${watch.elapsedMilliseconds}',
            );
          }
        }
        watch.stop();
        final observations = await probe.finish();
        // ignore: avoid_print
        print(
          'PG_PERF sequential_sales=1000 sequential_ms=${watch.elapsedMilliseconds} $observations',
        );
        expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 1000);
        expect((await w.db.getProductById(w.product))!.currentStock, 4000);
        expect(
          (await w.db.getSafeById(w.safe))!.balance,
          closeTo(100000, .005),
        );
        expect(
          await w.scalar(
            "SELECT count(*) FROM journal_entries WHERE reference_type IN ('sale','sales_invoice')",
          ),
          1000,
        );
        await w.balanced();
      }
      final actor = await (w.db.select(
        w.db.users,
      )..where((u) => u.id.equals(w.user))).getSingle();
      final users = <int>[];
      final safes = <int>[];
      for (var i = 0; i < 50; i++) {
        users.add(
          await w.db.createUser(
            username: 'pg_writer_$i',
            password: 'qa-writer-$i-only',
            displayName: 'PG writer $i',
            roleId: actor.roleId!,
          ),
        );
        // A physical drawer per cashier makes counted=100 valid at close.
        safes.add(
          await w.db.createSafeWithLinkedAccount(
            name: 'PG drawer $i',
            safeType: 'cash',
          ),
        );
      }
      final sessions = <AppDatabase>[w.db];
      for (var i = 1; i < 50; i++) {
        final db = extraPg();
        sessions.add(db);
        addTearDown(db.close);
      }
      final pids = await Future.wait(
        sessions.map(
          (db) async =>
              (await db
                      .customSelect('SELECT pg_backend_pid() AS pid')
                      .getSingle())
                  .data['pid'],
        ),
      );
      expect(
        pids.toSet(),
        hasLength(50),
        reason: 'Must be 50 server sessions, not 50 Futures on one executor',
      );
      final executors = sessions.map((db) {
        final services = PgWorld.services(db);
        addTearDown(services.dispose);
        return SalesTransactionOrchestrator(
          db,
          services.read(accountingServiceProvider),
        );
      }).toList();
      final probe = await _LoadProbe.start();
      final failures = <String>[];
      final watch = Stopwatch()..start();
      // Aggregate errors so every writer settles and all timings remain visible;
      // any error still fails the assertions, with no retries or skipped writer.
      final invoices = await Future.wait(
        List.generate(50, (i) async {
          try {
            final shift = await sessions[i].openShift(users[i], 0);
            final sale = await executors[i].completeSalesTransaction(
              SaleRequest(
                items: [w.line()],
                warehouseId: w.warehouse,
                userId: users[i],
                paymentMethod: 'cash',
                paidAmount: 100,
                cashAmount: 100,
                cashSafeId: safes[i],
                taxEnabled: false,
              ),
            );
            if (!sale.isSuccess) {
              failures.add('writer=$i ${sale.errorMessage}');
              return null;
            }
            await sessions[i].closeShiftWithAudit(shift, 100);
            return sale.invoiceId;
          } catch (e) {
            failures.add('writer=$i $e');
            return null;
          }
        }),
      );
      watch.stop();
      final observations = await probe.finish();
      // ignore: avoid_print
      print(
        'PG_PERF writers=50 sessions=${pids.toSet().length} concurrent_ms=${watch.elapsedMilliseconds} '
        'succeeded=${invoices.whereType<int>().length} $observations errors=$failures',
      );
      expect(
        failures,
        isEmpty,
        reason: 'Every real session must complete the application flow',
      );
      expect(invoices.whereType<int>().toSet(), hasLength(50));
      expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 1050);
      expect((await w.db.getProductById(w.product))!.currentStock, 3950);
      // Shift close transfers the takings to HQ: total safes, not just a till.
      expect(
        await w.scalar('SELECT sum(balance) FROM safes'),
        closeTo(105000, .005),
      );
      expect(
        await w.scalar("SELECT count(*) FROM shifts WHERE status='closed'"),
        50,
      );
      await w.balanced();
    },
  );
}
