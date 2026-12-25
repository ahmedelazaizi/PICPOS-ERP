// P4-ج — حوارُ سند القبض (PicPos) بشيكين: الحوارُ صادقٌ ويستدعي مساراً واحداً.
//
// بوّابةٌ مزيَّفة (لا قاعدةَ حقيقيّةً في ويدجت — تُعلِّق `pumpAndSettle`؛ والذرّيّةُ
// نفسُها مقيسةٌ على قاعدةٍ حقيقيّةٍ في `test/unit/cheque_receipt_atomic_test.dart`
// وعبر HTTP في `test/integration/cheque_receipt_host_test.dart`):
//  • فشل ⇒ الخطأُ الحقيقيّ ظاهر، **لا «نجاح» ولا إغلاق**، والإدخالُ باقٍ.
//  • نجاحٌ ⇒ نداءٌ **واحدٌ** يحمل السندَ كلَّه (شيكان ٣٧٥ + ٣٧٥، خصمٌ ٥٠، عميلٌ
//    وخزينة)، يُغلَق الحوارُ مرّةً واحدة، ويظهر «النجاح».
//
// اللقطاتُ (1366 وعرضٌ أكبر) تُكتَب إلى D:\qa\screens\p4c حين `P4C_SNAPSHOTS=1`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/cheque_receipt_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/activity_log_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import 'package:picpos_erp/services/cheque_receipt_gateway.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';

import '../helpers/screenshot_fonts.dart';

final bool _kSnapshots = Platform.environment['P4C_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\screens\p4c';
final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// بوّابةٌ تسجّل الطلبَ وتفشل أو تنجح بحسب الحالة.
class _FakeSubmitter implements ChequeReceiptSubmitter {
  _FakeSubmitter({this.failure});
  final Object? failure;
  final List<ChequeReceiptRequest> requests = [];

  @override
  Future<ChequeReceiptResult> submit(ChequeReceiptRequest request) async {
    requests.add(request);
    if (failure != null) throw failure!;
    return const ChequeReceiptResult(
        voucherId: 41, voucherNumber: 'RV-0041', paperIds: [1, 2]);
  }
}

class _FakeTreasuryRepo implements ITreasuryRepository {
  _FakeTreasuryRepo([this.invoices = const []]);
  final List<OpenInvoiceSnapshot> invoices;

  @override
  Future<List<OpenInvoiceSnapshot>> getOpenInvoicesForParty({
    required int partyId,
    required bool forSupplier,
  }) async => invoices;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccountingRepo implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => const [];

  @override
  Future<List<Account>> getAllAccounts() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeActivityLog implements IActivityLogRepository {
  @override
  Future<int> logActivity({
    required int? userId,
    required String userName,
    required String action,
    required String entityType,
    int? entityId,
    required String description,
    String? oldValue,
    String? newValue,
    double? amount,
    String? ipAddress,
    String? deviceInfo,
    int? branchId,
  }) async =>
      1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PopCounter extends NavigatorObserver {
  int pops = 0;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
    super.didPop(route, previousRoute);
  }
}

Party _party() => Party(
      id: 7,
      name: 'عميل الشيكات',
      isCustomer: true,
      isSupplier: false,
      isDeliveryCompany: false,
      isFavorite: false,
      balance: 1000,
      creditLimit: 0,
      paymentTermsDays: 0,
      earlyPaymentDiscountPct: 0,
      earlyPaymentDiscountDays: 0,
      fixedDiscount: 0,
      priceLevel: 'default',
      accountId: null,
      currencyId: null,
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      isGlobal: true,
      isSystemDefault: false,
      rowVersion: 0,
    );

const _safe = SafeData(
  id: 3,
  name: 'الصندوق',
  safeType: 'cash',
  balance: 500,
  isDefault: true,
  isActive: true,
);

/// `pumpAndSettle` بسقفٍ — حركةٌ لا تنتهي تُفشل الاختبارَ ولا تُعلّقه.
Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 15));

