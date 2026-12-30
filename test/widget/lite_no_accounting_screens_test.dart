// حارسُ «لا محاسبة في لايت» على ما يُرسم فعلاً: يفتح الشاشات والحوارات
// المشتركة في الإصدارين. في «لايت» لا مصطلحَ محاسبيّاً، وفي «الكاملة» كلُّ
// عنصرٍ باقٍ. توأمُه على مستوى المصدر: `structural/lite_no_accounting_guard_test`.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/sales_return_details_providers.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_return_details.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/party_dialog_fields_picpos.dart';
import 'package:picpos_erp/presentation/reports_center/drill/report_document_dialog.dart';
import 'package:picpos_erp/presentation/screens/exchange_rate_screen.dart';
import 'package:picpos_erp/presentation/shared_widgets/sales_return_details_dialog.dart';
import 'package:picpos_erp/presentation/treasury/widgets/safe_management_dialog.dart';
import 'package:picpos_erp/presentation/treasury_picpos/screens/treasury_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/widgets/omnibox/global_search_omnibox.dart';
import 'package:picpos_erp/presentation/widgets/settings/branch_scope_admin_dialog.dart';

import '../helpers/lite_accounting_terms.dart';
import '../helpers/pumped_db.dart';

late AppDatabase _db;

Future<void> _beat(WidgetTester tester, [int count = 15]) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _mount(
  WidgetTester tester,
  String edition,
  Widget home, {
  List<dynamic> overrides = const [],
}) async {
  EffectiveEdition.debugOverride = edition;
  // نافذةٌ طويلة: كلُّ الحقول مبنيّة، فغيابُ عنصرٍ غيابٌ لا تمرير.
  tester.view.physicalSize = const Size(1600, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpedDb(tester, () async {
    _db = AppDatabase.forTesting();
    await _db.syncDefaultAccounts();
    // كما بعد أول بيع: يوجد مركزُ تكلفةٍ واحد «عام».
    await _db.into(_db.costCenters).insert(CostCentersCompanion.insert(
        code: 'GEN', name: 'عام', globalId: const Value('gid-gen')));
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(_db),
      isClientModeProvider.overrideWithValue(false),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['system_admin']),
      ...overrides,
    ],
    child: MaterialApp(
      theme: PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  ));
  await _beat(tester);
}

/// التفكيكُ قبل نهاية الاختبار: بثوثُ القاعدة تترك مؤقّتاتٍ وإلا. ولا تُغلَق
/// القاعدة: إغلاقُها ينتظر بثّاً ساعتُه ساعةُ الاختبار فلا يعود.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
}

Widget _opener(void Function(BuildContext) open) => Builder(
    builder: (context) => Scaffold(
        body: TextButton(
            onPressed: () => open(context), child: const Text('افتح'))));

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('افتح'));
  await _beat(tester, 25);
}

class _OneDocument implements ReportDocumentSource {
  @override
  Future<ReportDocument> open(String reportId, int documentId) async =>
      ReportDocument(
        kind: ReportDocumentKind.sale,
        id: 1,
        number: 'INV-1',
        date: DateTime(2026, 12, 30),
        isReturn: false,
        currencyCode: 'JOD',
        decimalPlaces: 3,
        beforeTax: 10000,
        tax: 1600,
        discount: 0,
        total: 11600,
        paid: 11600,
        lines: const [
          ReportDocumentLine(
              product: 'قهوة', quantity: 1, unitPrice: 10000, //
              discount: 0, tax: 1600, total: 11600),
        ],
        entries: [
          ReportDocumentEntry(number: 'JE-9', date: DateTime(2026), lines: const [
            ReportEntryLine(
                accountCode: '1111', account: 'الصندوق', debit: 11600, credit: 0),
            ReportEntryLine(
                accountCode: '4111', account: 'المبيعات', debit: 0, credit: 11600),
          ]),
        ],
      );
  @override
  Future<List<ReportDocumentMatch>> find(String number) async => const [];
}

