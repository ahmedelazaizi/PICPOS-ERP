// QS-د3: نافذة «سند مالي للعميل» و«عميل جديد» من البيع السريع، بقاعدة حقيقية.
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_customer_selection_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/customer/qs_new_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_customer_receipt_button.dart';
import 'package:picpos_erp/services/login_rate_limiter.dart';
import 'package:picpos_erp/services/manager_approval_cache.dart';

import '../helpers/pump_live.dart';
import '../scenarios/scenario_world.dart';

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

const _pay = PermissionCodes.customerRefund;
const _receive = PermissionCodes.posCustomerReceipt;

/// سلةُ الصورة: ستّةُ أسطر، إجماليُّها 15.110 بخصم 10% على الأخير.
final _cart = [
  for (final (i, (qty, price, discount)) in const [
    (2.0, 0.950, 0.0),
    (3.0, 0.400, 0.0),
    (0.750, 4.800, 0.0),
    (6.0, 0.350, 0.0),
    (1.0, 3.250, 0.0),
    (4.0, 0.850, 10.0),
  ].indexed)
    CartItemEntity(
        productId: i + 1,
        productName: 'صنف ${i + 1}',
        productCode: 'P${i + 1}',
        quantity: qty,
        unitPrice: price,
        discountPercent: discount),
];

class _Screen {
  _Screen(this.tester, this.world, this.container, this.customer);
  final WidgetTester tester;
  final ScenarioWorld world;
  final ProviderContainer container;
  final int customer;

  CartState get cart => container.read(cartControllerProvider);

  Future<void> beat([int count = 25]) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> tap(String key) async {
    await tester.tap(find.byKey(Key(key)));
    await beat();
  }

  Future<void> type(String key, String text) async {
    await tester.enterText(find.byKey(Key(key)), text);
    await beat(5);
  }

  bool enabled(String key) =>
      tester.widget<ButtonStyleButton>(find.byKey(Key(key))).enabled;

  Future<T> db<T>(Future<T> Function(ScenarioWorld w) read) =>
      pumpLive(tester, 'قراءة القاعدة', () => read(world));

  Future<int> vouchers() => db((w) async =>
      (await w.db.select(w.db.safeTransactions).get()).length);
}

/// [balance]: موجبٌ مدين. والدرجُ فيه 100.000 قبل أيّ سند.
Future<void> _run(
  WidgetTester tester,
  List<String> permissions,
  double balance,
  Future<void> Function(_Screen s) body, {
  Size size = const Size(1366, 768),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late ScenarioWorld world;
  late int customer;
  await pumpLive(tester, 'بذر القاعدة', () async {
    world = await ScenarioWorld.create();
    // «system_admin» علامةٌ لا صفَّ صلاحية.
    for (final code in permissions.where((c) =>
        c != 'system_admin' &&
        !c.startsWith(PermissionCodes.conditionalPrefix))) {
      await world.grant(code);
      if (PermissionCodes.isConditionalIn(permissions, code)) {
        await world.db.customStatement(
            "UPDATE role_permissions SET grant_mode = 'conditional' WHERE "
            'permission_id = (SELECT id FROM permissions WHERE code = ?)',
            [code]);
      }
    }
    customer = await world.db.insertParty(PartiesCompanion.insert(
        name: 'شركة النور',
        code: const Value('C-1002'),
        phone: const Value('0791234567'),
        isCustomer: const Value(true)));
    await world.db.adjustPartyBalance(customer, balance);
    await world.db.adjustSafeBalance(world.cashSafeId, 100);
  });
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(world.db),
    accountingServiceProvider.overrideWith(
        (ref) => world.container.read(accountingServiceProvider)),
    authProvider.overrideWith(() => _SignedIn(world.userId)),
    isClientModeProvider.overrideWithValue(false),
    branchScopeProvider.overrideWith((ref) async => const BranchScope.fullAccess()),
    currentUserPermissionsProvider.overrideWith((ref) async => permissions),
  ]);
  // الإغلاقُ يجري ولو أخفق الجسم، وإلّا أسقط قاعدتَه المفتوحةَ على ما بعده.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await pumpLive(tester, 'إغلاق القاعدة', world.dispose);
    await tester.pump(const Duration(seconds: 30));
  }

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
      home: Scaffold(
        body: Column(children: [
          const Row(children: [Expanded(child: PicPosCustomerReceiptButton())]),
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showQsNewCustomer(context, ref),
              child: const Text('new customer'),
            ),
          ),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => PosCustomerSelectionDialog.show(context),
              child: const Text('pick customer'),
            ),
          ),
        ]),
      ),
    ),
  ));
  final s = _Screen(tester, world, container, customer);
  await s.beat();
  final cart = container.read(cartControllerProvider.notifier);
  cart.state = cart.state.copyWith(items: _cart, taxEnabled: false);

  try {
    await body(s);
  } catch (_) {
    // خطأُ الجسم هو المطلوبُ إظهارُه، لا ما قد يتبعه من الإغلاق.
    try {
      await close();
    } catch (e) {
      debugPrint('close after failure: $e');
    }
    rethrow;
  }
  await close();
}

