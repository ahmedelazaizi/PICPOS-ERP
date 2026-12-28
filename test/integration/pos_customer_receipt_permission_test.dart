// POS-1 (2): صلاحية `pos_customer_receipt` — المنح الافتراضي، قواعد الخدمة،
// مسار المضيف `POST /api/receipts`، والزرّ والحوار في البيع السريع.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_customer_receipt_button.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/permission_enforcer.dart';
import 'package:picpos_erp/services/pos_customer_receipt_grant.dart';
import 'package:picpos_erp/services/pos_customer_receipt_rules.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';
import 'package:shelf/shelf.dart';

import '../scenarios/scenario_world.dart';

class _AccountingOptions implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  Future<List<Account>> getAllAccounts() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true,
      userWithRole: UserWithRole(
        user: User(
            id: userId,
            username: 'scenario_user',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'كاشير',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: DateTime(2026),
            rowVersion: 1),
      ));
}

const _code = PermissionCodes.posCustomerReceipt;

/// ورديّة على فرعٍ فيه درجان: درجنا [own]، و[other] درج زميل.
Future<
    ({
      int branch,
      int own,
      int other,
      int bank,
      int sharedBank,
      int foreignBank,
      int foreignBranch,
      int ownCenter,
      int foreignCenter,
    })> _twoDrawers(ScenarioWorld w) async {
  Future<int> center(String code) => w.db.into(w.db.costCenters).insert(
      CostCentersCompanion.insert(name: 'مركز $code', code: code));
  Future<int> branchOf(String code, int costCenter) =>
      w.db.into(w.db.branches).insert(BranchesCompanion.insert(
          name: 'فرع $code',
          code: Value(code),
          costCenterId: Value(costCenter)));
  final ownCenter = await center('CC-A');
  final foreignCenter = await center('CC-B');
  final branch = await branchOf('BA', ownCenter);
  final foreignBranch = await branchOf('BB', foreignCenter);
  Future<int> safe(String name, {int? at, String type = 'cash'}) =>
      w.db.into(w.db.safes).insert(SafesCompanion.insert(
          name: name, safeType: Value(type), branchId: Value(at)));
  final own = await safe('درج ١', at: branch);
  final other = await safe('درج ٢', at: branch);
  // LOCK-1: درجُ الوردية هو الصندوقُ المخصَّص للكاشير، لا أولُ درجٍ في فرعه.
  await w.db.mirrorCashDrawerOwner(own, w.userId);
  await w.db.customStatement(
      'UPDATE shifts SET branch_id = ? WHERE user_id = ?', [branch, w.userId]);
  return (
    branch: branch,
    own: own,
    other: other,
    bank: await safe('بنك الفرع', at: branch, type: 'bank'),
    sharedBank: await safe('بنك مشترك', type: 'bank'),
    foreignBank: await safe('بنك آخر', at: foreignBranch, type: 'bank'),
    foreignBranch: foreignBranch,
    ownCenter: ownCenter,
    foreignCenter: foreignCenter,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default grants: advanced cashier, accountant, financial and branch '
      'manager — not the basic cashier', () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    Future<bool> granted(String role) async => (await w.db.customSelect(
          'SELECT 1 FROM role_permissions rp '
          'JOIN roles r ON r.id = rp.role_id '
          'JOIN permissions p ON p.id = rp.permission_id '
          'WHERE r.name = ? AND p.code = ?',
          variables: [Variable<String>(role), Variable<String>(_code)],
        ).get())
            .isNotEmpty;

    for (final role in ['كاشير متقدم', 'محاسب', 'مدير مالي', 'مدير فرع']) {
      expect(await granted(role), isTrue, reason: role);
    }
    expect(await granted('كاشير'), isFalse);
  });

  test('upgraded install: granted once, a later removal is kept, and no other '
      'removed default comes back', () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    Future<void> revoke(String role, String code) => w.db.customStatement(
        'DELETE FROM role_permissions WHERE '
        'role_id = (SELECT id FROM roles WHERE name = ?) AND '
        'permission_id = (SELECT id FROM permissions WHERE code = ?)',
        [role, code]);
    Future<bool> has(String role, String code) async => (await w.db.customSelect(
          'SELECT 1 FROM role_permissions rp '
          'JOIN roles r ON r.id = rp.role_id '
          'JOIN permissions p ON p.id = rp.permission_id '
          'WHERE r.name = ? AND p.code = ?',
          variables: [Variable<String>(role), Variable<String>(code)],
        ).get())
            .isNotEmpty;
    for (final role in kPosCustomerReceiptDefaultRoles) {
      await revoke(role, _code);
    }
    await revoke('كاشير متقدم', PermissionCodes.posReturn);
    await w.db.customStatement('DELETE FROM settings WHERE key = ?',
        [kPosCustomerReceiptGrantFlag]);

    await RoleGrantPreflightService(w.db).grantMissingDefaultsOnce();
    expect(await has('محاسب', _code), isTrue);
    expect(await has('كاشير', _code), isFalse);
    expect(await has('كاشير متقدم', PermissionCodes.posReturn), isFalse);

    await revoke('محاسب', _code);
    await RoleGrantPreflightService(w.db).grantMissingDefaultsOnce();
    expect(await has('محاسب', _code), isFalse);
  });

  group('service rules', () {
    late ScenarioWorld w;
    late int customer;

    setUp(() async {
      w = await ScenarioWorld.create();
      customer = await w.addCustomer('عميل القبض');
    });
    tearDown(() => w.dispose());

    Future<void> require({
      int? party,
      int? safe,
      String category = 'customer_payment',
      double amount = 10,
      double discount = 0,
      int? account,
      String? paperType,
    }) =>
        PosCustomerReceiptRules.require(
          w.db,
          userId: w.userId,
          partyId: party ?? customer,
          safeId: safe ?? w.cashSafeId,
          category: category,
          amount: amount,
          discount: discount,
          linkedAccountId: account,
          paperType: paperType,
        );

    Matcher rejected() => throwsA(isA<PosReceiptRejected>());

    test('denied without the permission', () async {
      await expectLater(require(), throwsA(isA<PermissionDeniedException>()));
    });

    test('allowed only as a plain customer collection into the drawer',
        () async {
      await w.grant(_code);
      await require();

      await expectLater(require(discount: 1), rejected());
      await expectLater(require(amount: -10), rejected());
      await expectLater(require(amount: 0), rejected());
      await expectLater(require(paperType: 'cheque'), rejected());
      await expectLater(require(account: 1), rejected());
      await expectLater(require(category: 'other'), rejected());
      final cash = (await w.db.systemPartyId(kSystemRoleCashCustomer))!;
      await expectLater(require(party: cash), rejected());

      final branch = await w.db.into(w.db.branches).insert(
          BranchesCompanion.insert(name: 'فرع آخر', code: const Value('B2')));
      final foreignDrawer = await w.db.into(w.db.safes).insert(
          SafesCompanion.insert(name: 'درج فرع آخر', branchId: Value(branch)));
      await expectLater(require(safe: foreignDrawer), rejected());
    });

    test('needs an open shift', () async {
      await w.grant(_code);
      await w.db.customStatement("UPDATE shifts SET status = 'closed'");
      await expectLater(require(), rejected());
    });

    // POS-2: درجان في الفرع نفسه.
    test('cash goes into the own shift drawer only; a non-cash account must be '
        'of the shift branch or shared', () async {
      await w.grant(_code);
      final s = await _twoDrawers(w);
      await require(safe: s.own);
      await expectLater(require(safe: s.other), rejected());
      await require(safe: s.bank);
      await require(safe: s.sharedBank);
      await expectLater(require(safe: s.foreignBank), rejected());
    });
  });

  group('POST /api/receipts', () {
    late ScenarioWorld w;
    late ApiDataHandler handler;
    late int customer;

    setUp(() async {
      w = await ScenarioWorld.create();
      handler = ApiDataHandler(w.db, {});
      customer = await w.addCustomer('عميل المضيف');
    });
    tearDown(() => w.dispose());

    Future<Response> post(
            {double discount = 0,
            String id = 'rcp-1',
            Map<String, Object?> extra = const {}}) =>
        handler.postReceipt(Request(
          'POST',
          Uri.parse('http://host/api/receipts'),
          body: jsonEncode({
            'amount': 25,
            'discount': discount,
            'category': 'customer_payment',
            'partyId': customer,
            'safeId': w.cashSafeId,
            'userId': 1,
            'globalId': id,
            ...extra,
          }),
          context: {ApiUserCtx.userIdKey: w.userId},
        ));

    test('neither permission: refused', () async {
      expect((await post()).statusCode, 403);
      expect(await w.db.select(w.db.safeTransactions).get(), isEmpty);
    });

    test('quick-sale permission alone: the constrained shape only, booked to '
        'the signed-in cashier', () async {
      await w.grant(_code);

      expect((await post(discount: 5, id: 'rcp-0')).statusCode, 403);
      expect(await w.db.select(w.db.safeTransactions).get(), isEmpty);

      final ok = await post();
      expect(ok.statusCode, 200, reason: await ok.readAsString());
      final txn = (await w.db.select(w.db.safeTransactions).get()).single;
      expect(txn.userId, w.userId);
      expect(txn.safeId, w.cashSafeId);
      expect(txn.partyId, customer);
      expect(await w.partyBalance(customer), closeTo(-25, kEps));
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('another drawer of the same branch is refused; branch and cost center '
        'come from the shift, not the request', () async {
      await w.grant(_code);
      final s = await _twoDrawers(w);

      expect((await post(id: 'rcp-o', extra: {'safeId': s.other})).statusCode,
          403);
      expect(await w.db.select(w.db.safeTransactions).get(), isEmpty);

      final ok = await post(extra: {
        'safeId': s.own,
        'branchId': s.foreignBranch,
        'costCenterId': s.foreignCenter,
      });
      expect(ok.statusCode, 200, reason: await ok.readAsString());
      final txn = (await w.db.select(w.db.safeTransactions).get()).single;
      expect(txn.costCenterId, s.ownCenter);
      final entries = await w.db.select(w.db.journalEntries).get();
      expect(entries.map((e) => e.branchId).toSet(), {s.branch});
    });

    test('a quick-sale receipt is constrained even for a treasury user',
        () async {
      await w.grant(_code);
      await w.grant(PermissionCodes.treasuryReceiptsCreate);
      final s = await _twoDrawers(w);
      final res = await post(extra: {'safeId': s.other, 'posReceipt': true});
      expect(res.statusCode, 403);
      expect(await w.db.select(w.db.safeTransactions).get(), isEmpty);
    });

    // POS-5.
    test('an expired approval is reported for the quick-sale permission',
        () async {
      await w.grant(_code);
      await w.db.customStatement(
          "UPDATE role_permissions SET grant_mode = 'conditional' WHERE "
          'permission_id = (SELECT id FROM permissions WHERE code = ?)',
          [_code]);
      final res = await post(extra: {'posReceipt': true});
      expect(res.statusCode, 403);
      final body = await res.readAsString();
      expect(body, contains('approval_required'));
      expect(body, contains(_code));
    });
  });

  group('quick-sale screen', () {
    Future<void> pumpButton(
        WidgetTester tester, ProviderContainer container) async {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate
          ],
          supportedLocales: const [Locale('ar')],
          locale: const Locale('ar'),
          home: const Scaffold(
              body: Row(children: [
            Expanded(child: PicPosCustomerReceiptButton())
          ])),
        ),
      ));
    }

    testWidgets('the button is hidden without the permission', (tester) async {
      final container = ProviderContainer(overrides: [
        currentUserPermissionsProvider
            .overrideWith((ref) async => const ['treasury_receipts_create']),
      ]);
      addTearDown(container.dispose);
      await pumpButton(tester, container);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_customer_receipt_button')),
          findsNothing);
    });

    testWidgets('the dialog collects into the shift drawer, allocates the open '
        'invoice and leaves the cart alone', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late ScenarioWorld world;
      late Party customer;
      late int invoiceId;
      late SafeData drawer;
      late CartItemEntity cartLine;
      await tester.runAsync(() async {
        world = await ScenarioWorld.create();
        await world.grant(_code);
        final id = await world.addCustomer('عميل الدين');
        final product = await world.addProduct('P', price: 5, stock: 4);
        invoiceId = (await world.sell([world.line(product, 1, 5)],
                customerId: id, method: 'credit'))
            .invoiceId!;
        customer = (await world.db.getPartyById(id))!;
        cartLine = world.line(product, 2, 5);
        final s = (await world.db.getSafeById(world.cashSafeId))!;
        drawer = SafeData(
            id: s.id,
            name: s.name,
            safeType: s.safeType,
            balance: s.balance,
            isDefault: s.isDefault,
            isActive: s.isActive);
      });
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(world.db),
        accountingServiceProvider.overrideWith(
            (ref) => world.container.read(accountingServiceProvider)),
        accountingRepositoryProvider.overrideWithValue(_AccountingOptions()),
        authProvider.overrideWith(() => _SignedIn(world.userId)),
        isClientModeProvider.overrideWithValue(false),
        allPartiesProvider.overrideWith((ref) => Stream.value([customer])),
        scopedSafesProvider.overrideWith((ref) => Stream.value([drawer])),
        currentUserPermissionsProvider.overrideWith((ref) async => [_code]),
      ]);
      addTearDown(container.dispose);
      await pumpButton(tester, container);

      Future<void> beat([int count = 25]) async {
        for (var i = 0; i < count; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await beat();
      final cart = container.read(cartControllerProvider.notifier);
      cart.state = container.read(cartControllerProvider).copyWith(
          items: [cartLine], selectedCustomerId: customer.id);
      await tester
          .tap(find.byKey(const Key('picpos_customer_receipt_button')));
      await beat();

      // The registered cart customer is preselected; the privileged fields of
      // the treasury dialog are absent.
      expect(find.text('الرصيد الحالي'), findsOneWidget);
      expect(find.text('شيك'), findsNothing);
      expect(find.text('الحساب المقابل (من دليل الحسابات)'), findsNothing);
      expect(find.text('خصم معجل دفع (Settlement Discount)'), findsNothing);
      // POS-5: لا ورقة بلا سند.
      expect(find.text('طباعة A4'), findsNothing);

      await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '5');
      await beat(40);
      await tester.tap(find.text('اعتماد السند'));
      await beat(100);
      expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);

      expect(container.read(cartControllerProvider).items, [cartLine]);
      await tester.runAsync(() async {
        final txn = (await world.db.select(world.db.safeTransactions).get())
            .single;
        expect(txn.userId, world.userId);
        expect(txn.safeId, world.cashSafeId);
        expect((await world.db.getSalesInvoiceById(invoiceId))!.status, 'paid');
        expect(await world.partyBalance(customer.id), closeTo(0, kEps));
        await world.dispose();
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
