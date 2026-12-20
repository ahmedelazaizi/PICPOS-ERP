import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await (db.delete(db.safes)..where((s) => s.name.equals(kCentralSafeName))).go();
  });
  tearDown(() => db.close());

  test('DEFECT-371 creates central safe once, as the seeder does (no account link)', () async {
    await db.ensureCentralSafe();
    await db.ensureCentralSafe();
    final safes = await (db.select(db.safes)
          ..where((s) => s.name.equals(kCentralSafeName)))
        .get();
    expect(safes, hasLength(1));
    expect(safes.single.isDefault, isFalse);
    expect(safes.single.isSystemDefault, isTrue);
    expect(safes.single.linkedAccountId, isNull);
  });

  test('central safe cannot be deleted, renamed or disabled', () async {
    final id = await db.into(db.safes).insert(SafesCompanion.insert(
      name: kCentralSafeName,
      isDefault: const Value(false),
    ));
    final rejected = throwsA(predicate((e) => e.toString().contains(
        'الصندوق الرئيسي لا يُحذف ولا يُعاد تسميته')));
    await expectLater(db.deleteSafeById(id), rejected);
    await expectLater(db.updateSafeDetails(safeId: id, name: 'آخر'), rejected);
    await expectLater(db.toggleSafeActive(id, false), rejected);
  });

  test('inactive central safe is not duplicated', () async {
    await db.into(db.safes).insert(SafesCompanion.insert(
      name: kCentralSafeName,
      isActive: const Value(false),
    ));
    await db.ensureCentralSafe();
    final matches = await (db.select(db.safes)
          ..where((s) => s.name.equals(kCentralSafeName)))
        .get();
    expect(matches, hasLength(1));
    expect(matches.single.isActive, isFalse);
  });

  test('client and mirror never create central safe', () async {
    for (final mode in ['client', 'mirror']) {
      await db.setSetting('network_mode', mode);
      await db.ensureCentralSafe();
      expect(await db.getCentralSafe(), isNull);
    }
  });
}