Widget _invoice(PicPosInvoiceKind kind) => Scaffold(
      body: PicPosInvoiceForm(
        kind: kind,
        parties: const [PicPosPartyOption(id: 7, name: 'شركة النور')],
        products: const [
          PicPosProductOption(
              id: 1, name: 'ورق', salePrice: 60, costPrice: 40, //
              taxRate: 16, barcode: '6221'),
        ],
        warehouses: const [
          PicPosWarehouseOption(id: 2, name: 'الرئيسي', branchName: 'الفرع'),
        ],
        costCenters: const [PicPosNamedOption(id: 3, name: 'عام')],
        revenueAccounts: const [PicPosNamedOption(id: 41, name: '4111 — مبيعات')],
        purchaseAccounts: const [PicPosNamedOption(id: 51, name: '1136 — مخزون')],
        systemTaxRate: 16,
        invoiceNumberPreview: 'INV-1',
        initialWarehouseId: 2,
        onCancel: () {},
        onSave: ({
          required partyId,
          required supplierInvoiceNumber,
          required date,
          required subtotal,
          required discount,
          required tax,
          required net,
          required paid,
          required notes,
          required items,
          required warehouseId,
          required costCenterId,
          required paymentMethod,
          required printAfterSave,
          required sourceOrderId,
        }) async {},
      ),
    );

/// شاشةٌ أو حوار: ما يفتحه، وما يبقى في الإصدارين، وما يخصّ «الكاملة».
typedef _Case = ({
  String name,
  Widget home,
  bool opens,
  List<String> both,
  List<String> fullOnly,
});

final List<_Case> _cases = [
  (
    name: 'الخزينة',
    home: const TreasuryPicposScreen(),
    opens: false,
    both: ['سند قبض', 'سند صرف', 'إدارة الصناديق', 'تدفقات نقدية'],
    fullOnly: ['مراجعة الأرصدة'],
  ),
  (
    name: 'سند القبض',
    home: _opener((c) => showDialog<void>(
        context: c, builder: (_) => const ReceiptVoucherDialogPicpos())),
    opens: true,
    both: ['المبلغ', 'حفظ'],
    fullOnly: ['مركز التكلفة *', 'الحساب المقابل (من دليل الحسابات)'],
  ),
  (
    name: 'سند الصرف',
    home: _opener((c) => showDialog<void>(
        context: c, builder: (_) => const PaymentVoucherDialogPicpos())),
    opens: true,
    both: ['المبلغ', 'حفظ'],
    fullOnly: ['مركز التكلفة *'],
  ),
  (
    name: 'إدارة الصناديق',
    home: const SafeManagementScreen(),
    opens: false,
    both: ['اسم الصندوق', 'إنشاء الصندوق'],
    fullOnly: ['مركز التكلفة', 'الحساب المرتبط'],
  ),
  (
    name: 'فاتورة مبيعات',
    home: _invoice(PicPosInvoiceKind.sales),
    opens: false,
    both: ['المخزن', 'الضريبة'],
    fullOnly: ['مركز التكلفة', 'حساب المبيعات'],
  ),
  (
    name: 'فاتورة مشتريات',
    home: _invoice(PicPosInvoiceKind.purchase),
    opens: false,
    both: ['المخزن', 'الضريبة'],
    fullOnly: ['مركز التكلفة', 'حساب المشتريات'],
  ),
  (
    name: 'مستند من مركز التقارير',
    home: _opener((c) => showReportDocument(c,
        source: _OneDocument(),
        reportId: 'sales_main',
        documentId: 1,
        number: 'INV-1')),
    opens: true,
    both: ['الأصناف', 'الإجمالي'],
    fullOnly: ['القيود المحاسبية', 'الصندوق'],
  ),
  (
    name: 'أسعار الصرف',
    home: const ExchangeRateScreen(),
    opens: false,
    both: ['أسعار الصرف', 'عملة جديدة'],
    fullOnly: ['إعادة تقييم نهاية الفترة'],
  ),
  (
    name: 'أدوات صيانة المسؤول',
    home: _opener(showBranchScopeAdminDialog),
    opens: true,
    both: ['حصر بيانات الفروع'],
    fullOnly: [
      'تشخيص قيود اليومية',
      'إعادة ترحيل قيود اليومية للفواتير المفقودة',
      'نقل القيود إلى الحسابات الفرعية',
    ],
  ),
  (
    name: 'حقل المركز في بطاقة الطرف',
    home: Scaffold(
        body: PartyCostCenterField(selectedId: null, onChanged: (_) {})),
    opens: false,
    both: [],
    fullOnly: ['مركز التكلفة (اختياري)'],
  ),
];