Future<void> _openFor(_Screen s) async {
  final cart = s.container.read(cartControllerProvider.notifier);
  cart.state = cart.state.copyWith(selectedCustomerId: s.customer);
  await s.tap('picpos_customer_receipt_button');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // كتابةُ السجلّ سلسلةٌ واحدةٌ للعملية: حلقةٌ بدأت بساعة حالةٍ انتهت لا تكتمل،
  // فيعلق بذرُ كلّ حالةٍ بعدها عند أوّل سطرِ سجلّ.
  setUpAll(DiagnosticLogger.enableTestMode);

  testWidgets('pay 10.000 of a 25.000 credit: balances before and after, a '
      'double press books one voucher, the 15.110 cart is untouched',
      (tester) async {
    await _run(tester, const [_pay, _receive], -25, (s) async {
      await _openFor(s);
      expect(find.byKey(const Key('qs_voucher_tab_pay')), findsOneWidget);
      expect(find.byKey(const Key('qs_voucher_tab_receive')), findsOneWidget);
      expect(find.text('شركة النور — C-1002'), findsOneWidget);
      expect(find.text('25.000 JOD دائن'), findsOneWidget);
      final total = s.cart.total;
      expect(total, closeTo(15.110, 0.0005));
      expect(find.textContaining('(15.110 JOD)'), findsOneWidget);

      await s.type('qs_voucher_amount', '10');
      expect(find.textContaining('الرصيد المتوقع: 15.000 JOD دائن'),
          findsOneWidget);
      // بلا سبب: يُرفض قبل أيّ كتابة.
      await s.tap('qs_voucher_confirm');
      expect(find.text('اكتب سبب الصرف'), findsOneWidget);
      expect(await s.vouchers(), 0);

      await s.type('qs_voucher_reason', 'تسوية رصيد العميل');
      await s.type('qs_voucher_reference', 'R-77');
      final confirm = find.byKey(const Key('qs_voucher_confirm'));
      await tester.tap(confirm);
      await tester.tap(confirm, warnIfMissed: false);
      await s.beat(100);

      expect(find.byKey(const Key('qs_voucher_confirm')), findsNothing);
      final row = await s.db((w) async =>
          (await w.db.select(w.db.safeTransactions).get()).single);
      expect(find.text('تم حفظ سند الصرف رقم ${row.voucherNumber}'),
          findsOneWidget);
      expect(row.description, 'تسوية رصيد العميل | مرجع: R-77');
      expect(await s.db((w) => w.partyBalance(s.customer)),
          closeTo(-15, 0.0005));
      expect(await s.db((w) => w.safeBalance()), closeTo(90, 0.0005));
      expect(s.cart.items, _cart);
      expect(s.cart.total, total);
    });
  });

  testWidgets('more than the credit, or than the drawer, cannot be approved',
      (tester) async {
    await _run(tester, const [_pay], -500, (s) async {
      await _openFor(s);
      await s.type('qs_voucher_reason', 'تسوية');
      await s.type('qs_voucher_amount', '100');
      expect(s.enabled('qs_voucher_confirm'), isTrue);
      await s.type('qs_voucher_amount', '100.001');
      expect(find.text('رصيد الصندوق لا يكفي: المتاح 100.000 JOD.'),
          findsOneWidget);
      expect(s.enabled('qs_voucher_confirm'), isFalse);
      await s.type('qs_voucher_amount', '500.001');
      expect(find.text('الرصيد الدائن المتاح للصرف 500.000 JOD فقط.'),
          findsOneWidget);
      expect(s.enabled('qs_voucher_confirm'), isFalse);
      expect(s.enabled('qs_voucher_confirm_print'), isFalse);
    });
  });

  testWidgets('receive 10.000 of a 25.000 debt: debt 15.000, drawer 110.000',
      (tester) async {
    await _run(tester, const [_pay, _receive], 25, (s) async {
      await _openFor(s); // المدين يُفتح على القبض
      expect(find.text('25.000 JOD مدين'), findsOneWidget);
      await s.type('qs_voucher_amount', '10');
      await s.beat(40);
      expect(find.textContaining('الرصيد المتوقع: 15.000 JOD مدين'),
          findsOneWidget);
      await s.tap('qs_voucher_confirm');
      await s.beat(100);
      expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
      expect(
          await s.db((w) => w.partyBalance(s.customer)), closeTo(15, 0.0005));
      expect(await s.db((w) => w.safeBalance()), closeTo(110, 0.0005));
      expect(await s.vouchers(), 1);
    });
  });

  testWidgets('cancelling writes nothing', (tester) async {
    await _run(tester, const [_pay, _receive], -25, (s) async {
      await _openFor(s);
      await s.type('qs_voucher_amount', '10');
      await s.type('qs_voucher_reason', 'تسوية');
      await s.tap('qs_voucher_cancel');
      expect(find.byKey(const Key('qs_voucher_cancel')), findsNothing);
      expect(await s.vouchers(), 0);
      expect(
          await s.db((w) => w.partyBalance(s.customer)), closeTo(-25, 0.0005));
    });
  });

  testWidgets('without customer_refund there is no payment tab, not even for '
      'the system admin', (tester) async {
    await _run(tester, const ['system_admin', _receive], -25, (s) async {
      await _openFor(s);
      expect(find.byKey(const Key('qs_voucher_tab_pay')), findsNothing);
      expect(find.byKey(const Key('qs_voucher_tab_receive')), findsOneWidget);
    });
  });

  testWidgets('customer_refund alone shows the button and only the payment tab',
      (tester) async {
    await _run(tester, const [_pay], -25, (s) async {
      await _openFor(s);
      expect(find.byKey(const Key('qs_voucher_tab_pay')), findsOneWidget);
      expect(find.byKey(const Key('qs_voucher_tab_receive')), findsNothing);
    });
  });

  testWidgets('a conditional customer_refund shows the payment tab and pays '
      'after the approval of a holder, asked for every voucher',
      (tester) async {
    final conditional = PermissionCodes.conditionalMarker(_pay);
    expect(showPicPosCustomerVoucher([_pay, conditional]), isTrue);
    LoginRateLimiter.reset();
    ManagerApprovalCache.instance.clear();
    addTearDown(ManagerApprovalCache.instance.clear);
    await _run(tester, [_pay, conditional], -25, (s) async {
      final manager = await s.db((w) async {
        Future<int> user(String name, String code) async {
          final id = await w.db.createUser(
              username: name,
              password: '$name-pw-1',
              displayName: name,
              roleId: await w.db.insertRole(name: 'role $name'));
          await w.grant(code, forUser: id);
          return id;
        }

        await user('clerk', PermissionCodes.posAccess);
        return user('manager', _pay);
      });
      Future<void> ask() async {
        await _openFor(s);
        await s.type('qs_voucher_amount', '10');
        await s.type('qs_voucher_reason', 'تسوية رصيد');
        await s.tap('qs_voucher_confirm');
        expect(find.text('تصريح المسؤول مطلوب'), findsOneWidget);
      }

      // كلمةُ المرور تُشتقّ بـ Argon2id على المعالج الفعليّ فيطول زمنُها بحِمل
      // الجهاز: يُنتظر أثرُ الضغطة، لا عددُ نبضاتٍ ثابت.
      Future<void> approveWith(String password, Finder effect,
          {required bool appears}) async {
        await tester.enterText(
            find.byKey(const ValueKey('managerApprovalPassword')), password);
        await tester.tap(find.text('تأكيد'));
        for (var i = 0;
            i < 1500 && effect.evaluate().isNotEmpty != appears;
            i++) {
          await s.beat(1);
        }
      }

      final refusal =
          find.text('المستخدم "clerk" ليس لديه صلاحية لهذا الإجراء');
      final confirm = find.byKey(const Key('qs_voucher_confirm'));
      await ask();
      await approveWith('clerk-pw-1', refusal, appears: true);
      expect(refusal, findsOneWidget);
      expect(await s.vouchers(), 0);

      await approveWith('manager-pw-1', confirm, appears: false);
      expect(confirm, findsNothing);
      expect(await s.vouchers(), 1);
      expect(await s.db((w) => w.partyBalance(s.customer)),
          closeTo(-15, 0.0005));
      final approvers = await s.db((w) async => [
            for (final l in await (w.db.select(w.db.fieldAuditLogs)
                  ..where((l) => l.fieldKey.equals('approved_by')))
                .get())
              l.newValue,
          ]);
      expect(approvers, [contains('#$manager')]);

      await ask();
      expect(await s.vouchers(), 1);
    });
  });

  testWidgets('the window finds a customer by code and by account number',
      (tester) async {
    await _run(tester, const [_pay], -25, (s) async {
      final account = await s.db((w) async {
        final p = (await w.db.getPartyById(s.customer))!;
        return (await (w.db.select(w.db.accounts)
                  ..where((a) => a.id.equals(p.accountId!)))
                .getSingle())
            .code;
      });
      await s.tap('picpos_customer_receipt_button');
      final result = find.byKey(ValueKey('qs_voucher_result_${s.customer}'));
      for (final query in ['c-1002', '0791234567', account]) {
        await s.type('qs_voucher_search', query);
        await s.beat();
        expect(result, findsOneWidget, reason: query);
      }
      await s.type('qs_voucher_search', '999999');
      expect(result, findsNothing);
    });
  });

  testWidgets('no overflow at 1100×700, and approval stays on screen',
      (tester) async {
    await _run(tester, const [_pay, _receive], -25, (s) async {
      await _openFor(s);
      expect(find.byKey(const Key('qs_voucher_confirm')).hitTestable(),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }, size: const Size(1100, 700));
  });

  const add = [
    PermissionCodes.posCustomerSelect,
    PermissionCodes.posCustomerAdd,
  ];

  testWidgets('a new customer needs a name, is saved without balance or credit '
      'limit, and is selected on the invoice', (tester) async {
    await _run(tester, add, 0, (s) async {
      await tester.tap(find.text('new customer'));
      await s.beat();
      await tester.tap(find.text('إضافة واختيار'));
      await s.beat();
      expect(find.text('يرجى إدخال اسم العميل'), findsOneWidget);
      await s.type('qs_new_customer_name', 'مؤسسة الأفق');
      await s.type('qs_new_customer_phone', '0780000001');
      await s.type('qs_new_customer_address', 'عمّان');
      await tester.enterText(
          find.widgetWithText(TextField, 'الرقم الضريبي'), '123456789');
      await tester.tap(find.text('إضافة واختيار'));
      await s.beat(60);

      final party = await s.db((w) => (w.db.select(w.db.parties)
            ..where((p) => p.name.equals('مؤسسة الأفق')))
          .getSingle());
      expect(s.cart.selectedCustomerId, party.id);
      expect(s.cart.items, _cart);
      expect((party.phone, party.address, party.taxId),
          ('0780000001', 'عمّان', '123456789'));
      expect((party.balance, party.creditLimit), (0, 0));
    });
  });

  testWidgets('a registered phone offers the existing customer; choosing it '
      'creates no party', (tester) async {
    await _run(tester, add, 0, (s) async {
      Future<int> parties() =>
          s.db((w) async => (await w.db.select(w.db.parties).get()).length);
      final before = await parties();
      await tester.tap(find.text('new customer'));
      await s.beat();
      await s.type('qs_new_customer_name', 'اسم مختلف');
      await s.type('qs_new_customer_phone', '079 123 4567');
      await tester.tap(find.text('إضافة واختيار'));
      await s.beat();
      expect(find.text('هذا الرقم مسجَّل باسم شركة النور'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('use_existing_${s.customer}')));
      await s.beat(40);
      expect(s.cart.selectedCustomerId, s.customer);
      expect(s.cart.selectedCustomerName, 'شركة النور');
      expect(await parties(), before);
    });
  });

  testWidgets('the picker finds a customer by code', (tester) async {
    await _run(tester, add, 0, (s) async {
      await tester.tap(find.text('pick customer'));
      await s.beat();
      await tester.enterText(find.byType(TextField), 'C-1002');
      await s.beat();
      expect(find.widgetWithText(ListTile, 'شركة النور'), findsOneWidget);
    });
  });

  test('a text customer: the name is stored, no party is added, and credit is '
      'refused by the sale engine', () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    final product = await w.addProduct('T', price: 5, stock: 10);
    SaleRequest request(String method, double paid) => SaleRequest(
          items: [w.line(product, 1, 5)],
          warehouseId: w.warehouseId,
          userId: w.userId,
          paymentMethod: method,
          paidAmount: paid,
          taxEnabled: false,
          cashSafeId: w.cashSafeId,
          adhocCustomerName: 'سليمان',
        );
    final parties = (await w.db.select(w.db.parties).get()).length;
    final sold = await w.sales.completeSalesTransaction(request('cash', 5));
    expect(sold.isSuccess, isTrue, reason: sold.errorMessage);
    expect((await w.db.getSalesInvoiceById(sold.invoiceId!))!.adhocCustomerName,
        'سليمان');
    final invoices = (await w.db.select(w.db.salesInvoices).get()).length;
    await w.expectSaleRejected(
        w.sales.completeSalesTransaction(request('credit', 0)), 'عميل');
    expect((await w.db.select(w.db.parties).get()).length, parties);
    expect((await w.db.select(w.db.salesInvoices).get()).length, invoices);
  });
}
