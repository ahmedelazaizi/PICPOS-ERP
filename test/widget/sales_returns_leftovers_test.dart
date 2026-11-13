// سجلّ مرتجعات المبيعات — المتبقّي من جولة الإصلاح الأولى:
//   • المرشِّحات (عميل · رقم الفاتورة · مستخدم · فرع · الحالة · النوع)؛
//   • رابط «عرض المرتجعات» من الفاتورة، وتفاصيل المرتجع (بنود · قيود · سجلّ إلغاء)؛
//   • سببُ الإلغاء الإلزاميّ في الحوار المشترك (الشاشة القديمة) وفي PicPos؛
//   • الشاشة القديمة تمرّر السببَ فعلاً إلى `cancelSalesReturn` (حارس مصدريّ).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/document_record_providers.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/return_records_providers.dart';
import 'package:picpos_erp/data/providers/sales_return_details_providers.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_return_details.dart';
import 'package:picpos_erp/domain/models/sales_return_filter.dart';
import 'package:picpos_erp/presentation/providers/sales_return_provider.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/screens/sales_return_records_picpos_screen.dart';
import 'package:picpos_erp/presentation/shared_widgets/cancel_return_reason_dialog.dart';
import 'package:picpos_erp/presentation/shared_widgets/return_saved_confirmation.dart';
import 'package:picpos_erp/presentation/shared_widgets/sales_invoice_returns_link.dart';

import '../helpers/attachments_test_overrides.dart';

final _now = DateTime.now();

SalesInvoiceData _inv() => SalesInvoiceData(
  id: 1,
  invoiceNumber: 'INV-0201',
  customerId: 5,
  warehouseId: 1,
  userId: 1,
  invoiceDate: _now,
  subtotal: 700,
  discount: 0,
  tax: 0,
  total: 700,
  paid: 0,
  paidUnallocated: 0,
  roundingAdjustment: 0,
  cashPaid: 0,
  bankPaid: 0,
  clickPaid: 0,
  paymentMethod: 'credit',
  saleType: 'retail',
  status: 'partial_return',
  deliveryFee: 0,
  isLocked: false,
  isDeleted: false,
  updatedAt: _now,
  rowVersion: 1,
  createdAt: _now,
);

ReturnRecordRow _row(
  String key,
  ReturnRecordStatus status,
  String number, {
  int? partyId,
  String? party,
  String inv = 'INV-0201',
  int? userId,
  int? branchId,
  ReturnRecordType type = ReturnRecordType.withInvoice,
  int originalInvoiceId = 1,
  double total = 100,
}) => ReturnRecordRow(
  key: key,
  status: status,
  number: number,
  date: _now,
  originalInvoiceId: originalInvoiceId,
  originalInvoiceNumber: inv,
  partyName: party,
  settlement: 'cash',
  total: total,
  partyId: partyId,
  userId: userId,
  branchId: branchId,
  returnType: type,
);

final _rows = <ReturnRecordRow>[
  _row('p1', ReturnRecordStatus.posted, 'SRET-1',
      partyId: 5, party: 'Nour', userId: 1, branchId: 1),
  _row('p2', ReturnRecordStatus.posted, 'SRET-2',
      partyId: 6, party: 'Salma', inv: 'INV-0300', userId: 2, branchId: 2,
      type: ReturnRecordType.quick, originalInvoiceId: 2),
  _row('p3', ReturnRecordStatus.posted, 'RET-9',
      inv: 'NOINV', type: ReturnRecordType.noInvoice, originalInvoiceId: 3),
  _row('d1', ReturnRecordStatus.cancelled, 'SRET-5',
      partyId: 5, party: 'Nour', userId: 2, branchId: 1),
  _row('d2', ReturnRecordStatus.draft, 'D-2',
      partyId: 6, party: 'Salma', inv: 'INV-0301', userId: 1, branchId: 2),
];

List<String> _numbers(SalesReturnFilter f) => [
  for (final r in _rows)
    if (f.matches(r)) r.number,
];

final _details = SalesReturnDetails(
  items: [
    SalesReturnDetailItem(name: 'Cola', quantity: 2, unitAmount: 10),
  ],
  journalEntries: [
    SalesReturnJournalLink(
      id: 9,
      number: 'JE-0009',
      date: _d2,
      referenceType: 'sales_return',
    ),
    SalesReturnJournalLink(
      id: 10,
      number: 'JE-0010',
      date: _d2,
      referenceType: 'return_cancel',
    ),
  ],
  cancelHistory: [
    SalesReturnCancelEvent(
      at: _d2,
      userName: 'Admin',
      description: 'إلغاء مرتجع فاتورة INV-0201 — السبب: خطأ إدخال',
    ),
  ],
);

final _d2 = DateTime(2026, 1, 2);

