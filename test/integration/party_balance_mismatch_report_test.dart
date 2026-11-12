/// سجل تفاصيل PARTY-BALANCE-MISMATCH + تدقيق إعادة الاحتساب من الدفتر.
library;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

PartyBalanceMismatch _m(int id, double card, double gl) => PartyBalanceMismatch(
      partyId: id,
      partyName: 'P$id',
      isCustomer: true,
      isSupplier: false,
      cardBalance: card,
      glBalance: gl,
      delta: card - gl,
    );

void main() {
  test('describe: يذكر id والاسم والمخزَّن والدفتر والفرق', () {
    final s = describePartyBalanceMismatches([_m(7, 99, 0)]);
    expect(s, contains('id=7'));
    expect(s, contains('name="P7"'));
    expect(s, contains('stored=99.000'));
    expect(s, contains('ledger=0.000'));
    expect(s, contains('diff=99.000'));
  });

  test('describe: يُقصّ عند 20 ويُلحق +N more', () {
    final list = [for (var i = 1; i <= 25; i++) _m(i, 10, 0)];
    final s = describePartyBalanceMismatches(list);
    expect('id='.allMatches(s).length, 20);
    expect(s, endsWith('+5 more'));
    expect(describePartyBalanceMismatches(list.take(20).toList()),
        isNot(contains('more')));
  });

  test('إصلاح رصيد منحرف يكتب سجل نشاط تدقيق ويعيد الرصيد من الدفتر', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final account = await (db.select(db.accounts)
          ..where((a) => a.accountNature.equals('detail'))
          ..limit(1))
        .getSingle();
    final partyId = await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'طرف منحرف',
          accountId: Value(account.id),
          balance: const Value(99),
        ));
    final before = await db.getPartyBalanceMismatches();
    expect(before.single.partyId, partyId);

    final repaired = await db.recalculatePartyBalancesFromLedger(1);
    expect(repaired, 1);
    expect(await db.getPartyBalanceMismatches(), isEmpty);

    final logs = await (db.select(db.activityLogs)
          ..where((l) => l.entityType.equals('party_balance')))
        .get();
    expect(logs, hasLength(1));
    expect(logs.single.action, 'repair');
    expect(logs.single.newValue, contains('id=$partyId old=99.000 new=0.000'));

    // لا مزيد من الفروق → لا سجل إضافي
    expect(await db.recalculatePartyBalancesFromLedger(1), 0);
    final again = await (db.select(db.activityLogs)
          ..where((l) => l.entityType.equals('party_balance')))
        .get();
    expect(again, hasLength(1));
  });
}