/// نهايةُ الاختبار داخل جسمه: يُزال الحوارُ وتُفرَّغ مؤقّتاتُ الإشعار قبل فحص _verifyInvariants.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  late _PopCounter pops;

  setUpAll(loadScreenshotFonts);

  setUp(() => pops = _PopCounter());

  Future<void> open(WidgetTester tester, ChequeReceiptSubmitter submitter,
      {double width = 1366, bool withParty = true,
      List<OpenInvoiceSnapshot> invoices = const [], bool client = false}) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final party = _party();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chequeReceiptGatewayProvider.overrideWithValue(submitter),
          treasuryRepositoryProvider.overrideWithValue(_FakeTreasuryRepo(invoices)),
          isClientModeProvider.overrideWithValue(client),
          // جهازُ العميل لا يكتب محلّياً: لمسُ قاعدته يُفشل الحفظ.
          if (client)
            databaseProvider.overrideWith(
                (ref) => throw StateError('client wrote locally')),
          accountingRepositoryProvider.overrideWithValue(_FakeAccountingRepo()),
          activityLogRepositoryProvider.overrideWithValue(_FakeActivityLog()),
          allPartiesProvider.overrideWith((ref) => Stream.value([party])),
          scopedSafesProvider
              .overrideWith((ref) => Stream.value(const [_safe])),
          activeBranchIdProvider.overrideWith((ref) async => 1),
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['treasury_view']),
        ],
        child: RepaintBoundary(
          key: _shotKey,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            navigatorObservers: [pops],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('ar')],
            locale: const Locale('ar'),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => ReceiptVoucherDialogPicpos(
                          initialParty: withParty ? party : null),
                    ),
                    child: const Text('افتح'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await _settle(tester);
  }

  /// يملأ: شيك، رقمان، مبلغ ٨٠٠، خصم ٥٠، وخزينة.
  Future<void> fill(WidgetTester tester) async {
    await tester.tap(find.text('شيك').first);
    await _settle(tester);
    final number = find.widgetWithText(TextField, 'رقم الشيك');
    for (final n in ['CH-1', 'CH-2']) {
      await tester.enterText(number, n);
      await tester.tap(find.byIcon(PhosphorIconsBold.plus));
      await _settle(tester);
    }
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '800');
    await tester.enterText(
        find.widgetWithText(TextField, 'خصم معجل دفع (Settlement Discount)'), '50');
    await _settle(tester);
    // الخزينةُ الافتراضيّةُ تُقرأ في initState قبل وصول البثّ — تُختار صراحةً.
    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await _settle(tester);
    await tester.tap(find.text('الصندوق').last);
    await _settle(tester);
    pops.pops = 0; // اختيارُ الخزينة يغلق قائمةَ الاختيار — لا يُحسب.
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.text('حفظ'));
    await tester.pump();
    await _settle(tester);
  }

  testWidgets('defect 392: customer allocation defaults to oldest first and hides for other receipts', (tester) async {
    await open(tester, _FakeSubmitter(), invoices: [
      OpenInvoiceSnapshot(invoiceType: 'sales', id: 2, number: 'NEW',
          date: DateTime(2026, 2), total: 4, paid: 0),
      OpenInvoiceSnapshot(invoiceType: 'sales', id: 1, number: 'OLD',
          date: DateTime(2026, 1), total: 3, paid: 0),
    ]);
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '5');
    await _settle(tester);
    expect(find.text('توزيع المبلغ على الفواتير'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('voucher_alloc_sales#1'))).controller!.text, '3.000');
    expect(tester.widget<TextField>(find.byKey(const Key('voucher_alloc_sales#2'))).controller!.text, '2.000');
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '10');
    await _settle(tester);
    expect(find.text('غير مخصَّص: 3.000'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('voucher_alloc_sales#1')), '1');
    await _settle(tester);
    expect(find.text('غير مخصَّص: 5.000'), findsOneWidget);
    await tester.ensureVisible(find.text('توزيع تلقائي على الأقدم'));
    await tester.tap(find.text('توزيع تلقائي على الأقدم'));
    await _settle(tester);
    expect(find.text('غير مخصَّص: 3.000'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('voucher_alloc_sales#1'))).controller!.text, '3.000');
    expect(tester.widget<TextField>(find.byKey(const Key('voucher_alloc_sales#2'))).controller!.text, '4.000');
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>).first);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await _settle(tester);
    await tester.tap(find.text('مبيعات').last);
    await _settle(tester);
    expect(tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>).first).initialValue, 'sales');
    expect(find.text('توزيع المبلغ على الفواتير'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await _settle(tester);
    await tester.tap(find.text('أخرى').last);
    await _settle(tester);
    expect(find.text('توزيع المبلغ على الفواتير'), findsNothing);
    await _finish(tester);
  });

  testWidgets('network client sends the invoice allocation and never writes it locally', (tester) async {
    final submitter = _FakeSubmitter();
    await open(tester, submitter, client: true, invoices: [
      OpenInvoiceSnapshot(invoiceType: 'sales', id: 1, number: 'OPEN',
          date: DateTime(2026, 1), total: 700, paid: 0),
    ]);
    await fill(tester);
    expect(find.text('توزيع المبلغ على الفواتير'), findsOneWidget);
    await save(tester);
    expect(submitter.requests.single.allocations,
        [(invoiceType: 'sales', invoiceId: 1, amount: 700.0)]);
    expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
    expect(pops.pops, 1);
    await _finish(tester);
  });

  testWidgets('فشل ورقةٍ بعد السند ⇒ الخطأُ الحقيقيّ، لا «نجاح» ولا إغلاق، ويبقى الإدخال',
      (tester) async {
    final submitter = _FakeSubmitter(
        failure: Exception('ورقة تجارية برقم CH-2 (received) موجودة مسبقاً لنفس العميل'));
    await open(tester, submitter);
    await fill(tester);
    await _snap(tester, 'receipt_cheque_form_1366');
    await save(tester);

    expect(submitter.requests, hasLength(1), reason: 'نداءٌ واحدٌ للبوّابة');
    expect(find.text('تم حفظ سند القبض بنجاح'), findsNothing,
        reason: 'عُرض «نجاح» رغم الفشل');
    expect(find.textContaining('موجودة مسبقاً'), findsWidgets,
        reason: 'الخطأُ الحقيقيّ غيرُ ظاهر');
    expect(pops.pops, 0, reason: 'الحوارُ أُغلق رغم الفشل');
    expect(find.text('حفظ'), findsOneWidget, reason: 'الحوارُ لم يبقَ مفتوحاً');
    // الإدخالُ باقٍ.
    expect(find.text('CH-1'), findsOneWidget);
    expect(find.text('CH-2'), findsOneWidget);
    expect(find.widgetWithText(TextField, '800'), findsOneWidget);
    expect(find.widgetWithText(TextField, '50'), findsOneWidget);
    await _snap(tester, 'receipt_cheque_failure_1366');
    await _finish(tester);
  });

  testWidgets('النجاح ⇒ نداءٌ واحد يحمل السندَ كلَّه، يُغلَق الحوارُ مرّةً، ويظهر النجاح',
      (tester) async {
    final submitter = _FakeSubmitter();
    await open(tester, submitter);
    await fill(tester);
    await save(tester);

    expect(submitter.requests, hasLength(1));
    final r = submitter.requests.single;
    expect(r.lines.map((l) => l.number), ['CH-1', 'CH-2']);
    expect(r.lines.map((l) => l.amount), [375, 375], reason: '(٨٠٠ − ٥٠) ÷ ٢');
    expect(r.amount, 750);
    expect(r.discount, 50);
    expect(r.partyId, 7);
    expect(r.lines.every((l) => l.partyId == 7), isTrue,
        reason: 'عميلُ كلّ شيكٍ مُمرَّر لا `?? 0`');
    expect(r.safeId, 3);
    expect(r.globalId, isNotEmpty);
    expect(pops.pops, 1, reason: 'يُغلَق مرّةً واحدة');
    expect(find.text('تم حفظ سند القبض بنجاح'), findsOneWidget);
    expect(find.text('حفظ'), findsNothing, reason: 'الحوارُ أُغلق');
    await _snap(tester, 'receipt_cheque_success_1366');
    await _finish(tester);
  });

  testWidgets('عرضٌ أكبر (1920): لقطتا الفشل والنجاح', (tester) async {
    if (!_kSnapshots) return; // اللقطاتُ فقط
    final failing = _FakeSubmitter(
        failure: Exception('ورقة تجارية برقم CH-2 (received) موجودة مسبقاً لنفس العميل'));
    await open(tester, failing, width: 1920);
    await fill(tester);
    await save(tester);
    await _snap(tester, 'receipt_cheque_failure_1920');
    await _finish(tester);
  });

  testWidgets('العيب 19: فئة «تحصيل من عميل» بلا عميلٍ ⇒ الحوارُ نفسُه يمنع الحفظ',
      (tester) async {
    final submitter = _FakeSubmitter();
    await open(tester, submitter, withParty: false);
    await fill(tester);
    await save(tester);
    expect(submitter.requests, isEmpty,
        reason: 'الحوارُ يمنع الحفظ بلا عميلٍ في هذه الفئة');
    expect(find.text('الرجاء اختيار العميل'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets(
      'العيب 19: فئة «أخرى» بلا عميلٍ لا يمنعها الحوار — يُرسَل الشيكُ بلا طرفٍ فتردّه البوّابةُ لا `?? 0`',
      (tester) async {
    final submitter = _FakeSubmitter(
        failure: const ChequeReceiptException(
            'يجب تحديد العميل صاحب الشيك قبل الحفظ — لا يُقبل شيكٌ بلا طرف.'));
    await open(tester, submitter, withParty: false);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await _settle(tester);
    await tester.tap(find.text('أخرى').last);
    await _settle(tester);
    await fill(tester);
    await save(tester);
    expect(submitter.requests, hasLength(1),
        reason: 'الحوارُ لم يمنع الحفظ — الرفضُ من البوّابة');
    expect(submitter.requests.single.partyId, isNull);
    expect(submitter.requests.single.lines.every((l) => l.partyId == null), isTrue,
        reason: 'كان يُرسَل 0؛ صار الغيابُ غياباً فيُرفَض');
    expect(find.textContaining('يجب تحديد العميل صاحب الشيك'), findsWidgets);
    expect(find.text('تم حفظ سند القبض بنجاح'), findsNothing);
    expect(pops.pops, 0);
    await _finish(tester);
  });
}
