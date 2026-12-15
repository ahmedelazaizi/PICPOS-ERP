// LITE-3d (د-3): لقطات الإدارة الموقَّعة من جهاز المكتب في «لايت» لا تحمل فئات
// اعتماد الإجازات والرواتب والقيود (ولو وُجدت صفوف)، و«الكاملة» كما كانت،
// وحقل `edition` إضافةٌ داخل حمولة `admin.devices` الموقَّعة فقط.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late PayloadSigner signer;
  final at = DateTime(2026, 2, 10, 12);

  const hrAndAccounting = [
    SnapshotKinds.approvalsLeave,
    SnapshotKinds.approvalsPayroll,
    SnapshotKinds.approvalsJournals,
  ];

  setUp(() async {
    db = AppDatabase.forTesting();
    signer = await PayloadSigner.fromSeed(
      List<int>.generate(32, (index) => index + 1),
    );
    await db.ensureReturnDraftsSchema();
    // صفوفٌ حقيقية في الفئات الثلاث + مرتجع، لإثبات أن الغياب قرارُ الإصدار.
    final employee = await db
        .into(db.employees)
        .insert(EmployeesCompanion.insert(name: 'Lite3d employee'));
    await db.customStatement(
      "INSERT INTO hr_leave_requests(employee_id,leave_type_id,start_date,end_date,days,status,global_id,row_version) "
      "VALUES(?,1,1,2,1,'submitted','lite3d-leave',0)",
      [employee],
    );
    await db.customStatement(
      "INSERT INTO hr_payroll_runs(period_year,period_month,period_from,period_to,status,is_legacy,total_net,employee_count) "
      "VALUES(2026,11,1,2,'reviewed',0,50,1)",
    );
    final entry = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            entryNumber: 'L3D-JE-1',
            entryDate: DateTime.now(),
            isPosted: const Value(false),
          ),
        );
    await db.customStatement(
      "UPDATE journal_entries SET status='draft', needs_approval=${db.sqlBool(true)} WHERE id=?",
      [entry],
    );
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) "
      "VALUES('sales','draft',1,30,'lite3d-draft',0)",
    );
  });

  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  Iterable<String> kinds(List<Map<String, Object?>> snapshots) =>
      snapshots.map((s) => '${s['kind']}');

  group('لايت', () {
    setUp(() => EffectiveEdition.debugOverride = kEditionLite);

    test('الفئات الثلاث غائبة من approvals() رغم وجود صفوف، والمرتجعات باقية', () async {
      final snapshots = await AdminSnapshotBuilder(db, signer).approvals(at);
      for (final kind in hrAndAccounting) {
        expect(kinds(snapshots), isNot(contains(kind)), reason: kind);
      }
      expect(kinds(snapshots), contains(SnapshotKinds.approvalsSalesReturns));
      expect(
        kinds(snapshots),
        contains(SnapshotKinds.approvalsPurchaseReturns),
      );
    });

    test('buildAll لا يحمل الفئات الثلاث ويحمل admin.devices', () async {
      final snapshots = await AdminSnapshotBuilder(db, signer).buildAll(at);
      for (final kind in hrAndAccounting) {
        expect(kinds(snapshots), isNot(contains(kind)), reason: kind);
      }
      expect(kinds(snapshots), contains(SnapshotKinds.adminDevices));
    });

    test('admin.devices: edition=lite والتوقيع صالح', () async {
      final snapshot = await AdminSnapshotBuilder(db, signer).adminDevices(at);
      expect(
        ((snapshot['payload'] as Map)['edition'] as Map)['edition_effective'],
        'lite',
      );
      expect(await _verifies(snapshot, signer), isTrue);
    });
  });

  group('كاملة (كما اليوم)', () {
    setUp(() => EffectiveEdition.debugOverride = kEditionFull);

    test('الفئات الخمس كلها موجودة وبالصفوف', () async {
      final snapshots = await AdminSnapshotBuilder(db, signer).approvals(at);
      for (final kind in [
        SnapshotKinds.approvalsSalesReturns,
        SnapshotKinds.approvalsPurchaseReturns,
        ...hrAndAccounting,
      ]) {
        expect(
          snapshots.where((s) => s['kind'] == kind && s['scope'] == 'all'),
          hasLength(1),
          reason: kind,
        );
      }
      for (final kind in hrAndAccounting) {
        final payload = snapshots.firstWhere(
              (s) => s['kind'] == kind && s['scope'] == 'all',
            )['payload']
            as Map;
        expect(payload['count'], 1, reason: kind);
      }
    });

    test('admin.devices: edition=full والتوقيع صالح', () async {
      final snapshot = await AdminSnapshotBuilder(db, signer).adminDevices(at);
      expect(
        ((snapshot['payload'] as Map)['edition'] as Map)['edition_effective'],
        'full',
      );
      expect(await _verifies(snapshot, signer), isTrue);
    });
  });

  group('توافق المستهلكين القدامى', () {
    for (final edition in [kEditionLite, kEditionFull]) {
      test('المحلّل الصارم القديم يقرأ admin.devices ($edition) ويتجاهل edition', () async {
        EffectiveEdition.debugOverride = edition;
        final snapshot = await AdminSnapshotBuilder(
          db,
          signer,
        ).adminDevices(at);
        final parsed = AdminDevicesSnapshot.fromPayload(snapshot['payload']);
        expect(parsed.devices, isEmpty);
        expect(parsed.commandsV2, isTrue);
        expect(parsed.capabilities, {AdminCapabilities.commandsV2});
      });
    }

    test('بقية حقول admin.devices كما بنتها الحزمة (إضافة edition فقط)', () async {
      EffectiveEdition.debugOverride = kEditionFull;
      final mine = (await AdminSnapshotBuilder(
        db,
        signer,
      ).adminDevices(at))['payload'] as Map;
      final pkg = (await AdminDevicesSnapshot.build(
        signer,
        asOf: at,
        devices: const [],
      ))['payload'] as Map;
      expect({...mine}..remove('edition'), pkg);
    });
  });
}

Future<bool> _verifies(Map<String, Object?> snapshot, PayloadSigner signer) async =>
    verifySnapshot(
      SignedPayload.fromJson(snapshot),
      PayloadVerifier.fromBase64(await signer.publicKeyBase64()),
    );