Future<void> _pumpScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1366, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        salesReturnRecordsProvider.overrideWith(
          (ref, w) async => [
            for (final r in _rows)
              SalesReturnRecordEntry(
                row: r,
                originalInvoice: r.status == ReturnRecordStatus.posted
                    ? _inv()
                    : null,
              ),
          ],
        ),
        returnRecordLookupsProvider.overrideWith(
          (ref) async => const ReturnRecordLookups(
            users: {1: 'Ahmed', 2: 'Mona'},
            branches: {1: 'Main', 2: 'North'},
          ),
        ),
        salesReturnDetailsProvider.overrideWith((ref, k) async => _details),
        currentUserPermissionsProvider.overrideWith(
          (ref) async => const [
            'sales_return_view',
            'sales_return_approve',
            'sales_return_print',
            'sales_return_delete',
          ],
        ),
        attachmentsRepositoryProvider.overrideWithValue(fakeAttachmentsRepo()),
        salesReturnProvider.overrideWith(_FakeNotifier.new),
        warehouseNameMapProvider.overrideWith((ref) => const {1: 'Main'}),
        partyNamesMapProvider.overrideWith((ref, ids) async => const {}),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const SalesReturnRecordsPicPosScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeNotifier extends SalesReturnNotifier {
  @override
  SalesReturnState build() => SalesReturnState(
    fromDate: _now.subtract(const Duration(days: 30)),
    toDate: _now,
  );
  @override
  Future<void> loadInvoices() async {}
}