void main() {
  setUp(() {
    // سلسلةُ كتابة السجلّ ساكنةٌ: ملفُّها يعلّق الاختبارَ التالي في الملف نفسِه.
    DiagnosticLogger.enableTestMode();
  });
  tearDown(() => EffectiveEdition.debugOverride = null);

  for (final c in _cases) {
    testWidgets('لايت: ${c.name} بلا مصطلح محاسبيّ', (tester) async {
      await _mount(tester, 'lite', c.home);
      if (c.opens) await _open(tester);
      expect(shownAccounting(tester), isEmpty);
      final texts = shownTexts(tester);
      for (final t in c.both) {
        expect(texts, contains(t), reason: 'حُجب عن لايت ما ليس محاسبة');
      }
      for (final t in c.fullOnly) {
        expect(texts, isNot(contains(t)));
      }
      await _close(tester);
    });

    testWidgets('الكاملة: ${c.name} لم تنقص', (tester) async {
      await _mount(tester, 'full', c.home);
      if (c.opens) await _open(tester);
      expect(shownTexts(tester), containsAll([...c.both, ...c.fullOnly]));
      await _close(tester);
    });
  }

  group('تفاصيل مرتجع المبيعات', () {
    final details = SalesReturnDetails(
      items: const [
        SalesReturnDetailItem(name: 'قهوة', quantity: 1, unitAmount: 5),
      ],
      journalEntries: [
        SalesReturnJournalLink(
            id: 1, number: 'JE-7', date: DateTime(2026), //
            referenceType: 'sales_return'),
      ],
    );
    final row = ReturnRecordRow(
      key: 'p2',
      number: 'RET-2',
      status: ReturnRecordStatus.posted,
      originalInvoiceId: 1,
      documentId: 2,
      originalInvoiceNumber: 'INV-1',
      partyName: 'عميل',
      date: DateTime(2026),
      total: 5,
    );
    for (final (edition, matcher) in [
      ('lite', findsNothing),
      ('full', findsOneWidget),
    ]) {
      testWidgets(edition, (tester) async {
        await _mount(
          tester,
          edition,
          Scaffold(
              body: SingleChildScrollView(
                  child: SalesReturnDetailsBody(row: row))),
          overrides: [
            salesReturnDetailsProvider.overrideWith((ref, k) async => details),
          ],
        );
        expect(find.byKey(const Key('return_details_items')), findsOneWidget);
        expect(find.byKey(const Key('return_details_journal')), matcher);
        if (edition == 'lite') expect(shownAccounting(tester), isEmpty);
        await _close(tester);
      });
    }
  });

  for (final (edition, matcher) in [
    ('lite', findsNothing),
    ('full', findsOneWidget),
  ]) {
    testWidgets('$edition: «اليومية العامة» في بحث Ctrl+K', (tester) async {
      await _mount(
        tester,
        edition,
        GlobalSearchOmnibox(
            onNavigateToScreen: (_) {}, child: const Scaffold(body: Text('جسم'))),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await _beat(tester);
      await tester.enterText(find.byType(TextField), 'اليومية');
      await _beat(tester);
      expect(find.widgetWithText(ListTile, 'اليومية العامة'), matcher);
      await tester.enterText(find.byType(TextField), 'الأصناف');
      await _beat(tester);
      expect(find.byType(ListTile), findsOneWidget);
      await _close(tester);
    });
  }
}