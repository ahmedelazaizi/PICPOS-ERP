// URG-1 (م-ح-20): «لا رصيد بلا قيد». رصيد افتتاحي غير صفري بلا ربط الأرباح
// المحتجزة ⇒ رفض الحفظ برسالة عربية؛ الربط موجود ⇒ يُحفظ ويُنشأ القيد كما كان.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

const _msg = 'تعذّر حفظ الرصيد الافتتاحي: ربط حساب الأرباح المحتجزة غير مضبوط. '
    'اضبط ربط الحسابات ثم أعد المحاولة';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
  });
  tearDown(() => db.close());

  /// يزيل الربط والحساب الافتراضي 313 معاً ⇒ getAccountByPurpose يعيد null.
  Future<void> removeRetainedEarnings() async {
    await db.customStatement(
        "DELETE FROM account_mappings WHERE purpose = 'retained_earnings'");
    await db.customStatement("DELETE FROM accounts WHERE code = '313'");
    expect(await db.getAccountByPurpose('retained_earnings'), isNull);
  }

  Future<int> partyCount() async => (await db.customSelect(
          'SELECT COUNT(*) AS c FROM parties').getSingle())
      .read<int>('c');
  Future<int> openingJeCount() async => (await db.customSelect(
          "SELECT COUNT(*) AS c FROM journal_entries WHERE reference_type = 'party_opening_balance'")
          .getSingle())
      .read<int>('c');

  PartiesCompanion customer(double balance, {String name = 'عميل'}) =>
      PartiesCompanion(
        name: Value(name),
        isCustomer: const Value(true),
        isSupplier: const Value(false),
        balance: Value(balance),
      );

  test('الربط مفقود + رصيد افتتاحي ⇒ رفض برسالة عربية ولا يُحفظ شيء (عميل)',
      () async {
    await removeRetainedEarnings();
    final parties0 = await partyCount();
    final accounts0 = (await db.select(db.accounts).get()).length;
    await expectLater(
      db.insertParty(customer(500)),
      throwsA(isA<PartyOpeningBalanceMappingMissing>()
          .having((e) => e.toString(), 'message', _msg)),
    );
    expect(await partyCount(), parties0, reason: 'لا طرف');
    expect((await db.select(db.accounts).get()).length, accounts0,
        reason: 'لا حساب فرعي يتيم');
    expect(await openingJeCount(), 0);
  });

  test('الربط مفقود + رصيد مورد سالب أيضاً مرفوض', () async {
    await removeRetainedEarnings();
    final before = await partyCount();
    await expectLater(
      db.insertParty(const PartiesCompanion(
        name: Value('مورد'),
        isCustomer: Value(false),
        isSupplier: Value(true),
        balance: Value(-300),
      )),
      throwsA(isA<PartyOpeningBalanceMappingMissing>()),
    );
    expect(await partyCount(), before);
  });

  test('الربط موجود ⇒ يُحفظ الرصيد وينشأ القيد كما اليوم', () async {
    final id = await db.insertParty(customer(500));
    final p = await db.getPartyById(id);
    expect(p!.balance, 500);
    expect(p.accountId, isNotNull);
    expect(await openingJeCount(), 1);
    final lines = await db
        .customSelect(
            'SELECT SUM(debit) AS d, SUM(credit) AS c FROM journal_entry_lines '
            "WHERE entry_id IN (SELECT id FROM journal_entries WHERE reference_type = 'party_opening_balance')")
        .getSingle();
    expect(lines.read<double>('d'), 500);
    expect(lines.read<double>('c'), 500);
  });

  test('طرف بلا رصيد افتتاحي ⇒ لا تغيير حتى لو غاب الربط', () async {
    await removeRetainedEarnings();
    final id = await db.insertParty(customer(0, name: 'بلا رصيد'));
    expect((await db.getPartyById(id))!.accountId, isNotNull);
    final id2 = await db.insertParty(const PartiesCompanion(
      name: Value('بلا قيمة'),
      isCustomer: Value(true),
      isSupplier: Value(false),
    ));
    expect(id2, isNot(id));
    expect(await openingJeCount(), 0);
  });

  test('الربط موجود عبر صفّ account_mappings صريح (بلا 313 الافتراضي) ⇒ يُحفظ',
      () async {
    final target = (await db.getAccountByCode('313'))!;
    await db.customStatement(
        "DELETE FROM account_mappings WHERE purpose = 'retained_earnings'");
    await db.into(db.accountMappings).insert(AccountMappingsCompanion.insert(
        purpose: 'retained_earnings', accountId: target.id));
    final id = await db.insertParty(customer(40));
    expect((await db.getPartyById(id))!.balance, 40);
    expect(await openingJeCount(), 1);
  });
}
