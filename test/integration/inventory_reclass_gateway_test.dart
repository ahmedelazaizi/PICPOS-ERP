// DEFECT-096 — بوّابة الواجهة لأداة نقل أرصدة المخزون (أدوات المطوّر):
// تغليفٌ للخدمة نفسها على قاعدة حقيقية — الصلاحية، سجل النشاط بالسبب،
// رفض جهاز عميل الشبكة، وتصنيف الرفض.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/admin/inventory_reclass_gateway.dart';

class _ClientModeInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late AppDatabase db;
  late LocalInventoryReclassGateway gw;
  late int finId;
  late int plainId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    gw = LocalInventoryReclassGateway(db);
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'مالي', isSystemRole: const Value(false)));
    final plainRole = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'عادي', isSystemRole: const Value(false)));
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.inventoryReclassify)))
        .getSingle();
    await db.addPermissionToRole(roleId, perm.id);
    finId = await db.createUser(
        username: 'fin', password: 'test123', displayName: 'مالي', roleId: roleId);
    plainId = await db.createUser(
        username: 'plain', password: 'other456', displayName: 'عادي', roleId: plainRole);
    // صنفٌ خام بقيمة 10 × 2.500 = 25.000 بلا أي قيد في الأستاذ ⇒ فرقٌ يستحق قيداً.
    await db.insertProduct(ProductsCompanion.insert(
      code: 'RAW-1',
      name: 'خام',
      trackInventory: const Value(true),
      productType: const Value('raw_material'),
      currentStock: const Value(10),
      costPrice: const Value(2.5),
    ));
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.close();
  });

  test('بلا صلاحية: المعاينة والتأكيد يُرفضان بنوع permissionDenied', () async {
    await expectLater(
      gw.preview(userId: plainId),
      throwsA(isA<ReclassGatewayException>().having(
          (e) => e.kind, 'kind', ReclassGatewayFailure.permissionDenied)),
    );
    await expectLater(
      gw.confirm(
          userId: plainId, userName: 'عادي', previewToken: 'x', reason: 'سبب'),
      throwsA(isA<ReclassGatewayException>().having(
          (e) => e.kind, 'kind', ReclassGatewayFailure.permissionDenied)),
    );
  });

  test('بالصلاحية: معاينة ثم تأكيد يُنشئ قيداً واحداً والسبب في سجل النشاط',
      () async {
    final p = await gw.preview(userId: finId);
    expect(p.hasWork, isTrue);
    expect(p.totalDebit, closeTo(p.totalCredit, 0.0005));
    final before = (await db.select(db.journalEntries).get()).length;

    final id = await gw.confirm(
      userId: finId,
      userName: 'مالي',
      previewToken: p.token,
      reason: 'تصحيح توزيع الأرصدة',
    );
    expect(id, isNotNull);
    expect((await db.select(db.journalEntries).get()).length, before + 1);
    final log = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('inventory_reclassification')))
        .getSingle();
    expect(log.description, contains('تصحيح توزيع الأرصدة'));

    // معاينة جديدة: لا فروق؛ والرمز القديم يُرفض بنوع stalePreview أو يرجع null.
    final p2 = await gw.preview(userId: finId);
    expect(p2.hasWork, isFalse);
  });

  test('رمز قديم يُصنَّف stalePreview', () async {
    await expectLater(
      gw.confirm(
          userId: finId, userName: 'مالي', previewToken: 'stale', reason: 'سبب'),
      throwsA(isA<ReclassGatewayException>().having(
          (e) => e.kind, 'kind', ReclassGatewayFailure.stalePreview)),
    );
  });

  test('فترة مقفلة تُصنَّف periodClosed ولا يُكتب قيد', () async {
    final p = await gw.preview(userId: finId);
    await db
        .update(db.accountingPeriods)
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    final before = (await db.select(db.journalEntries).get()).length;
    await expectLater(
      gw.confirm(
          userId: finId, userName: 'مالي', previewToken: p.token, reason: 'سبب'),
      throwsA(isA<ReclassGatewayException>().having(
          (e) => e.kind, 'kind', ReclassGatewayFailure.periodClosed)),
    );
    expect((await db.select(db.journalEntries).get()).length, before);
  });

  test('جهاز عميل شبكة: يُرفض clientMode قبل أي قراءة أو كتابة', () async {
    SyncInterceptor.instance = _ClientModeInterceptor();
    final before = (await db.select(db.journalEntries).get()).length;
    await expectLater(
      gw.preview(userId: finId),
      throwsA(isA<ReclassGatewayException>()
          .having((e) => e.kind, 'kind', ReclassGatewayFailure.clientMode)),
    );
    await expectLater(
      gw.confirm(
          userId: finId, userName: 'مالي', previewToken: 't', reason: 'سبب'),
      throwsA(isA<ReclassGatewayException>()
          .having((e) => e.kind, 'kind', ReclassGatewayFailure.clientMode)),
    );
    expect((await db.select(db.journalEntries).get()).length, before);
  });
}