Future<void> _pick(WidgetTester tester, String key, String label) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    final raw = File('assets/i18n/en.json').readAsStringSync();
    I18nCatalog.setCatalog({
      for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
        if (e.value is String) e.key: e.value as String,
    });
  });

  group('SalesReturnFilter — each filter', () {
    test('empty filter matches everything', () {
      expect(const SalesReturnFilter().isEmpty, isTrue);
      expect(_numbers(const SalesReturnFilter()).length, 5);
    });
    test('customer', () {
      expect(_numbers(const SalesReturnFilter(customerId: 5)),
          ['SRET-1', 'SRET-5']);
    });
    test('original invoice number (substring, case-insensitive)', () {
      expect(_numbers(const SalesReturnFilter(invoiceQuery: 'inv-03')),
          ['SRET-2', 'D-2']);
    });
    test('user', () {
      expect(_numbers(const SalesReturnFilter(userId: 2)),
          ['SRET-2', 'SRET-5']);
    });
    test('branch', () {
      expect(_numbers(const SalesReturnFilter(branchId: 2)),
          ['SRET-2', 'D-2']);
    });
    test('status active / cancelled', () {
      expect(
          _numbers(const SalesReturnFilter(status: ReturnActiveFilter.active)),
          ['SRET-1', 'SRET-2', 'RET-9', 'D-2']);
      expect(
          _numbers(
              const SalesReturnFilter(status: ReturnActiveFilter.cancelled)),
          ['SRET-5']);
    });
    test('return type: with invoice / quick / no invoice', () {
      expect(_numbers(const SalesReturnFilter(type: ReturnRecordType.quick)),
          ['SRET-2']);
      expect(
          _numbers(const SalesReturnFilter(type: ReturnRecordType.noInvoice)),
          ['RET-9']);
      expect(
          _numbers(const SalesReturnFilter(type: ReturnRecordType.withInvoice)),
          ['SRET-1', 'SRET-5', 'D-2']);
    });
    test('filters combine (AND)', () {
      expect(
          _numbers(const SalesReturnFilter(customerId: 5, userId: 2)),
          ['SRET-5']);
    });
  });

  group('records screen', () {
    testWidgets('type / status / invoice / customer / user / branch filters',
        (tester) async {
      await _pumpScreen(tester);
      for (final n in ['SRET-1', 'SRET-2', 'RET-9', 'SRET-5', 'D-2']) {
        expect(find.text(n), findsOneWidget, reason: n);
      }

      await _pick(tester, 'ret_filter_type', tr('بلا فاتورة'));
      expect(find.text('RET-9'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
      await tester.tap(find.byKey(const Key('ret_filter_clear')));
      await tester.pumpAndSettle();
      expect(find.text('SRET-1'), findsOneWidget);

      await _pick(tester, 'ret_filter_status', tr('ملغى'));
      expect(find.text('SRET-5'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
      await tester.tap(find.byKey(const Key('ret_filter_clear')));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byKey(const Key('ret_filter_invoice')), 'INV-0300');
      await tester.pumpAndSettle();
      expect(find.text('SRET-2'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
      await tester.tap(find.byKey(const Key('ret_filter_clear')));
      await tester.pumpAndSettle();
      expect(find.text('SRET-1'), findsOneWidget);

      await _pick(tester, 'ret_filter_customer', 'Salma');
      expect(find.text('SRET-2'), findsOneWidget);
      expect(find.text('D-2'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
      await tester.tap(find.byKey(const Key('ret_filter_clear')));
      await tester.pumpAndSettle();

      await _pick(tester, 'ret_filter_user', 'Mona');
      expect(find.text('SRET-2'), findsOneWidget);
      expect(find.text('SRET-5'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
      await tester.tap(find.byKey(const Key('ret_filter_clear')));
      await tester.pumpAndSettle();

      await _pick(tester, 'ret_filter_branch', 'North');
      expect(find.text('SRET-2'), findsOneWidget);
      expect(find.text('D-2'), findsOneWidget);
      expect(find.text('SRET-1'), findsNothing);
    });

    testWidgets('details: items, linked invoice, refund, JE, cancel history',
        (tester) async {
      await _pumpScreen(tester);
      await tester.tap(find.text('SRET-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('return_row_view')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('return_document_view')), findsOneWidget);
      expect(find.text('INV-0201'), findsWidgets, reason: 'linked invoice');
      expect(find.text(tr('طريقة الاسترداد')), findsOneWidget);
      expect(find.byKey(const Key('return_details_items')), findsOneWidget);
      expect(find.textContaining('Cola'), findsOneWidget);
      expect(find.byKey(const Key('return_details_journal')), findsOneWidget);
      expect(find.textContaining('JE-0009'), findsOneWidget);
      expect(find.textContaining('JE-0010'), findsOneWidget);
      expect(find.byKey(const Key('return_details_cancel_history')),
          findsOneWidget);
      expect(find.textContaining('خطأ إدخال'), findsOneWidget);
    });

    testWidgets('PicPos cancel asks for a mandatory reason', (tester) async {
      await _pumpScreen(tester);
      await tester.tap(find.text('SRET-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr('إلغاء المرتجع')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cancel_return_reason')), findsOneWidget);
      final confirm = find.byKey(const Key('cancel_return_confirm'));
      expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull);
      await tester.enterText(
          find.byKey(const Key('cancel_return_reason')), 'خطأ');
      await tester.pump();
      expect(tester.widget<ElevatedButton>(confirm).onPressed, isNotNull);
    });
  });

  group('shared cancel-reason dialog (legacy screen)', () {
    testWidgets('confirm disabled until a reason is typed, then returns it',
        (tester) async {
      String? result = 'unset';
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => result = await askCancelReturnReason(
              ctx,
              originalInvoiceNumber: 'INV-1',
              returnAmount: 10,
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      final confirm = find.byKey(const Key('cancel_return_confirm'));
      expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull);
      await tester.enterText(
          find.byKey(const Key('cancel_return_reason')), '  عيب  ');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(result, 'عيب');
    });

    testWidgets('cancel via «تراجع» returns null', (tester) async {
      String? result = 'unset';
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => result = await askCancelReturnReason(
              ctx,
              originalInvoiceNumber: 'INV-1',
              returnAmount: 10,
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('تراجع')));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    test('legacy return_logic asks for the reason and passes it on', () {
      final src =
          File('lib/presentation/screens/sales_returns/return_logic.dart')
              .readAsStringSync();
      expect(src, contains('askCancelReturnReason('));
      expect(src, contains('_cancelReturn(invoice, reason: reason)'));
      expect(src, contains('reason: reason,'));
    });
  });

  group('invoice → «عرض المرتجعات»', () {
    testWidgets('link shows the count, lists linked returns, opens details',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salesReturnsForInvoiceProvider.overrideWith(
              (ref, id) async => [
                SalesReturnRecordEntry(
                  row: _row('p1', ReturnRecordStatus.posted, 'SRET-1',
                      partyId: 5, party: 'Nour'),
                ),
                SalesReturnRecordEntry(
                  row: _row('d1', ReturnRecordStatus.cancelled, 'SRET-5'),
                ),
              ],
            ),
            returnRecordLookupsProvider.overrideWith(
                (ref) async => const ReturnRecordLookups()),
            salesReturnDetailsProvider.overrideWith((ref, k) async => _details),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: SalesInvoiceReturnsLink(invoiceId: 1)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('(2)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('invoice_view_returns')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_returns_list')), findsOneWidget);
      expect(find.text('SRET-1'), findsOneWidget);
      expect(find.text('SRET-5'), findsOneWidget);
      await tester.tap(find.text('SRET-1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('return_document_view')), findsOneWidget);
    });

    testWidgets('empty state when the invoice has no returns', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salesReturnsForInvoiceProvider
                .overrideWith((ref, id) async => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: SalesInvoiceReturnsLink(invoiceId: 9)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('invoice_view_returns')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_returns_empty')), findsOneWidget);
    });
  });

  group('after-save confirmation', () {
    testWidgets('shows the return number and «عرض المرتجع» opens details',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salesReturnsForInvoiceProvider.overrideWith(
              (ref, id) async => [
                SalesReturnRecordEntry(
                  row: _row('p1', ReturnRecordStatus.posted, 'SRET-77'),
                ),
              ],
            ),
            returnRecordLookupsProvider.overrideWith(
                (ref) async => const ReturnRecordLookups()),
            salesReturnDetailsProvider.overrideWith((ref, k) async => _details),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showReturnSavedConfirmation(
                  context,
                  ref,
                  originalInvoiceId: 1,
                ),
                child: const Text('save'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('save'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('return_saved_number')), findsOneWidget);
      expect(find.textContaining('SRET-77'), findsOneWidget);
      await tester.tap(find.byKey(const Key('return_saved_view')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('return_document_view')), findsOneWidget);
    });
  });
}
