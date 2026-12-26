// PERM-1: deleting or cancelling a document asks for its delete permission in
// the data layer, through the providers and the signed-in user the screens use.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/presentation/screens/purchases/purchase_invoices_controller.dart';
import 'package:picpos_erp/presentation/screens/sales_invoices_controller.dart';
import 'package:picpos_erp/services/permission_enforcer.dart';

import '../integration_pg/_support/pay1_voucher_flow.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.user);
  final User user;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true, userWithRole: UserWithRole(user: user));
}

class _Desk {
  _Desk(this.v, this.user, this.screen);
  final VoucherFlow v;
  final User user;
  final ProviderContainer screen;
  AppDatabase get db => v.db;

  /// A signed-in user whose role holds [codes] and nothing else.
  static Future<_Desk> create(List<String> codes) async {
    final db = AppDatabase.forTesting();
    final v = await VoucherFlow.create(db);
    final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'perm1', isSystemRole: const Value(false)));
    for (final code in codes) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
    final userId = await db.createUser(
        username: 'perm1', password: 'perm1-pw', displayName: 'p', roleId: roleId);
    final user = await (db.select(db.users)..where((u) => u.id.equals(userId)))
        .getSingle();
    final screen = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider
          .overrideWith((ref) => v.f.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _SignedIn(user)),
    ]);
    addTearDown(() async {
      // The sales list keeps refreshing after the call under test returns.
      await Future<void>.delayed(const Duration(seconds: 2));
      screen.dispose();
      v.f.container.dispose();
      await db.close();
    });
    return _Desk(v, user, screen);
  }

  Future<String> purchaseStatus(int id) async =>
      (await (db.select(db.purchaseInvoices)..where((i) => i.id.equals(id)))
              .getSingle())
          .status;

  Future<double> balance(int partyId) async =>
      (await db.getPartyById(partyId))!.balance;
}

Matcher _denied(String code) => throwsA(isA<PermissionDeniedException>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.message, 'message', contains(code)));

void main() {
  test('an unpaid purchase is not deleted or cancelled without purchases_delete',
      () async {
    final desk = await _Desk.create(const []);
    final c = await desk.v.buy('supplier');
    final repo = desk.screen.read(purchasesRepositoryProvider);

    await expectLater(
        repo.deleteInvoice(c.invoiceId), _denied('purchases_delete'));
    await expectLater(
        repo.voidInvoice(c.invoiceId), _denied('purchases_delete'));
    await expectLater(
        desk.screen
            .read(purchaseInvoicesControllerProvider.notifier)
            .deleteInvoice(c.invoiceId, 'n', 1000),
        _denied('purchases_delete'));

    expect(await desk.purchaseStatus(c.invoiceId), isNot('voided'));
    expect(await desk.balance(c.partyId), 1000);
  });

  test('a holder of purchases_delete cancels it', () async {
    final desk = await _Desk.create([PermissionCodes.purchasesDelete]);
    final c = await desk.v.buy('supplier');

    await desk.screen
        .read(purchasesRepositoryProvider)
        .deleteInvoice(c.invoiceId);

    expect(await desk.purchaseStatus(c.invoiceId), 'voided');
    expect(await desk.balance(c.partyId), 0);
  });

  test('a sale is not cancelled without sales_delete, and is with it', () async {
    for (final allowed in [false, true]) {
      final desk = await _Desk.create(
          [if (allowed) PermissionCodes.salesDelete]);
      await desk.db.setSetting('invoice_edit_policy', 'open');
      final c = await desk.v.f.sell('customer');
      final cancel = desk.screen
          .read(salesInvoicesControllerProvider.notifier)
          .deleteInvoice(c.invoiceId, 'n', 1000);

      if (allowed) {
        await cancel;
      } else {
        await expectLater(cancel, _denied('sales_delete'));
      }
      expect((await desk.v.f.invoice(c)).status,
          allowed ? 'voided' : isNot('voided'));
      expect(await desk.balance(c.partyId), allowed ? 0 : 1000);
    }
  });

  test('the manager password on the sales screen allows that one deletion',
      () async {
    final desk = await _Desk.create(const []);
    await desk.db.setSetting('invoice_edit_policy', 'open');
    final first = await desk.v.f.sell('first');
    final second = await desk.v.f.sell('second');
    final controller =
        desk.screen.read(salesInvoicesControllerProvider.notifier);
    final adminRole = (await desk.db
            .customSelect("SELECT role_id FROM users WHERE username = 'admin'")
            .getSingle())
        .read<int>('role_id');
    await desk.db.createUser(
        username: 'perm1_mgr',
        password: 'mgr-9911',
        displayName: 'm',
        roleId: adminRole);

    expect(await controller.verifyAdminPassword('mgr-9911'), isTrue);
    await controller.deleteInvoice(first.invoiceId, 'n', 1000);
    await expectLater(controller.deleteInvoice(second.invoiceId, 'n', 1000),
        _denied('sales_delete'));

    expect((await desk.v.f.invoice(first)).status, 'voided');
    expect((await desk.v.f.invoice(second)).status, isNot('voided'));
  });

  test('a purchase return is not edited or emptied without its permissions',
      () async {
    final desk = await _Desk.create(const []);
    final c = await desk.v.buy('supplier');
    await desk.v.returnUnits(c, 4);
    final repo = desk.screen.read(purchasesRepositoryProvider);
    final invoice = (await desk.db.getPurchaseInvoiceById(c.invoiceId))!;
    final line = (await desk.db.getPurchaseInvoiceItems(c.invoiceId)).single;
    Future<double> edit(double units) => repo.editPurchaseReturn(
          invoice: invoice,
          newReturnItems: [
            PurchaseReturnItem(
                itemId: line.id,
                productId: line.productId,
                returnQuantity: units,
                unitCost: line.unitCost,
                taxAmount: 0,
                originalQuantity: line.quantity),
          ],
        );
    final before = await desk.balance(c.partyId);

    await expectLater(edit(0), _denied('purchases_return_delete'));
    await expectLater(edit(2), _denied('purchases_return_edit'));

    expect(await desk.balance(c.partyId), before);
  });

  test('a purchase is not edited without purchases_edit', () async {
    final desk = await _Desk.create(const []);
    final c = await desk.v.buy('supplier');

    await expectLater(
        desk.screen.read(purchasesRepositoryProvider).updateInvoice(
            UpdatePurchaseInvoiceParams(
                invoiceId: c.invoiceId,
                supplierId: c.partyId,
                warehouseId: desk.v.f.warehouseId,
                userId: desk.user.id,
                items: [
                  PurchaseItemParams(
                      productId: desk.v.f.productId,
                      quantity: 11,
                      unitCost: 100,
                      salePrice: 0,
                      taxRate: 0,
                      taxAmount: 0),
                ],
                paid: 0,
                paymentMethod: 'credit')),
        throwsA(isA<PermissionDeniedException>()));
    expect(await desk.balance(c.partyId), 1000);
  });
}
