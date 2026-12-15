import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/migrations/fiscal_year_overlap_repair.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';
import '../../scenarios/scenario_world.dart';
import '../../unit/fiscal_activation/fy_activation_test_kit.dart';

void main() {
  late ScenarioWorld world;
  late DriftAccountingRepository repo;
  late FyTestIssuer issuer;
  var nonce = 1;

  setUpAll(() async => issuer = await FyTestIssuer.create());

  setUp(() async {
    world = await ScenarioWorld.create();
    // م-ح-19: فتح سنة يتطلب تصريحاً صادراً من فحص رمز تفعيل؛ الاختبار يوقّع رمزه
    // بمفتاح اختبار ويضع التصريح كما يفعل الحوار بعد الفحص المبدئي.
    repo = DriftAccountingRepository(world.db,
        activation: FiscalYearActivationService(
          db: world.db,
          secure: FakeSecureStorage(),
          verifier: issuer.verifier,
          clock: () => kTestNow,
        ));
    FiscalYearActivationGate.clock = () => kTestNow;
    FiscalYearActivationGate.clear();
  });
  tearDown(() async {
    FiscalYearActivationGate.clock = DateTime.now;
    FiscalYearActivationGate.clear();
    await world.dispose();
  });

  /// تصريح اختبار لسنة تبدأ في [start] (رمز جديد لكل استدعاء).
  Future<void> grantFor(DateTime start) async {
    final code = await issuer.code(fyStart: start, nonce: nonce++);
    FiscalYearActivationGate.set(FiscalYearActivationGrant(
      codeText: FyCodeText.normalize(code),
      fyStart: DateTime(start.year, start.month, start.day),
      userId: 1,
      userName: 'admin',
      machineId: kTestMachine,
      at: kTestNow,
    ));
  }

  test('repository watch excludes the repaired duplicate fiscal year', () async {
    await world.db.into(world.db.fiscalYears).insert(
      FiscalYearsCompanion.insert(
        name: '2026',
        startDate: DateTime(2026),
        endDate: DateTime(2026, 12, 31),
        isCurrent: const Value(false),
      ),
    );

    await repairFiscalYearOverlap(world.db);

    expect(await repo.watchFiscalYears().first, hasLength(1));
  });

  test('repository rejects overlap with the established Arabic error', () async {
    await grantFor(DateTime(2030));
    await repo.createFiscalYear(
      name: 'السنة الأولى',
      startDate: DateTime(2030),
      endDate: DateTime(2030, 12, 31),
    );

    await grantFor(DateTime(2030, 1, 1, 12));
    await expectLater(
      repo.createFiscalYear(
        name: 'السنة المتداخلة',
        startDate: DateTime(2030, 1, 1, 12),
        endDate: DateTime(2031),
      ),
      throwsA(predicate((error) => error.toString().contains(
          'لا يمكن إنشاء السنة المالية: تتداخل مع السنة المفعّلة "السنة الأولى"'))),
    );
  });

  test('automatic setup ensure remains idempotent', () async {
    final start = DateTime(2040, 1, 1);
    final end = DateTime(2040, 12, 31);
    final first = await world.db.ensureFiscalYear(
      name: 'السنة المالية 2040',
      startDate: start,
      endDate: end,
    );
    final second = await world.db.ensureFiscalYear(
      name: '2040',
      startDate: start,
      endDate: end,
    );

    expect(second, first);
  });

  test('repository normalizes end of day and retains the deterministic global id',
      () async {
    final start = DateTime(2035, 1, 1);
    final suppliedEnd = DateTime(2035, 12, 31);
    const name = 'السنة المالية 2035';
    await grantFor(start);
    final yearId = await repo.createFiscalYear(
      name: name,
      startDate: start,
      endDate: suppliedEnd,
    );

    final year = await (world.db.select(world.db.fiscalYears)
          ..where((row) => row.id.equals(yearId)))
        .getSingle();
    // SQLite's Drift datetime codec persists epoch seconds, so milliseconds
    // are not observable after reading even though the DAO supplies .999.
    expect(year.endDate, DateTime(2035, 12, 31, 23, 59, 59));
    expect(
      year.globalId,
      UuidV7.deriveFiscalYearGlobalId(
        name: name,
        startDate: start,
        endDate: suppliedEnd,
      ),
    );
  });
}
