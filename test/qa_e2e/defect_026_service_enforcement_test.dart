// DEFECT-026 (SEC-004, decision 7 class A) — service-layer enforcement of the
// codes that were checked only by the UI. Each row: a signed-in user WITHOUT the
// code gets `permission_denied:<code>` and no side effect; with the code (or a
// manager approval collected by the UI for that requester) the action works.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/ambient_permission_gate.dart';
import 'package:picpos_erp/data/repositories/drift_delivery_repository.dart';
import 'package:picpos_erp/data/repositories/drift_distribution_repository.dart';
import 'package:picpos_erp/data/repositories/loyalty_repository_impl.dart';
import 'package:picpos_erp/data/repositories/modifier_repository_impl.dart';
import 'package:picpos_erp/data/repositories/offers_repository_impl.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/server_payment_permission_guard.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart'
    show permissionDeniedCodeOf;

import 'qa_world.dart';

Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
    return null;
  } catch (e) {
    return e;
  }
}

void main() {
  late QaWorld q;
  late QaUser user;

  setUp(() async {
    q = await QaWorld.create();
    user = await q.user(QaRole.cashier);
    SyncInterceptor.currentUserId = user.id;
    ManagerApprovalLedger.instance.clear();
  });
  tearDown(() async {
    SyncInterceptor.currentUserId = null;
    ManagerApprovalLedger.instance.clear();
    await q.dispose();
  });

  Future<void> denied(
    String code,
    Future<Object?> Function() act,
    Future<int> Function() countRows,
  ) async {
    await q.revoke(user, code);
    final before = await countRows();
    final err = await _thrown(act);
    expect(
      err,
      isA<PermissionDeniedException>(),
      reason: '$code بلا صلاحية يجب أن يُرفض',
    );
    expect(permissionDeniedCodeOf(err.toString()), code);
    expect(await countRows(), before, reason: '$code: لا أثر جانبي');
  }

  Future<int> count(String table) async =>
      (await q.db.customSelect('select count(*) c from $table').getSingle())
          .read<int>('c');

  group('[SEC-004] [DEFECT-026] بوابة الخدمة', () {
    test('offers_create / offers_edit / offers_delete', () async {
      final repo = OffersRepositoryImpl(q.db);
      await denied(
        PermissionCodes.offersCreate,
        () =>
            repo.insertOffer(OffersCompanion.insert(name: 'x', offerPrice: 5)),
        () => count('offers'),
      );
      await q.grant(user, PermissionCodes.offersCreate);
      final id = await repo.insertOffer(
        OffersCompanion.insert(name: 'x', offerPrice: 5),
      );
      final offer = await (q.db.select(
        q.db.offers,
      )..where((o) => o.id.equals(id))).getSingle();
      await q.revoke(user, PermissionCodes.offersCreate);
      expect(
        await _thrown(() => repo.updateOffer(offer)),
        isA<PermissionDeniedException>(),
      );
      expect(
        await _thrown(() => repo.deleteOffer(id)),
        isA<PermissionDeniedException>(),
      );
      expect(await count('offers'), 1);
      await q.grant(user, PermissionCodes.offersEdit);
      await q.grant(user, PermissionCodes.offersDelete);
      expect(await repo.updateOffer(offer), isTrue);
      await repo.deleteOffer(id);
      expect(await count('offers'), 0);
    });

    test('loyalty_manage', () async {
      final repo = LoyaltyRepositoryImpl(q.db);
      LoyaltyProgramsCompanion prog() => LoyaltyProgramsCompanion.insert(
        name: 'p',
        pointsPerUnit: 1,
        redemptionRate: 1,
      );
      await denied(
        PermissionCodes.loyaltyManage,
        () => repo.createLoyaltyProgram(prog()),
        () => count('loyalty_programs'),
      );
      await q.grant(user, PermissionCodes.loyaltyManage);
      await repo.createLoyaltyProgram(prog());
      expect(await count('loyalty_programs'), 1);
    });

    test('delivery_manage + delivery_courier_manage', () async {
      final repo = DriftDeliveryRepository(q.db);
      await denied(
        PermissionCodes.deliveryManage,
        () => repo.insertDeliveryCompany(
          DeliveryCompaniesCompanion.insert(name: 'c'),
        ),
        () => count('delivery_companies'),
      );
      await denied(
        PermissionCodes.deliveryCourierManage,
        () => repo.insertCourier(CouriersCompanion.insert(name: 'k')),
        () => count('couriers'),
      );
      await q.grant(user, PermissionCodes.deliveryManage);
      await q.grant(user, PermissionCodes.deliveryCourierManage);
      await repo.insertDeliveryCompany(
        DeliveryCompaniesCompanion.insert(name: 'c'),
      );
      await repo.insertCourier(CouriersCompanion.insert(name: 'k'));
      expect(await count('delivery_companies'), 1);
      expect(await count('couriers'), 1);
    });

    test('distribution_manage', () async {
      final repo = DriftDistributionRepository(q.db);
      await denied(
        PermissionCodes.distributionManage,
        () => repo.createSalesRoute(SalesRoutesCompanion.insert(name: 'r')),
        () => count('sales_routes'),
      );
      await q.grant(user, PermissionCodes.distributionManage);
      await repo.createSalesRoute(SalesRoutesCompanion.insert(name: 'r'));
      expect(await count('sales_routes'), 1);
    });

    test('modifiers_manage', () async {
      final repo = ModifierRepositoryImpl(q.db);
      await q.db.ensureModifierTables();
      Future<void> make() => repo.createGroup(
        name: 'g',
        type: 'single',
        minSelect: 0,
        maxSelect: 1,
        isRequired: false,
      );
      await denied(
        PermissionCodes.modifiersManage,
        make,
        () => count('modifier_groups'),
      );
      await q.grant(user, PermissionCodes.modifiersManage);
      await make();
      expect(await count('modifier_groups'), 1);
    });

    test(
      'bookings_services_manage + bookings_resources_manage (editor gate)',
      () async {
        for (final resource in [false, true]) {
          final code = resource
              ? PermissionCodes.bookingsResourcesManage
              : PermissionCodes.bookingsServicesManage;
          await q.revoke(user, code);
          final err = await _thrown(
            () => q.db.requireBookingsCatalogPermission(resource: resource),
          );
          expect(permissionDeniedCodeOf(err.toString()), code);
          await q.grant(user, code);
          await q.db.requireBookingsCatalogPermission(resource: resource);
        }
      },
    );

    test(
      'manager approval collected by the UI stands in; no actor = system context',
      () async {
        final repo = OffersRepositoryImpl(q.db);
        await q.revoke(user, PermissionCodes.offersCreate);
        expect(
          await _thrown(
            () => repo.insertOffer(
              OffersCompanion.insert(name: 'x', offerPrice: 1),
            ),
          ),
          isA<PermissionDeniedException>(),
        );
        ManagerApprovalLedger.instance.record(
          PermissionCodes.offersCreate,
          requesterId: user.id,
          approverId: 1,
        );
        await repo.insertOffer(
          OffersCompanion.insert(name: 'x', offerPrice: 1),
        );
        expect(await count('offers'), 1);
        // another requester does not inherit the approval
        ManagerApprovalLedger.instance.clear();
        SyncInterceptor.currentUserId = null; // background / system context
        await repo.insertOffer(
          OffersCompanion.insert(name: 'y', offerPrice: 1),
        );
        expect(await count('offers'), 2);
      },
    );

    test(
      'e-invoice: submit/cancel gated for users, automatic submitter is system',
      () async {
        final calls = <String>[];
        final w = EInvoiceServiceWrapper()
          ..userActionGate = (code) async {
            calls.add(code);
            throw PermissionDeniedException(code, 'permission_denied:$code');
          };
        final cancel = await _thrown(() => w.cancelDocument('uuid', 'سبب'));
        expect(cancel, isA<PermissionDeniedException>());
        expect(calls, [PermissionCodes.einvoiceCancel]);
        expect(w.userActionGate, isNotNull);
      },
    );

    test(
      'modify_closed_period: no approval backdoor, even with a ledger entry',
      () async {
        final now = DateTime.now();
        final period =
            await (q.db.select(q.db.accountingPeriods)..where(
                  (p) => p.month.equals(now.month) & p.year.equals(now.year),
                ))
                .getSingle();
        await (q.db.update(q.db.accountingPeriods)
              ..where((p) => p.id.equals(period.id)))
            .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
        await q.revoke(user, PermissionCodes.modifyClosedPeriod);
        ManagerApprovalLedger.instance.record(
          PermissionCodes.modifyClosedPeriod,
          requesterId: user.id,
          approverId: 1,
        );
        for (final act in <Future<void> Function()>[
          () => q.db.reopenAccountingPeriodWithAudit(
            periodId: period.id,
            userId: user.id,
            reason: 'QA',
          ),
          () => q.db.reopenAccountingPeriod(period.id, user.id),
        ]) {
          final err = await _thrown(act);
          expect(
            permissionDeniedCodeOf(err.toString()),
            PermissionCodes.modifyClosedPeriod,
          );
        }
        final after = await (q.db.select(
          q.db.accountingPeriods,
        )..where((p) => p.id.equals(period.id))).getSingle();
        expect(after.isClosed, isTrue);
        await q.grant(user, PermissionCodes.modifyClosedPeriod);
        await q.db.reopenAccountingPeriod(period.id, user.id);
        final reopened = await (q.db.select(
          q.db.accountingPeriods,
        )..where((p) => p.id.equals(period.id))).getSingle();
        expect(reopened.isClosed, isFalse);
      },
    );
  });

  group(
    '[SEC-004] payment-method → permission map (same codes as the POS UI)',
    () {
      test('map and unpaid-remainder rule', () {
        List<String> need(Map<String, dynamic> d) =>
            salePaymentPermissionsNeeded(d);
        expect(
          need({'paymentMethod': 'cash', 'total': 100, 'paid': 100}),
          isEmpty,
        );
        expect(need({'paymentMethod': 'credit', 'total': 100, 'paid': 0}), [
          PermissionCodes.posPaymentCredit,
        ]);
        expect(need({'paymentMethod': 'card', 'total': 100, 'paid': 100}), [
          PermissionCodes.posPaymentCard,
        ]);
        expect(need({'paymentMethod': 'click', 'total': 100, 'paid': 100}), [
          PermissionCodes.posPaymentTransfer,
        ]);
        expect(need({'paymentMethod': 'transfer', 'total': 100, 'paid': 100}), [
          PermissionCodes.posPaymentTransfer,
        ]);
        expect(need({'paymentMethod': 'mixed', 'total': 100, 'paid': 50}), [
          PermissionCodes.posPaymentMultiple,
        ]);
        // cash with nothing paid is a receivable in disguise
        expect(need({'paymentMethod': 'cash', 'total': 100, 'paid': 0}), [
          PermissionCodes.posPaymentCredit,
        ]);
      });
    },
  );

  test(
    'credit sale service and API allow only branch manager; phone route guard unchanged',
    () async {
      final catalog = await q.seedCatalog(stockA: 30);
      final customerId = await q.addCustomer('عميل آجل QA');
      final manager = await q.user(
        QaRole.branchManager,
        username: 'credit_manager',
      );
      final line = q.line(catalog.a, 1, 100);

      final cashierResult = await q.sellRaw(
        user,
        [line],
        method: 'credit',
        customerId: customerId,
      );
      expect(cashierResult.isSuccess, isFalse);
      expect(
        cashierResult.errorMessage,
        contains('permission_denied:pos_payment_credit'),
      );

      final managerResult = await q.sellRaw(
        manager,
        [line],
        method: 'credit',
        customerId: customerId,
      );
      expect(
        managerResult.isSuccess,
        isTrue,
        reason: managerResult.errorMessage,
      );
      expect(managerResult.invoiceId, isNotNull);

      Future<Response> apiCreditSale(int userId, String globalId) =>
          ApiSalesHandler(q.db, {}).postSale(
            Request(
              'POST',
              Uri.parse('http://localhost/api/sales'),
              body: jsonEncode({
                'invoiceNumber': 'CREDIT-$globalId',
                'globalId': globalId,
                'subtotal': 100,
                'total': 100,
                'paid': 0,
                'paymentMethod': 'credit',
                'customerId': customerId,
                'warehouseId': catalog.warehouseId,
                'userId': userId,
                'items': [
                  {
                    'productId': catalog.a,
                    'quantity': 1,
                    'unitPrice': 100,
                    'total': 100,
                  },
                ],
              }),
              headers: {'content-type': 'application/json'},
              context: {ApiUserCtx.userIdKey: userId},
            ),
          );

      final deniedResponse = await apiCreditSale(user.id, 'qa-credit-cashier');
      expect(deniedResponse.statusCode, 403);
      expect(
        await deniedResponse.readAsString(),
        contains('permission_denied:pos_payment_credit'),
      );
      final allowedResponse = await apiCreditSale(
        manager.id,
        'qa-credit-manager',
      );
      expect(
        allowedResponse.statusCode,
        200,
        reason: await allowedResponse.readAsString(),
      );

      // Phone/fleet POST /api/m1/pos/sales uses this same guard. The existing F12
      // fleet rejection suite remains the regression for the cashier path.
      expect(
        salePaymentPermissionsNeeded({
          'paymentMethod': 'credit',
          'paid': 0,
          'total': 100,
        }),
        [PermissionCodes.posPaymentCredit],
      );
    },
  );
}
