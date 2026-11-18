import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/payment_numbering.dart';

import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '[DEFECT-034] payment sequence preserves legacy numbers and isolates terminals',
    () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      Future<void> payment(String number) => q.db
          .into(q.db.payments)
          .insert(
            PaymentsCompanion.insert(
              paymentNumber: number,
              paymentDate: DateTime(2026),
              amount: 1,
              safeId: q.cashSafeId,
              paymentType: 'payment',
              paymentMethod: const Value('cash'),
            ),
          )
          .then((_) {});
      await payment('PAY1738000000000');
      await payment('PAY-7');
      expect(await allocatePaymentNumber(q.db), 'PAY-8');
      expect(await allocatePaymentNumber(q.db), 'PAY-9');
      final terminal7 = await allocatePaymentNumber(q.db, terminalId: 7);
      final terminal8 = await allocatePaymentNumber(q.db, terminalId: 8);
      expect(terminal7, 'T7-PAY-1');
      expect(terminal8, 'T8-PAY-1');
      expect(await allocatePaymentNumber(q.db, terminalId: 7), 'T7-PAY-2');
      expect(
        (await q.db.select(q.db.payments).get()).map((p) => p.paymentNumber),
        ['PAY1738000000000', 'PAY-7'],
      );
    },
  );

  test(
    '[DEFECT-034] failed allocation transaction does not consume a number',
    () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      await expectLater(
        q.db.transaction(() async {
          await allocatePaymentNumber(q.db);
          throw StateError('abort payment');
        }),
        throwsStateError,
      );
      expect(await allocatePaymentNumber(q.db), 'PAY-1');
    },
  );
}
