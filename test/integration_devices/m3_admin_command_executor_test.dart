import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart' show databaseProvider;
import 'package:picpos_erp/data/providers/branch_scope_provider.dart';
import 'package:picpos_erp/data/providers/return_records_providers.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/hr_leave.dart';
import 'package:picpos_erp/domain/models/hr_payroll.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/remote_command_changes.dart';
import 'support/signed_admin_commands.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_relay_worker.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // LITE-3d: أوامر leave/payroll/journal ترفضها «لايت»؛ هذا الملف يختبر سلوك «الكاملة».
  setUp(() {
    EffectiveEdition.debugOverride = 'full';
    addTearDown(() => EffectiveEdition.debugOverride = null);
  });
  late AppDatabase db;
  late String userGlobalId;
  late AdminCommandExecutor executor;
  late AccountingService accounting;
  late int roleId;
  late int userId;
  late SignedAdminHarness phone;

  /// Every command now travels as a phone-signed envelope (S5).
  Future<Map<String, Object?>> exec(Map<String, dynamic> legacy) async =>
      executor.execute(await phone.fromLegacy(legacy));

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    roleId = await db.insertRole(name: 'm3_test_no_grants');
    for (final code in [
      PermissionCodes.mobileAdminAccess,
      PermissionCodes.dashboardAccess,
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
      username: 'm3_executor',
      password: 'm3-test-password',
      displayName: 'M3 Executor',
      roleId: roleId,
    );
    userGlobalId = 'm3-user-$userId';
    await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [
      userGlobalId,
      userId,
    ]);
    await db.setSetting(
      'mobile_admin_user_$userGlobalId',
      r'pbkdf2$120000$test$hash',
    );
    accounting = AccountingService(
      DriftAccountingRepository(db),
      _StubParties(),
      _StubTreasury(),
      _StubProducts(),
      _StubInventory(),
      _StubSettings(),
      _StubAudit(),
    );
    phone = await SignedAdminHarness.create(userGlobalId: userGlobalId);
    await AdminRemoteCommandsSwitch.setEnabled(db, true); // RC1: off by default; the owner opts in explicitly
    await phone.trust(db);
    executor = AdminCommandExecutor(db, accounting, phone.audienceProvider);
  });

  tearDown(() => db.close());

  test(
    'all ten approval types re-check local permissions, not phone mirror',
    () async {
      const types = [
        'approve.sales_return_draft',
        'reject.sales_return_draft',
        'approve.purchase_return_draft',
        'reject.purchase_return_draft',
        'leave.approve',
        'leave.reject',
        'payroll.approve',
        'payroll.reject',
        'journal.approve',
        'journal.reject',
      ];
      for (var i = 0; i < types.length; i++) {
        final result = await exec({
          'id': 'm3-permission-$i',
          'type': types[i],
          'params': {
            'draftId': '999',
            'requestId': '999',
            'runId': '999',
            'entryId': '999',
            'reason': 'denied',
          },
          'expectedVersion': 0,
          'user': {
            'globalId': userGlobalId,
            'permissions': ['*'],
          },
        });
        expect(result, {
          'status': 'rejected',
          'reason': 'permission_denied',
        }, reason: types[i]);
      }
    },
  );

  test('locked local users cannot execute queued approvals', () async {
    final permission =
        await (db.select(db.permissions)..where(
              (row) => row.code.equals(PermissionCodes.salesReturnApprove),
            ))
            .getSingle();
    await db
        .into(db.rolePermissions)
        .insert(
          RolePermissionsCompanion.insert(
            roleId: roleId,
            permissionId: permission.id,
          ),
        );
    await db.ensureReturnDraftsSchema();
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) VALUES('sales','draft',9090,10,'m3-locked-user',0)",
    );
    await db.customStatement(
      'UPDATE users SET is_locked = ${db.sqlBool(true)} WHERE id = ?',
      [userId],
    );

    final result = await exec({
      'id': 'm3-locked-command',
      'type': 'reject.sales_return_draft',
      'params': {'draftId': '1', 'reason': 'locked'},
      'expectedVersion': 0,
      'user': {'globalId': userGlobalId, 'permissions': const []},
    });

    expect(result, {'status': 'rejected', 'reason': 'account_locked'});
    expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    final ledger = await db.remoteCommand(SignedAdminHarness.idFor('m3-locked-command'));
    expect(ledger?['status'], 'rejected');
  });

  test(
    'sales-return approval delegates posting to the existing return flow',
    () async {
      final salesPermission =
          await (db.select(db.permissions)..where(
                (p) => p.code.equals(PermissionCodes.salesReturnApprove),
              ))
              .getSingle();
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: salesPermission.id,
            ),
          );
      await letManageTreasury(db, userId);
      await db.openShift(userId, 0);
      final warehouseId = (await db.getDefaultWarehouse())!.id;
      final productId = await db.insertProduct(
        ProductsCompanion.insert(
          code: 'M3-APPROVE-1',
          name: 'M3 approval product',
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
        notes: 'M3 fixture stock',
      );
      // A registered customer: CASH-2 refuses a deferred refund on the cash one.
      final customerId = await db.insertParty(
        PartiesCompanion.insert(name: 'M3 customer', isCustomer: const Value(true)),
      );
      final invoiceId = await db.createSalesInvoice(
        invoiceNumber: 'M3-APPROVAL-SALE',
        warehouseId: warehouseId,
        userId: userId,
        customerId: customerId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: 100,
        paymentMethod: 'cash',
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: 100,
            total: 100,
            costPrice: const Value(60),
          ),
        ],
      );
      final invoice = await (db.select(
        db.salesInvoices,
      )..where((row) => row.id.equals(invoiceId))).getSingle();
      final invoiceItem = (await db.getSalesInvoiceItems(invoiceId)).single;
      final draftId = await ReturnDraftsRepository(db).saveDraft(
        ReturnDraftInput(
          kind: ReturnDraftKind.sales,
          originalInvoiceId: invoiceId,
          quantities: {invoiceItem.id: 1},
          partyId: invoice.customerId,
          branchId: invoice.branchId,
          warehouseId: warehouseId,
          reason: 'commercial reason',
          total: 100,
          settlement: 'cash',
          userId: userId,
        ),
      );
      final version = (await db
          .customSelect(
            'SELECT row_version FROM return_drafts WHERE id=?',
            variables: [Variable<int>(draftId)],
          )
          .getSingle()
          .then((row) => (row.data['row_version'] as num).toInt()));
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        branchScopeProvider.overrideWith((ref) async => const BranchScope.fullAccess()),
      ]);
      addTearDown(container.dispose);
      final now = DateTime.now();
      final window = (from: now.subtract(const Duration(days: 1)), to: now.add(const Duration(days: 1)));
      final records = salesReturnRecordsProvider(window);
      final epochSubscription = container.listen(remoteCommandsEpochProvider, (_, _) {});
      addTearDown(epochSubscription.close);
      final subscription = container.listen(records, (_, _) {});
      addTearDown(subscription.close);
      await container.read(remoteCommandsEpochProvider.future);
      await container.pump();
      final before = await container.read(records.future);
      await container.pump();
      expect(before.any((entry) => entry.row.status == ReturnRecordStatus.draft), isTrue);
      final result = await exec({
        'id': 'm3-sales-return-approve',
        'type': 'approve.sales_return_draft',
        'params': {'draftId': '$draftId'},
        'expectedVersion': version,
        'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(result['status'], 'done', reason: '$result');
      await container.pump();
      final after = await container.read(records.future);
      expect(after.any((entry) => entry.row.status == ReturnRecordStatus.draft), isFalse);
      expect(after.any((entry) => entry.row.status == ReturnRecordStatus.posted), isTrue);
      final postedDraft = (await ReturnDraftsRepository(db).getDraft(draftId))!;
      expect(postedDraft.status, ReturnRecordStatus.posted);
      expect(postedDraft.postedNumber, startsWith('SRET-'));
      expect((await db.getProductById(productId))!.currentStock, 10);
    },
  );

  test(
    'purchase-return approval delegates posting to the existing return flow',
    () async {
      final permission =
          await (db.select(db.permissions)..where(
                (p) => p.code.equals(PermissionCodes.purchasesReturnApprove),
              ))
              .getSingle();
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: permission.id,
            ),
          );
      final warehouseId = (await db.getDefaultWarehouse())!.id;
      final productId = await db.insertProduct(
        ProductsCompanion.insert(
          code: 'M3-APPROVE-P',
          name: 'M3 purchase approval product',
          salePrice: const Value(100),
          costPrice: const Value(60),
          currentStock: const Value(0),
          trackInventory: const Value(true),
        ),
      );
      final supplierId = await db
          .into(db.parties)
          .insert(
            PartiesCompanion.insert(
              name: 'M3 supplier',
              isSupplier: const Value(true),
            ),
          );
      final invoiceId = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 10,
            unitCost: 60,
            taxRate: const Value(0),
            total: 600,
          ),
        ],
      );
      final invoice = (await db.getPurchaseInvoiceById(invoiceId))!;
      final purchaseItems = await db.getPurchaseInvoiceItemsWithProduct(
        invoiceId,
      );
      final item = purchaseItems.single.item;
      final draftId = await ReturnDraftsRepository(db).saveDraft(
        ReturnDraftInput(
          kind: ReturnDraftKind.purchase,
          originalInvoiceId: invoiceId,
          quantities: {item.id: 1},
          partyId: supplierId,
          branchId: invoice.branchId,
          warehouseId: warehouseId,
          reason: 'damaged goods',
          total: 60,
          userId: userId,
        ),
      );
      final version = (await db
          .customSelect(
            'SELECT row_version FROM return_drafts WHERE id=?',
            variables: [Variable<int>(draftId)],
          )
          .getSingle()
          .then((row) => (row.data['row_version'] as num).toInt()));
      final result = await exec({
        'id': 'm3-purchase-return-approve',
        'type': 'approve.purchase_return_draft',
        'params': {'draftId': '$draftId'},
        'expectedVersion': version,
        'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(result['status'], 'done', reason: '$result');
      final postedDraft = (await ReturnDraftsRepository(db).getDraft(draftId))!;
      expect(postedDraft.status, ReturnRecordStatus.posted);
      expect(postedDraft.postedNumber, startsWith('PRET-'));
      expect((await db.getProductById(productId))!.currentStock, 9);

      final closedPeriodDraftId = await ReturnDraftsRepository(db).saveDraft(
        ReturnDraftInput(
          kind: ReturnDraftKind.purchase,
          originalInvoiceId: invoiceId,
          quantities: {item.id: 1},
          partyId: supplierId,
          branchId: invoice.branchId,
          warehouseId: warehouseId,
          reason: 'period closed check',
          total: 60,
          userId: userId,
        ),
      );
      final fiscalYear = await db.getFiscalYearByDate(invoice.invoiceDate);
      expect(fiscalYear, isNotNull);
      await db.customStatement(
        'UPDATE fiscal_years SET is_closed = ${db.sqlBool(true)} WHERE id = ?',
        [fiscalYear!.id],
      );
      final closedDraftVersion = (await db
          .customSelect(
            'SELECT row_version FROM return_drafts WHERE id=?',
            variables: [Variable<int>(closedPeriodDraftId)],
          )
          .getSingle()
          .then((row) => (row.data['row_version'] as num).toInt()));
      final closedResult = await exec({
        'id': 'm3-purchase-return-closed-period',
        'type': 'approve.purchase_return_draft',
        'params': {'draftId': '$closedPeriodDraftId'},
        'expectedVersion': closedDraftVersion,
        'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(closedResult, {'status': 'rejected', 'reason': 'period_closed'});
      final closedLedger = await db.remoteCommand(SignedAdminHarness.idFor('m3-purchase-return-closed-period'));
      expect(closedLedger?['status'], 'rejected');
      final savedClosedResult = Map<String, dynamic>.from(
        jsonDecode('${closedLedger?['result_json']}') as Map,
      );
      expect(savedClosedResult['reason'], 'period_closed');
      expect(
        (await ReturnDraftsRepository(
          db,
        ).getDraft(closedPeriodDraftId))?.status,
        ReturnRecordStatus.draft,
      );
      expect((await db.getProductById(productId))!.currentStock, 9);
    },
  );

  test('rejections enforce reasons and audit without posting; approvals execute', () async {
    const permissionCodes = [
      PermissionCodes.salesReturnApprove,
      PermissionCodes.purchasesReturnApprove,
      PermissionCodes.hrLeaveApprove,
      PermissionCodes.hrPayrollApprove,
      PermissionCodes.hrPayrollEdit,
      PermissionCodes.accountingJournalApprove,
    ];
    for (final code in permissionCodes) {
      final permission = await (db.select(
        db.permissions,
      )..where((p) => p.code.equals(code))).getSingle();
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: permission.id,
            ),
          );
    }
    await db.ensureReturnDraftsSchema();
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) VALUES('sales','draft',9101,1,'m3-s',0)",
    );
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) VALUES('purchase','draft',9102,1,'m3-p',0)",
    );
    final allowedBranch = await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            name: 'M3 allowed branch',
            code: const Value('M3A'),
          ),
        );
    final otherBranch = await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            name: 'M3 other branch',
            code: const Value('M3B'),
          ),
        );
    await db.setUserBranchAccess(userId, [allowedBranch]);
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,branch_id,total,global_id,row_version) VALUES('sales','draft',9103,?,1,'m3-branch-draft',0)",
      [otherBranch],
    );
    final employeeId = await db
        .into(db.employees)
        .insert(EmployeesCompanion.insert(name: 'M3 leave employee'));
    await db.customStatement(
      "INSERT INTO hr_leave_requests(employee_id,leave_type_id,start_date,end_date,days,status,global_id,row_version) VALUES(?,1,1,2,1,'submitted','m3-leave',0)",
      [employeeId],
    );
    await db.customStatement(
      "INSERT INTO hr_payroll_runs(period_year,period_month,period_from,period_to,status,is_legacy,total_net,employee_count) VALUES(2026,11,1,2,'reviewed',0,50,1)",
    );
    final journalId = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            entryNumber: 'M3-JE-TEST',
            entryDate: DateTime.now(),
            isPosted: const Value(false),
          ),
        );
    await db.customStatement(
      "UPDATE journal_entries SET status='draft', needs_approval=${db.sqlBool(true)} WHERE id=?",
      [journalId],
    );
    final branchDenied = await exec({
      'id': 'm3-branch-denied',
      'type': 'reject.sales_return_draft',
      'params': {'draftId': '3', 'reason': 'branch scope'},
      'expectedVersion': 0,
      'user': {
        'globalId': userGlobalId,
        'permissions': const ['*'],
      },
    });
    expect(branchDenied, {'status': 'rejected', 'reason': 'permission_denied'});
    expect((await db.getReturnDraft(3))?.status, ReturnRecordStatus.draft);
    await db.setUserBranchAccess(userId, []);

    final journalVersion = (await db
        .customSelect(
          'SELECT row_version FROM journal_entries WHERE id=?',
          variables: [Variable<int>(journalId)],
        )
        .getSingle()
        .then((row) => (row.data['row_version'] as num).toInt()));
    final staleCases = [
      ('reject.sales_return_draft', 'draftId', 1),
      ('reject.purchase_return_draft', 'draftId', 2),
      ('leave.reject', 'requestId', 1),
      ('payroll.reject', 'runId', 1),
      ('journal.reject', 'entryId', journalId),
    ];
    for (var i = 0; i < staleCases.length; i++) {
      final c = staleCases[i];
      final stale = await exec({
        'id': 'm3-stale-$i',
        'type': c.$1,
        'params': {c.$2: c.$3, 'reason': 'stale version'},
        'expectedVersion': 999,
        'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(stale, {'status': 'rejected', 'reason': 'stale'}, reason: c.$1);
    }

    final cases = [
      ('reject.sales_return_draft', 'draftId', 1, 0),
      ('reject.purchase_return_draft', 'draftId', 2, 0),
      ('leave.reject', 'requestId', 1, 0),
      ('payroll.reject', 'runId', 1, 0),
      ('journal.reject', 'entryId', journalId, journalVersion),
    ];
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i];
      final result = await exec({
        'id': 'm3-required-reason-$i',
        'type': c.$1,
        'params': {c.$2: '${c.$3}'},
        'expectedVersion': c.$4,
        'user': {
          'globalId': userGlobalId,
          'permissions': const ['*'],
        },
      });
      expect(result, {
        'status': 'rejected',
        'reason': 'validation_failed',
      }, reason: c.$1);
    }
    expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    expect((await db.getReturnDraft(2))?.status, ReturnRecordStatus.draft);
    expect((await db.getLeaveRequest(1)).status, LeaveRequestStatus.submitted);
    expect((await db.getPayrollRun(1)).status, PayrollRunStatus.reviewed);
    expect(
      (db.select(db.journalEntries)..where((e) => e.id.equals(journalId)))
          .getSingle()
          .then((e) => e.isPosted),
      completion(false),
    );

    final accepted = [
      ('reject.sales_return_draft', 'draftId', 1, 0),
      ('reject.purchase_return_draft', 'draftId', 2, 0),
      ('leave.reject', 'requestId', 1, 0),
      ('payroll.reject', 'runId', 1, 0),
      ('journal.reject', 'entryId', journalId, journalVersion),
    ];
    for (var i = 0; i < accepted.length; i++) {
      final c = accepted[i];
      final result = await exec({
        'id': 'm3-actual-reject-$i',
        'type': c.$1,
        'params': {c.$2: c.$3, 'reason': 'rejection $i'},
        'expectedVersion': c.$4,
        'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(result['status'], 'done', reason: '${c.$1}: $result');
    }
    expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.rejected);
    expect((await db.getReturnDraft(2))?.status, ReturnRecordStatus.rejected);
    expect((await db.getLeaveRequest(1)).status, LeaveRequestStatus.rejected);
    await db.customStatement(
      "INSERT INTO hr_leave_types(code,name,is_paid,yearly_days,accrual) VALUES('m3_unlimited','M3 no entitlement',0,0,'none')",
    );
    final leaveType = await db
        .customSelect("SELECT id FROM hr_leave_types WHERE code='m3_unlimited'")
        .getSingle();
    final leaveTypeId = (leaveType.data['id'] as num).toInt();
    final leaveDate = DateTime.now().add(const Duration(days: 20));
    await db.customStatement(
      "INSERT INTO hr_leave_requests(employee_id,leave_type_id,start_date,end_date,days,status,global_id,row_version) VALUES(?,?,?,?,1,'submitted','m3-leave-approve',0)",
      [
        employeeId,
        leaveTypeId,
        leaveDate.millisecondsSinceEpoch ~/ 1000,
        leaveDate.millisecondsSinceEpoch ~/ 1000,
      ],
    );
    final leaveVersion = (await db
        .customSelect(
          "SELECT row_version FROM hr_leave_requests WHERE global_id='m3-leave-approve'",
        )
        .getSingle()
        .then((r) => (r.data['row_version'] as num).toInt()));
    final leaveApproved = await exec({
      'id': 'm3-leave-approve',
      'type': 'leave.approve',
      'params': {'requestId': '2'},
      'expectedVersion': leaveVersion,
      'user': {'globalId': userGlobalId, 'permissions': const []},
    });
    expect(leaveApproved['status'], 'done', reason: '$leaveApproved');
    expect((await db.getLeaveRequest(2)).status, LeaveRequestStatus.approved);

    expect((await db.getPayrollRun(1)).status, PayrollRunStatus.rejected);
    expect((await db.getPayrollRun(1)).net, 50);
    final replacementRunId = await db.createPayrollRun(
      year: 2026,
      month: 11,
      userId: userId,
    );
    expect(
      (await db.getPayrollRun(replacementRunId)).status,
      PayrollRunStatus.draft,
    );
    await db.customStatement(
      "UPDATE hr_payroll_runs SET status='reviewed', employee_count=1 WHERE id=?",
      [replacementRunId],
    );
    final replacementVersion = (await db
        .customSelect(
          'SELECT row_version FROM hr_payroll_runs WHERE id=?',
          variables: [Variable<int>(replacementRunId)],
        )
        .getSingle()
        .then((r) => (r.data['row_version'] as num).toInt()));
    final payrollApproved = await exec({
      'id': 'm3-payroll-approve',
      'type': 'payroll.approve',
      'params': {'runId': '$replacementRunId'},
      'expectedVersion': replacementVersion,
      'user': {'globalId': userGlobalId, 'permissions': const []},
    });
    expect(payrollApproved['status'], 'done', reason: '$payrollApproved');
    expect(
      (await db.getPayrollRun(replacementRunId)).status,
      PayrollRunStatus.approved,
    );
    expect((await db.getPayrollRun(replacementRunId)).net, 0);

    await db.setUserBranchAccess(userId, []);
    final account = (await db.select(db.accounts).get()).firstWhere(
      (account) => account.accountNature != 'view',
    );
    final approvalEntryId = await db.createDraftJournalEntry(
      description: 'M3 approval test',
      date: DateTime.now(),
      createdBy: 1,
      lines: [
        JournalLine(accountId: account.id, debit: 10),
        JournalLine(accountId: account.id, credit: 10),
      ],
    );
    final approvalEntryVersion = (await db
        .customSelect(
          'SELECT row_version FROM journal_entries WHERE id=?',
          variables: [Variable<int>(approvalEntryId)],
        )
        .getSingle()
        .then((r) => (r.data['row_version'] as num).toInt()));
    final journalApproved = await exec({
      'id': 'm3-journal-approve',
      'type': 'journal.approve',
      'params': {'entryId': '$approvalEntryId'},
      'expectedVersion': approvalEntryVersion,
      'user': {'globalId': userGlobalId, 'permissions': const []},
    });
    expect(journalApproved['status'], 'done', reason: '$journalApproved');
    expect(
      (db.select(db.journalEntries)..where((e) => e.id.equals(approvalEntryId)))
          .getSingle()
          .then((e) => e.isPosted),
      completion(true),
    );

    final makerEntryId = await db.createDraftJournalEntry(
      description: 'M3 Maker-Checker rejection test',
      date: DateTime.now(),
      createdBy: userId,
      lines: [
        JournalLine(accountId: account.id, debit: 10),
        JournalLine(accountId: account.id, credit: 10),
      ],
    );
    final makerVersion = (await db
        .customSelect(
          'SELECT row_version FROM journal_entries WHERE id=?',
          variables: [Variable<int>(makerEntryId)],
        )
        .getSingle()
        .then((row) => (row.data['row_version'] as num).toInt()));
    final makerResult = await exec({
      'id': 'm3-journal-maker-checker',
      'type': 'journal.approve',
      'params': {'entryId': '$makerEntryId'},
      'expectedVersion': makerVersion,
      'user': {'globalId': userGlobalId, 'permissions': const []},
    });
    expect(makerResult, {'status': 'rejected', 'reason': 'maker_checker'});
    final makerLedger = await db.remoteCommand(SignedAdminHarness.idFor('m3-journal-maker-checker'));
    expect(makerLedger?['status'], 'rejected');
    final savedMakerResult = Map<String, dynamic>.from(
      jsonDecode('${makerLedger?['result_json']}') as Map,
    );
    expect(savedMakerResult['reason'], 'maker_checker');
    expect(
      (db.select(db.journalEntries)
            ..where((entry) => entry.id.equals(makerEntryId)))
          .getSingle()
          .then((entry) => entry.isPosted),
      completion(false),
    );

    final journal = await db
        .customSelect(
          'SELECT status, approved_by FROM journal_entries WHERE id = ?',
          variables: [Variable<int>(journalId)],
        )
        .getSingle();
    expect(journal.data['status'], 'rejected');
    expect(journal.data['approved_by'], isNull);
  });

  test(
    'return rejection requires reason, checks version, and replays once',
    () async {
      await db.ensureReturnDraftsSchema();
      final permission =
          await (db.select(db.permissions)..where(
                (p) => p.code.equals(PermissionCodes.salesReturnApprove),
              ))
              .getSingle();
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: permission.id,
            ),
          );
      await db.customStatement(
        "INSERT INTO return_drafts(kind,status,original_invoice_id,branch_id,total,global_id,row_version) "
        "VALUES('sales','draft',9001,NULL,12.5,'m3-return-draft',4)",
      );

      Map<String, dynamic> command({
        int version = 4,
        String? reason,
        String id = 'm3-return-reject',
      }) {
        final params = <String, dynamic>{'draftId': '1'};
        if (reason != null) params['reason'] = reason;
        return {
          'id': id,
          'type': 'reject.sales_return_draft',
          'params': params,
          'expectedVersion': version,
          'user': {'globalId': userGlobalId, 'permissions': const []},
        };
      }

      final missingReason = await exec(
        command(id: 'm3-return-no-reason'),
      );
      expect(missingReason, {
        'status': 'rejected',
        'reason': 'validation_failed',
      });
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);

      final stale = await exec(
        command(version: 3, id: 'm3-return-stale', reason: 'سبب'),
      );
      expect(stale, {'status': 'rejected', 'reason': 'stale'});
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);

      final accepted = await exec(command(reason: '  سبب الرفض  '));
      expect(accepted['status'], 'done', reason: '$accepted');
      final replay = await exec(command(reason: '  سبب الرفض  '));
      expect(replay, accepted);
      expect(
        (await db.getReturnDraft(1))?.status,
        isNot(ReturnRecordStatus.draft),
      );
      final logs = await db
          .customSelect(
            "SELECT description FROM activity_logs WHERE entity_type='return_draft' AND entity_id=1",
          )
          .get();
      expect(logs, hasLength(1));
      expect(logs.single.data['description'], contains('سبب الرفض'));
    },
  );

  test(
    'same commandId and payload replays stored result; changed payload is rejected',
    () async {
      final command = {
        'id': 'm3-replay-1',
        'type': 'leave.approve',
        'params': {'requestId': '99'},
        'expectedVersion': 3,
        'user': {
          'globalId': userGlobalId,
          'permissions': ['hr_leave_approve'],
        },
      };
      final first = await exec(command);
      final replay = await exec(command);
      expect(replay, first);
      final changed = await exec({
        ...command,
        'params': {'requestId': '100'},
      });
      expect(changed, {'status': 'rejected', 'reason': 'command_id_conflict'});
      final ledger = await db.remoteCommand(SignedAdminHarness.idFor('m3-replay-1'));
      expect(ledger?['result_json'], isNotNull);
      expect(ledger?['payload_json'], contains('requestId'));
    },
  );

  test(
    'runtime persistence failure rolls the command back and ends as a final execution_failed rejection',
    () async {
      final permission =
          await (db.select(db.permissions)..where(
                (row) => row.code.equals(PermissionCodes.salesReturnApprove),
              ))
              .getSingle();
      await db
          .into(db.rolePermissions)
          .insert(
            RolePermissionsCompanion.insert(
              roleId: roleId,
              permissionId: permission.id,
            ),
          );
      await db.ensureReturnDraftsSchema();
      await db.customStatement(
        "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) VALUES('sales','draft',9901,1,'m3-runtime-failure',0)",
      );
      await db.customStatement('''
      CREATE TRIGGER fail_remote_command_result
      BEFORE UPDATE ON remote_commands
      BEGIN
        SELECT RAISE(ABORT, 'temporary database failure');
      END
    ''');

      // CON-C: it used to throw out of `execute` (the worker swallowed it and
      // the command was redelivered forever, with no audit row). It is now a
      // final refusal; the rolled-back command leaves no ledger row.
      final result = await exec({
          'id': 'm3-runtime-failure',
          'type': 'reject.sales_return_draft',
          'params': {'draftId': '1', 'reason': 'reject'},
          'expectedVersion': 0,
          'user': {'globalId': userGlobalId, 'permissions': const []},
      });
      expect(result, {'status': 'rejected', 'reason': 'execution_failed'});

      expect(await db.remoteCommand(SignedAdminHarness.idFor('m3-runtime-failure')), isNull);
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    },
  );

  test(
    'relay polls, executes, and posts a final result with the same command id',
    () async {
      final posted = Completer<Map<String, dynamic>>();
      final executed = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.url.path == '/desktop/relay/next') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'cloud-command-42',
                  'type': 'leave.approve',
                  'params': {'requestId': '7'},
                  'expectedVersion': '3',
                  'user': {'globalId': 'remote-user'},
                },
              ],
            }),
            200,
          );
        }
        posted.complete(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{"results":[]}', 200);
      });
      final worker = CloudRelayWorker(
        api: CloudLinkApi(
          const CloudLinkCredentials(
            baseUrl: 'https://cloud.example',
            linkId: 'desktop-link',
            secret: 'secret',
          ),
          client: client,
        ),
        executor: _TestCommandHandler((command) async {
          executed.add(command);
          return {
            'status': 'done',
            'result': {'requestId': '7'},
          };
        }),
      );

      worker.start();
      final body = await posted.future.timeout(const Duration(seconds: 2));
      worker.stop();

      expect(executed.single['id'], 'cloud-command-42');
      final results = (body['results'] as List).cast<Map>();
      expect(results.single['id'], 'cloud-command-42');
      expect(results.single['status'], 'done');
    },
  );

  test(
    'relay leaves a command unacknowledged after transient executor failure',
    () async {
      final executed = Completer<void>();
      var resultPostCount = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/desktop/relay/next') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'cloud-command-retry',
                  'type': 'leave.approve',
                  'params': {'requestId': '7'},
                  'expectedVersion': '3',
                  'user': {'globalId': 'remote-user'},
                },
              ],
            }),
            200,
          );
        }
        resultPostCount++;
        return http.Response('{"results":[]}', 200);
      });
      final worker = CloudRelayWorker(
        api: CloudLinkApi(
          const CloudLinkCredentials(
            baseUrl: 'https://cloud.example',
            linkId: 'desktop-link',
            secret: 'secret',
          ),
          client: client,
        ),
        executor: _TestCommandHandler((_) async {
          executed.complete();
          throw Exception('temporary database failure');
        }),
      );

      worker.start();
      await executed.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(Duration.zero);
      worker.stop();

      expect(resultPostCount, 0);
    },
  );
}

class _TestCommandHandler implements AdminCommandHandler {
  _TestCommandHandler(this.handler);

  final Future<Map<String, Object?>> Function(Map<String, dynamic>) handler;

  @override
  Future<Map<String, Object?>> execute(Map<String, dynamic> command) =>
      handler(command);
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubAudit implements IAuditRepository {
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
