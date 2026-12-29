// CON-C — فشلُ تنفيذ أمر الإدارة البعيد لا يبقى صامتاً.
//
// الحالة الحيّة: `approve.sales_return_draft` على مسودة مرتجع نقدي يصل المكتب
// ويُسلَّم مراراً بلا أي سطر تدقيق ولا نتيجة. السببُ: استثناءٌ غير ملتقَط داخل
// معاملة المنفِّذ يُرجِع المعاملة كلَّها (بما فيها سطرُ التدقيق) ويبتلعه العاملُ.
//
// ما يُقاس هنا:
// (المرتجعُ على عميلٍ مسجَّل: المؤجَّلُ على «عميل نقدي» مرفوضٌ بقرار CASH-2.)
//   (أ) استثناءٌ عامٌّ داخل التنفيذ ⇒ `rejected/execution_failed` + سطرُ تدقيقٍ
//       واحد، بلا أثرٍ جزئيّ، والمعرّفُ غيرُ محجوز؛
//   (ب) غيابُ الخزنة النقدية ⇒ رمزٌ مسمّى `no_cash_safe` (لا استثناءٌ عامّ)؛
//   (ج) الرفوضُ المعروفةُ سلوكُها كما كان، والحالةُ الطبيعيّةُ تنجح؛
//   (د) رسالةُ التشخيص بلا أسرارٍ ولا بياناتٍ شخصيّةٍ ومقصوصةٌ.
import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show CommandRejectCodes;
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import 'support/signed_admin_commands.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late String userGlobalId;
  late AdminCommandExecutor executor;
  late int userId;
  late int warehouseId;
  late int productId;
  late int customerId;
  late SignedAdminHarness phone;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = await db.insertRole(name: 'con_c_role');
    for (final code in [
      PermissionCodes.mobileAdminAccess,
      PermissionCodes.dashboardAccess,
      PermissionCodes.salesReturnApprove,
    ]) {
      final existing = await (db.select(
        db.permissions,
      )..where((p) => p.code.equals(code))).getSingleOrNull();
      final permissionId =
          existing?.id ??
          await db
              .into(db.permissions)
              .insert(
                PermissionsCompanion.insert(
                  code: code,
                  name: code,
                  category: 'test',
                ),
              );
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: permissionId,
            ),
          );
    }
    userId = await db.createUser(
      username: 'con_c_user',
      password: 'con-c-test-password',
      displayName: 'CON-C Approver',
      roleId: roleId,
    );
    userGlobalId = 'con-c-user-$userId';
    await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [
      userGlobalId,
      userId,
    ]);
    await db.setSetting(
      'mobile_admin_user_$userGlobalId',
      r'pbkdf2$120000$test$hash',
    );
    final accounting = AccountingService(
      DriftAccountingRepository(db),
      _Stub1(),
      _StubTreasury(),
      _Stub2(),
      _Stub3(),
      _Stub4(),
      _Stub5(),
    );
    phone = await SignedAdminHarness.create(userGlobalId: userGlobalId);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    await phone.trust(db);
    executor = AdminCommandExecutor(db, accounting, phone.audienceProvider);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'CONC-1',
        name: 'CON-C product',
        salePrice: const Value(100),
        costPrice: const Value(60),
        currentStock: const Value(0),
        trackInventory: const Value(true),
      ),
    );
    await db.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: 10,
      type: 'in',
      notes: 'CON-C fixture stock',
    );
    customerId = await db.insertParty(
      PartiesCompanion.insert(name: 'CON-C customer', isCustomer: const Value(true)),
    );
  });

  tearDown(() => db.close());

  /// A paid cash sale of [sold] units (100 each) to [buyer]; `null` is a
  /// walk-in sale, which lands on the system cash customer.
  Future<int> seedSale({int? buyer, double sold = 1}) => db.createSalesInvoice(
    invoiceNumber: 'CONC-SALE',
    warehouseId: warehouseId,
    userId: userId,
    customerId: buyer,
    subtotal: 100 * sold,
    discount: 0,
    tax: 0,
    total: 100 * sold,
    paid: 100 * sold,
    paymentMethod: 'cash',
    items: [
      SalesInvoiceItemsCompanion.insert(
        invoiceId: 0,
        productId: productId,
        quantity: sold,
        unitPrice: 100,
        total: 100 * sold,
        costPrice: const Value(60),
      ),
    ],
  );

  /// A draft sales return (status `draft`) of [quantity] units of [invoiceId].
  Future<int> draftFor(int invoiceId, {double quantity = 1}) async {
    final invoice = await (db.select(
      db.salesInvoices,
    )..where((row) => row.id.equals(invoiceId))).getSingle();
    final item = (await db.getSalesInvoiceItems(invoiceId)).single;
    return ReturnDraftsRepository(db).saveDraft(
      ReturnDraftInput(
        kind: ReturnDraftKind.sales,
        originalInvoiceId: invoiceId,
        quantities: {item.id: quantity},
        partyId: invoice.customerId,
        branchId: invoice.branchId,
        warehouseId: warehouseId,
        reason: 'commercial reason',
        total: 100 * quantity,
        settlement: 'cash',
        userId: userId,
      ),
    );
  }

  Future<int> seedDraft() async => draftFor(await seedSale(buyer: customerId));

  Future<double> balanceOf(int partyId) async =>
      (await db.getPartyById(partyId))!.balance;

  Future<int> versionOf(int draftId) async => (await db
      .customSelect(
        'SELECT row_version FROM return_drafts WHERE id=?',
        variables: [Variable<int>(draftId)],
      )
      .getSingle()
      .then((row) => (row.data['row_version'] as num).toInt()));

  Future<Map<String, Object?>> approve(
    int draftId, {
    String label = 'conc-approve',
    int? version,
  }) async => executor.execute(
    await phone.fromLegacy({
      'id': label,
      'type': 'approve.sales_return_draft',
      'params': {'draftId': '$draftId'},
      'expectedVersion': version ?? await versionOf(draftId),
      'user': {'globalId': userGlobalId, 'permissions': const []},
    }),
  );

  Future<int> count(String table, [String where = '1=1']) async =>
      ((await db
                  .customSelect('SELECT COUNT(*) AS c FROM $table WHERE $where')
                  .getSingle())
              .data['c']
          as num)
          .toInt();

  Future<Map<String, Object?>> footprint() async => {
    'sales_invoices': await count('sales_invoices'),
    'stock_movements': await count('stock_movements'),
    'journal_entries': await count('journal_entries'),
    'safe_transactions': await count('safe_transactions'),
    'stock': (await db.getProductById(productId))!.currentStock,
  };

  Future<List<String>> rejectedAuditRows() async => (await db
      .customSelect(
        "SELECT description FROM activity_logs WHERE action = 'remote_command_rejected'",
      )
      .get())
      .map((r) => '${r.data['description']}')
      .toList();

  Future<void> plantBoom(String message) => db.customStatement(
    'CREATE TRIGGER con_c_boom BEFORE INSERT ON safe_transactions '
    "BEGIN SELECT RAISE(ABORT, '$message'); END",
  );

  group('(ب) no cash safe: the live-trial shape', () {
    // قرار المحاسب (البند 8): الاعتمادُ البعيد مؤجَّلٌ بلا صرفٍ نقديّ، فغيابُ
    // الخزنة النقدية لم يَعُد يُسقط الاعتماد (كان `no_cash_safe`، وهو شكلُ
    // الصرف من الدرج). الصرفُ يصير عمليةً مستقلة لاحقة.
    test(
      'open shift but no active cash safe => approval done, no cash payment row',
      () async {
        await letManageTreasury(db, userId);
        await db.openShift(userId, 0);
        final draftId = await seedDraft();
        await (db.update(db.safes)..where((s) => s.safeType.equals('cash')))
            .write(const SafesCompanion(isActive: Value(false)));

        final result = await approve(draftId);

        expect(result['status'], 'done', reason: '$result');
        expect(
          (await db.getReturnDraft(draftId))!.status,
          ReturnRecordStatus.posted,
        );
        expect(
          await count('safe_transactions', "transaction_type = 'payment'"),
          0,
        );
        expect(await rejectedAuditRows(), isEmpty);
      },
    );
  });

  group('(أ) any other uncaught exception => execution_failed', () {
    test(
      'rejected/execution_failed, one audit row, no partial effect, id not reserved',
      () async {
        await letManageTreasury(db, userId);
        await db.openShift(userId, 0);
        final draftId = await seedDraft();
        await plantBoom('boom inside posting');
        final before = await footprint();

        final result = await approve(draftId, label: 'conc-fail-1');

        expect(result, {
          'status': 'rejected',
          'reason': CommandRejectCodes.executionFailed,
        });
        expect(await footprint(), before, reason: 'no return, JE or stock');
        expect(
          (await db.getReturnDraft(draftId))!.status,
          ReturnRecordStatus.draft,
        );
        final rows = await rejectedAuditRows();
        expect(rows, hasLength(1));
        expect(rows.single, contains('execution_failed'));
        expect(rows.single, contains('approve.sales_return_draft'));
        // The audit row names the verified user (not `system`).
        final actor = await db
            .customSelect(
              "SELECT user_name FROM activity_logs WHERE action = 'remote_command_rejected'",
            )
            .getSingle();
        expect(actor.data['user_name'], 'CON-C Approver');
        expect(
          await db.remoteCommand(SignedAdminHarness.idFor('conc-fail-1')),
          isNull,
          reason: 'the command id must stay free so a new command can retry',
        );

        // The fault is fixed; a fresh command (new id) now succeeds.
        await db.customStatement('DROP TRIGGER con_c_boom');
        final retry = await approve(draftId, label: 'conc-fail-2');
        expect(retry['status'], 'done', reason: '$retry');
        expect(
          (await db.getReturnDraft(draftId))!.status,
          ReturnRecordStatus.posted,
        );
      },
    );

    test('the diagnostic line carries the type, no secrets, at most 200 chars', () async {
      await letManageTreasury(db, userId);
      await db.openShift(userId, 0);
      final draftId = await seedDraft();
      final filler = List.filled(80, 'word').join(' ');
      await plantBoom(
        'password=hunter2 token=abcdef0123456789abcdef0123456789 '
        'mail=owner@example.com $filler',
      );

      await approve(draftId, label: 'conc-secret');

      final lines = DiagnosticLogger.testLog
          .where((l) => l.contains('[ADMIN-CMD]'))
          .toList();
      expect(lines, hasLength(1));
      final line = lines.single;
      expect(line, contains('execution_failed'));
      expect(line, contains('Exception'), reason: 'runtimeType is logged');
      expect(line, isNot(contains('hunter2')));
      expect(line, isNot(contains('abcdef0123456789abcdef0123456789')));
      expect(line, isNot(contains('owner@example.com')));
      expect(line.split('error=').last.length, lessThanOrEqualTo(200),
          reason: 'message cut at 200');
    });
  });

  group('(ج) the normal and known paths are unchanged', () {
    test('normal approval succeeds', () async {
      await letManageTreasury(db, userId);
      await db.openShift(userId, 0);
      final draftId = await seedDraft();

      final result = await approve(draftId);

      expect(result['status'], 'done', reason: '$result');
      expect(
        (await db.getReturnDraft(draftId))!.status,
        ReturnRecordStatus.posted,
      );
      expect((await db.getProductById(productId))!.currentStock, 10);
      // The refund is owed to the customer, not paid out.
      expect(await balanceOf(customerId), -100);
      expect(await rejectedAuditRows(), isEmpty);
    });

    // CASH-2: the cash customer never carries a balance, and a deferred refund
    // would leave one; the return is approved at the till, with the payout.
    test('a walk-in cash sale cannot be approved remotely, no effect', () async {
      final draftId = await draftFor(await seedSale());
      final cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
      final before = await footprint();

      final result = await approve(draftId);

      expect(result, {'status': 'rejected', 'reason': 'validation_failed'});
      expect(await footprint(), before);
      expect(await balanceOf(cashId), 0);
      expect(
        (await db.getReturnDraft(draftId))!.status,
        ReturnRecordStatus.draft,
      );
    });

    test('a draft above what is left to return is refused, no effect', () async {
      final invoiceId = await seedSale(buyer: customerId, sold: 2);
      final first = await approve(await draftFor(invoiceId), label: 'cap-1');
      expect(first['status'], 'done', reason: '$first');
      final excess = await draftFor(invoiceId, quantity: 2);
      final before = await footprint();

      final result = await approve(excess, label: 'cap-2');

      expect(result, {
        'status': 'rejected',
        'reason': CommandRejectCodes.executionFailed,
      });
      expect(await footprint(), before);
      expect(await balanceOf(customerId), -100);
      expect(
        (await db.getReturnDraft(excess))!.status,
        ReturnRecordStatus.draft,
      );
    });

    // قرار المحاسب (البند 8): الاعتمادُ البعيد لا يصرف نقداً فلا يشترط ورديةً
    // مفتوحة (كان `validation_failed` لأن الصرف يخرج من درج الكاشير).
    test('no open shift: remote approval passes (deferred, no cash)', () async {
      final draftId = await seedDraft();
      final result = await approve(draftId);
      expect(result['status'], 'done', reason: '$result');
      expect(
        (await db.getReturnDraft(draftId))!.status,
        ReturnRecordStatus.posted,
      );
      expect(
        await count('safe_transactions', "transaction_type = 'payment'"),
        0,
      );
    });

    test('stale expected version stays stale', () async {
      await letManageTreasury(db, userId);
      await db.openShift(userId, 0);
      final draftId = await seedDraft();
      final result = await approve(draftId, version: 99);
      expect(result, {'status': 'rejected', 'reason': 'stale'});
    });

    test('a replay of an executed command returns the stored result', () async {
      await letManageTreasury(db, userId);
      await db.openShift(userId, 0);
      final draftId = await seedDraft();
      final v = await versionOf(draftId);
      final first = await approve(draftId, version: v);
      final again = await approve(draftId, version: v);
      expect(again, first);
    });
  });

  test('execution_failed is a documented reject code', () {
    expect(CommandRejectCodes.executionFailed, 'execution_failed');
    expect(CommandRejectCodes.all, contains('execution_failed'));
    expect(CommandRejectCodes.all, contains('no_cash_safe'));
  });
}

class _Stub1 implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub2 implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub3 implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub4 implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub5 implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
    String referenceType,
    int referenceId,
  ) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}
