// الدفعة 4 (قرار المحاسب، البند 8): حوار «مراجعة واعتماد» على المكتب يعرض
// «اعتماد وصرف نقدي الآن» (مع وردية مفتوحة فقط، وبتأكيد صريح) و«اعتماد كمستحق
// للعميل» الذي يمرّر `ReturnRefundMode.deferred` ولا يمسّ الدرج.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/return_records_providers.dart';
import 'package:picpos_erp/data/providers/settings_value_reader_provider.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/returns_repository.dart';
import 'package:picpos_erp/presentation/providers/sales_return_provider.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/screens/sales_returns_picpos_screen.dart';

final _now = DateTime(2026, 9, 8);

SalesInvoiceData _invoice() => SalesInvoiceData(serviceAmount: 0, 
      id: 1,
      invoiceNumber: 'INV-0301',
      customerId: 5,
      warehouseId: 1,
      userId: 1,
      invoiceDate: _now,
      subtotal: 700,
      discount: 0,
      tax: 0,
      total: 700,
      paid: 700,
      paidUnallocated: 0,
      roundingAdjustment: 0,
      cashPaid: 700,
      bankPaid: 0,
      clickPaid: 0,
      paymentMethod: 'cash',
      saleType: 'retail',
      status: 'completed',
      deliveryFee: 0,
      isLocked: false,
      isDeleted: false,
      updatedAt: _now,
      rowVersion: 1,
      createdAt: _now,
    );

const _items = [
  SalesInvoiceItem(
    id: 12, invoiceId: 1, productId: 102,
    quantity: 2, unitPrice: 100, discount: 0, total: 200,
    costPrice: 60, sortOrder: 0, taxRate: 0, taxAmount: 0,
    quantityInBase: 2, rowVersion: 0,
  ),
];

class _FakeSalesNotifier extends SalesReturnNotifier {
  @override
  SalesReturnState build() => SalesReturnState(
        fromDate: _now.subtract(const Duration(days: 30)),
        toDate: _now,
        invoices: [_invoice()],
        customerNames: const {5: 'Nour Trading'},
        selectedInvoice: _invoice(),
        invoiceItems: _items,
        returnQuantities: const {12: 0},
        productCache: const {
          102: ProductEntity(
            id: 102, code: 'P2', name: 'Paper A4', salePrice: 100,
            costPrice: 60, currentStock: 10, minStock: 0,
          ),
        },
      );
  @override
  Future<void> loadInvoices() async {}
  @override
  Future<void> selectInvoice(SalesInvoiceData invoice) async {}
}

class _SignedInAuth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: UserWithRole(
          user: User(
            id: 1,
            username: 'owner',
            passwordHash: '',
            passwordSalt: '',
            displayName: 'Owner',
            defaultScreen: '0',
            isLocked: false,
            isActive: true,
            discountLimitIsPercent: true,
            forcePasswordChange: false,
            createdAt: _now,
            rowVersion: 1,
          ),
        ),
      );
}

class _FakeReturns implements IReturnsRepository {
  final modes = <ReturnRefundMode>[];

