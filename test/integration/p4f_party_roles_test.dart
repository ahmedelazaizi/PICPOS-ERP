import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('002: new dual-role party is rejected', () async {
    await expectLater(
      db.insertParty(const PartiesCompanion(
        name: Value('طرف مزدوج'),
        isCustomer: Value(true),
        isSupplier: Value(true),
      )),
      throwsA(predicate((e) => e.toString().contains(
          'أنشئ العميل والمورد كجهتين منفصلتين بالاسم نفسه'))),
    );
    expect(await (db.select(db.parties)
          ..where((party) => party.name.equals('طرف مزدوج'))).get(), isEmpty);
  });

  test('003: legacy dual party can be edited but a customer cannot become dual',
      () async {
    final legacyId = await db.into(db.parties).insert(
      const PartiesCompanion(name: Value('قديم'), isCustomer: Value(true),
          isSupplier: Value(true)),
    );
    final legacy = (await db.getPartyById(legacyId))!;
    await db.updateParty(legacy.copyWith(name: 'قديم معدل'));
    expect((await db.getPartyById(legacyId))!.name, 'قديم معدل');
    final customerId = await db.insertParty(const PartiesCompanion(
        name: Value('عميل'), isCustomer: Value(true)));
    final customer = (await db.getPartyById(customerId))!;
    await expectLater(db.updateParty(customer.copyWith(isSupplier: true)),
        throwsA(isA<Exception>()));
    expect((await db.getPartyById(customerId))!.isSupplier, isFalse);
  });
}
