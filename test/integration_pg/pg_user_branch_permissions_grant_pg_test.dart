// منح صلاحية فردية على PostgreSQL حقيقي (شاشة «الفروع والصلاحيات»).
//
// العطل المُبلَّغ عنه: `UserBranchPermissionsService.writeGrant` يُدرج صفاً بلا
// `created_at` فترفضه PostgreSQL (23502) لأن العمود NOT NULL ولا DEFAULT له في
// DDL القائم عند المالك (مطابقة PG لا تُصلح DEFAULT لعمود موجود). على SQLite وعلى مخطط PG
// الجديد يعمل لأن العمود يحمل DEFAULT؛ فتحاكي الحالة الثانية جدولاً بلا DEFAULT.
//
// يُتخطّى بسبب واضح عند غياب `PG_TEST_DSN` (قاعدة مؤقتة فقط، لا بيانات حقيقية).

@Tags(['pg'])
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/user_branch_permissions_repository_impl.dart';

import '_support/pg_fixture.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN يشير إلى قاعدة PostgreSQL مؤقتة.'
      : null;

  group('منح صلاحية فردية على PostgreSQL', skip: skip, () {
    late PgTestFixture fx;
    late AppDatabase db;
    late int branchId;
    late int targetId;
    late int storeRoleId;
    late UserBranchPermissionsRepositoryImpl repo;

    Future<int> mkStoreUser(String username) async {
      final id = await db.into(db.users).insert(UsersCompanion.insert(
          username: username,
          passwordHash: 'x',
          displayName: 'موظف مخزن جديد'));
      await (db.update(db.users)..where((u) => u.id.equals(id)))
          .write(UsersCompanion(roleId: Value(storeRoleId)));
      await db.setUserBranchAccess(id, [branchId]);
      return id;
    }

    setUpAll(() async {
      DiagnosticLogger.enableTestMode();
      fx = await bootPgTestSchema();
      db = fx.db;
      await db.customSelect('SELECT 1').get();
      final roles = await db.getAllRoles();
      storeRoleId = roles.firstWhere((r) => r.name == 'موظف مخزن').id;
      branchId = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'الفرع الرئيسي PG'));
      targetId = await mkStoreUser('ubp_pg_store');
      repo = UserBranchPermissionsRepositoryImpl(db,
          actorId: 1, viaHost: false);
    });

    tearDownAll(() async {
      await fx.tearDown();
    });

    Future<List<Map<String, dynamic>>> rows() async => (await db.customSelect(
          'SELECT id, created_at, deleted_at FROM user_branch_permissions '
          "WHERE user_id = $targetId AND permission_code = 'stock_view'",
        ).get())
            .map((r) => r.data)
            .toList();

    test('المنح الفردي يكتب الصف وcreated_at غير فارغ ثم المنع والإرجاع', () async {
      expect(await db.userHasPermission(targetId, 'stock_view', branchId: branchId),
          isFalse,
          reason: 'شرط مسبق: مجموعة موظف مخزن لا تمنح stock_view قبل المنح الفردي.');

      await repo.setGrant(
          userId: targetId,
          branchId: branchId,
          code: 'stock_view',
          effect: 'allow',
          reason: 'اختبار PG');

      final written = await rows();
      expect(written, hasLength(1));
      expect(written.single['created_at'], isNotNull,
          reason: 'created_at NOT NULL يجب أن يُملأ عند الإدراج.');
      expect(written.single['deleted_at'], isNull);

      final snap = await repo.load(targetId);
      expect(snap.grantFor(branchId, 'stock_view')!.effect, 'allow');
      expect(await db.userHasPermission(targetId, 'stock_view', branchId: branchId),
          isTrue);

      final audit = await db.customSelect(
        "SELECT count(*) AS c FROM field_audit_logs "
        "WHERE entity_type = 'user_branch_permission' "
        "AND field_key = 'effect' AND new_value = 'allow'",
      ).getSingle();
      expect(audit.data['c'], 1);

      // المنع (تحويل allow إلى deny) ثم الإرجاع للمجموعة (revoke = deleted_at).
      await repo.setGrant(
          userId: targetId,
          branchId: branchId,
          code: 'stock_view',
          effect: 'deny',
          reason: 'منع');
      expect(await db.userHasPermission(targetId, 'stock_view', branchId: branchId),
          isFalse);

      await repo.revokeGrant(
          userId: targetId,
          branchId: branchId,
          code: 'stock_view',
          effect: 'deny',
          reason: 'إرجاع للمجموعة');
      final after = await rows();
      expect(after.single['deleted_at'], isNotNull);
      expect((await repo.load(targetId)).grantFor(branchId, 'stock_view'),
          isNull);
      expect(await db.userHasPermission(targetId, 'stock_view', branchId: branchId),
          isFalse);
    });

    test('جدول قائم بلا DEFAULT على created_at (DDL قديم): المنح يكتب الصف', () async {
      await db.customStatement(
          'ALTER TABLE user_branch_permissions ALTER COLUMN created_at DROP DEFAULT');
      final legacyUser = await mkStoreUser('ubp_pg_store_legacy');

      await repo.setGrant(
          userId: legacyUser,
          branchId: branchId,
          code: 'stock_view',
          effect: 'allow',
          reason: 'اختبار DDL قديم');

      final r = await db.customSelect(
        'SELECT created_at FROM user_branch_permissions WHERE user_id = $legacyUser',
      ).getSingle();
      expect(r.data['created_at'], isNotNull);
      expect(
          await db.userHasPermission(legacyUser, 'stock_view', branchId: branchId),
          isTrue);
    });
  });
}