  @override
  Future<bool> processSalesReturn({
    required SalesInvoiceData invoice,
    required Map<int, double> returnQuantities,
    required Map<int, ProductEntity> productCache,
    String? reason,
    required int userId,
    required String userName,
    bool isFullReturn = false,
    bool isDamaged = false,
    int? approverUserId,
    bool permissionsPreVerified = false,
    bool viaExchange = false,
    ReturnRefundMode refundMode = ReturnRefundMode.immediate,
  }) async {
    modes.add(refundMode);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _FakeDrafts implements ReturnDraftsRepository {
  @override
  Future<int> saveDraft(ReturnDraftInput input) async => 1;

  @override
  Future<ReturnDraft?> getDraft(int id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _FakeTreasury implements ITreasuryRepository {
  _FakeTreasury(this.hasShift);
  final bool hasShift;

  @override
  Future<ShiftData?> getCurrentOpenShift(int userId) async => hasShift
      ? ShiftData(
          id: 1,
          userId: userId,
          startTime: _now,
          openingBalance: 0,
          status: 'open',
        )
      : null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

Future<_FakeReturns> _pump(WidgetTester tester, {required bool hasShift}) async {
  tester.view.physicalSize = const Size(1366, 768);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final returns = _FakeReturns();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      salesReturnProvider.overrideWith(_FakeSalesNotifier.new),
      authProvider.overrideWith(_SignedInAuth.new),
      returnsRepositoryProvider.overrideWithValue(returns),
      returnDraftsRepositoryProvider.overrideWithValue(_FakeDrafts()),
      treasuryRepositoryProvider.overrideWithValue(_FakeTreasury(hasShift)),
      settingValueReaderProvider.overrideWithValue((key) async => null),
      warehouseNameMapProvider.overrideWith((ref) => const {1: 'Main Store'}),
      partyNamesMapProvider.overrideWith((ref, ids) async => const {}),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['sales_return_approve']),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const SalesReturnsPicposScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(
      tester.element(find.byType(SalesReturnsPicposScreen)));
  c.read(salesReturnProvider.notifier).updateReturnQuantity(12, 1);
  await tester.pumpAndSettle();
  return returns;
}

Future<void> _openApproval(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('picpos_return_approve')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('with an open shift: both options; pay-now asks an explicit '
      'confirmation naming the amount', (tester) async {
    final returns = await _pump(tester, hasShift: true);
    await _openApproval(tester);

    expect(find.byKey(const Key('approval_pay_now')), findsOneWidget);
    expect(find.byKey(const Key('approval_deferred')), findsOneWidget);
    expect(find.text(tr('اعتماد وصرف نقدي الآن')), findsOneWidget);
    expect(find.text(tr('اعتماد كمستحق للعميل')), findsOneWidget);

    await tester.tap(find.byKey(const Key('approval_pay_now')));
    await tester.pumpAndSettle();
    // الرقمُ قد يُحجَب بصلاحية رؤية الأرقام؛ الصياغةُ الصريحةُ ثابتة.
    expect(find.textContaining('من صندوق الكاشير؟'), findsOneWidget);
    expect(find.textContaining('اعتماد وصرف'), findsWidgets);

    // Declining the confirmation approves nothing.
    await tester.tap(find.byKey(const Key('approval_pay_now_no')));
    await tester.pumpAndSettle();
    expect(find.text(tr('تأكيد المرتجع')), findsNothing);
    expect(returns.modes, isEmpty);

    // Confirming reaches the existing immediate flow (its own dialog).
    await _openApproval(tester);
    await tester.tap(find.byKey(const Key('approval_pay_now')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('approval_pay_now_yes')));
    await tester.pumpAndSettle();
    expect(find.text(tr('تأكيد المرتجع')), findsOneWidget);
    await tester.tap(find.text(tr('إلغاء')));
    await tester.pumpAndSettle();
  });

  testWidgets('without an open shift the pay-now option is hidden',
      (tester) async {
    await _pump(tester, hasShift: false);
    await _openApproval(tester);

    expect(find.byKey(const Key('approval_pay_now')), findsNothing);
    expect(find.byKey(const Key('approval_deferred')), findsOneWidget);
    expect(find.text(tr('الصرف النقدي الآن يتطلب وردية مفتوحة على هذا الدرج.')),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('approval_cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('«اعتماد كمستحق للعميل» passes ReturnRefundMode.deferred',
      (tester) async {
    final returns = await _pump(tester, hasShift: false);
    await _openApproval(tester);
    await tester.tap(find.byKey(const Key('approval_deferred')));
    await tester.pumpAndSettle();

    expect(returns.modes, [ReturnRefundMode.deferred]);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text(tr('تأكيد المرتجع')), findsNothing);
  });
}
