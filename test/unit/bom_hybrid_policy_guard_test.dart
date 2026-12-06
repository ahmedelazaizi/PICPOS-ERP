// DEFECT-223 guard: the hybrid depletion policy `prefer_finished_stock` can
// no longer be saved together with `autoDepleteOnSale = true` through
// `createBOM` / `updateBOM`. Column default, parameter default and the
// `always_auto_deplete` path stay exactly as they were.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int finishedId;
  late int rawId;

  setUp(() async {
    db = AppDatabase.forTesting();
    finishedId = await db.insertProduct(ProductsCompanion.insert(
      code: 'HG-FIN',
      name: 'تام',
      costPrice: const Value(10.0),
      trackInventory: const Value(true),
    ));
    rawId = await db.insertProduct(ProductsCompanion.insert(
      code: 'HG-RAW',
      name: 'خام',
      costPrice: const Value(2.0),
      trackInventory: const Value(true),
    ));
  });

  tearDown(() => db.close());

  List<Map<String, dynamic>> comps() => [
        {'rawMaterialId': rawId, 'quantity': 1.0, 'wastagePercent': 0.0},
      ];

  Future<int> bomCount() async =>
      (await db.select(db.billOfMaterials).get()).length;

  Future<int> createPlain(String code) => db.createBOM(
        finishedProductId: finishedId,
        bomCode: code,
        components: comps(),
      );

  Future<void> expectRejected(Future<Object?> Function() body) async {
    Object? caught;
    try {
      await body();
    } catch (e) {
      caught = e;
    }
    expect(caught, isA<InvalidPolicyException>());
    final msg = (caught as InvalidPolicyException).message;
    expect(msg, contains('always_auto_deplete'));
    expect(msg, contains('DEFECT-223'));
  }

  group('createBOM', () {
    test('rejects auto-deplete + explicit prefer_finished_stock', () async {
      await expectRejected(() => db.createBOM(
            finishedProductId: finishedId,
            bomCode: 'HG-1',
            components: comps(),
            autoDepleteOnSale: true,
            depletionPolicy: 'prefer_finished_stock',
          ));
      expect(await bomCount(), 0, reason: 'nothing may be stored');
    });

    test('rejects auto-deplete with the parameter default policy', () async {
      await expectRejected(() => db.createBOM(
            finishedProductId: finishedId,
            bomCode: 'HG-2',
            components: comps(),
            autoDepleteOnSale: true,
          ));
      expect(await bomCount(), 0);
    });

    test('regression: always_auto_deplete + auto-deplete is saved', () async {
      final id = await db.createBOM(
        finishedProductId: finishedId,
        bomCode: 'HG-3',
        components: comps(),
        autoDepleteOnSale: true,
        depletionPolicy: 'always_auto_deplete',
      );
      final bom = await db.getBOM(id);
      expect(bom!.autoDepleteOnSale, isTrue);
      expect(bom.depletionPolicy, 'always_auto_deplete');
    });

    test('regression: defaults (auto off, hybrid default) untouched',
        () async {
      final id = await createPlain('HG-4');
      final bom = await db.getBOM(id);
      expect(bom!.autoDepleteOnSale, isFalse);
      expect(bom.depletionPolicy, 'prefer_finished_stock');
    });
  });

  group('updateBOM', () {
    Future<void> update(int id,
            {bool? auto, String? policy, bool? active}) =>
        db.updateBOM(
          bomId: id,
          finishedProductId: finishedId,
          bomCode: 'HG-U',
          components: comps(),
          autoDepleteOnSale: auto,
          depletionPolicy: policy,
          isActive: active,
        );

    test('rejects enabling auto-deplete while the stored policy is hybrid',
        () async {
      final id = await createPlain('HG-U1');
      await expectRejected(() => update(id, auto: true));
      final bom = await db.getBOM(id);
      expect(bom!.autoDepleteOnSale, isFalse);
    });

    test('rejects explicit hybrid policy on an auto-deplete BOM', () async {
      final id = await db.createBOM(
        finishedProductId: finishedId,
        bomCode: 'HG-U2',
        components: comps(),
        autoDepleteOnSale: true,
        depletionPolicy: 'always_auto_deplete',
      );
      await expectRejected(() => update(id, policy: 'prefer_finished_stock'));
      await expectRejected(
          () => update(id, auto: true, policy: 'prefer_finished_stock'));
      expect((await db.getBOM(id))!.depletionPolicy, 'always_auto_deplete');
    });

    test('regression: always_auto_deplete + auto-deplete is saved', () async {
      final id = await createPlain('HG-U3');
      await update(id, auto: true, policy: 'always_auto_deplete');
      final bom = await db.getBOM(id);
      expect(bom!.autoDepleteOnSale, isTrue);
      expect(bom.depletionPolicy, 'always_auto_deplete');
    });

    test('existing hybrid+auto row is not rewritten by an update that does '
        'not state the fields', () async {
      final id = await createPlain('HG-U4');
      // Pre-existing state, written the way old data was (direct row).
      await (db.update(db.billOfMaterials)..where((b) => b.id.equals(id)))
          .write(const BillOfMaterialsCompanion(
        autoDepleteOnSale: Value(true),
        depletionPolicy: Value('prefer_finished_stock'),
      ));
      await update(id); // neither field stated: allowed, row untouched
      final bom = await db.getBOM(id);
      expect(bom!.autoDepleteOnSale, isTrue);
      expect(bom.depletionPolicy, 'prefer_finished_stock');
      // Re-stating the combination explicitly is rejected.
      await expectRejected(
          () => update(id, auto: true, policy: 'prefer_finished_stock'));
    });
  });
}
