// الدفعة 5 (عكس مرتجع مرحَّل): زرُّ «عكس» في سجلّ مرتجعات المبيعات وحوارُه.
//
// ما يُقاس:
//   • الزرُّ يظهر لصفّ مرتجع الشكل (أ) المرحَّل بدل «إلغاء المرتجع»، ويبقى
//     الإلغاءُ القائم لمستند المرتجع، ويغيب إن كان الحدثُ معكوساً أصلاً؛
//   • الزرُّ محروسٌ بـ`sales_return_delete` (يمرّ بموافقة مسؤول لا بالحوار);
//   • الحوار يرفض سبباً فارغاً/قصيراً، والخيارُ (د) يطلب وردية؛
//   • الاستدعاء يمرّ بسند `SRET-N` لا بمعرّف الفاتورة وحده؛
//   • رفضُ الخدمة يظهر بنصّه العربيّ لا خاماً، وتُحدَّث القائمةُ بعد النجاح.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/document_record_providers.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/return_records_providers.dart';
import 'package:picpos_erp/data/providers/return_reversal_providers.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/presentation/providers/sales_return_provider.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/screens/sales_return_records_picpos_screen.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/widgets/return_reversal_approver.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/widgets/return_reversal_dialog.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';

import '../helpers/attachments_test_overrides.dart';

final _now = DateTime.now();

db.SalesInvoiceData _invoice(int id) => db.SalesInvoiceData(serviceAmount: 0, 
  id: id,
  invoiceNumber: 'INV-020$id',
  customerId: 5,
  warehouseId: 1,
  userId: 1,
  invoiceDate: _now,
  subtotal: 5,
  discount: 0,
  tax: 0,
  total: 5,
  paid: 0,
  paidUnallocated: 0,
  roundingAdjustment: 0,
  cashPaid: 0,
  bankPaid: 0,
  clickPaid: 0,
  paymentMethod: 'cash',
  saleType: 'retail',
  status: 'returned',
  deliveryFee: 0,
  isLocked: false,
  isDeleted: false,
  updatedAt: _now,
  rowVersion: 1,
  createdAt: _now,
);

SalesReturnRecordEntry _posted(
  String key,
  String number,
  int invoiceId, {
  int? documentId,
}) => SalesReturnRecordEntry(
  row: ReturnRecordRow(
    key: key,
    status: ReturnRecordStatus.posted,
    number: number,
    date: _now,
    originalInvoiceId: invoiceId,
    originalInvoiceNumber: 'INV-020$invoiceId',
    total: 5,
    settlement: 'cash',
    documentId: documentId,
  ),
  originalInvoice: _invoice(invoiceId),
);

// الشكل (أ): استمارة/مسودة بلا مستند · الشكل (ب): وثيقة مرتجع · معكوس أصلاً.
final _entries = [
  _posted('p1', 'SRET-7', 1),
  _posted('p2:55', 'SRET-8', 2, documentId: 55),
  _posted('p3', 'SRET-9', 3),
];

db.User _user(int id) => db.User(
  id: id,
  username: 'u$id',
  passwordHash: '',
  passwordSalt: '',
  displayName: 'User $id',
  defaultScreen: '0',
  isLocked: false,
  isActive: true,
  discountLimitIsPercent: true,
  forcePasswordChange: false,
  createdAt: DateTime(2026, 1, 1),
  rowVersion: 1,
);

class _Executor extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    isAuthenticated: true,
    userWithRole: db.UserWithRole(user: _user(5)),
  );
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

class _FakeService implements SalesReturnReversalService {
  _FakeService(this.onReverse);
  final Future<ReturnReversalResult> Function(ReturnReversalRequest) onReverse;
  @override
  Future<ReturnReversalResult> reverse(ReturnReversalRequest r) => onReverse(r);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _result = ReturnReversalResult(
  mirrorEntryId: 11,
  cashEntryId: 12,
  movementIds: [1],
  activityLogId: 3,
  amount: 5,
);

const _ownerPerms = ['sales_return_view', 'sales_return_print', 'sales_return_delete'];

class _Harness {
  int loads = 0;
  final requests = <ReturnReversalRequest>[];
  int approverCalls = 0;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  List<String> perms = _ownerPerms,
  Future<ReturnReversalResult> Function(ReturnReversalRequest)? service,
  int? approver = 9,
}) async {
  final h = _Harness();
  tester.view.physicalSize = const Size(1366, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        salesReturnRecordsProvider.overrideWith((ref, w) async {
          h.loads++;
          return _entries;
        }),
        returnReversedProvider.overrideWith(
          (ref, k) async => k.voucher == 'SRET-9',
        ),
        returnReversalShiftsProvider.overrideWith(
          (ref, k) async => const ReturnReversalShiftChoices(
            amount: 5,
            shifts: [
              ReturnReversalShiftOption(
                shiftId: 2,
                closeEntryNumber: 'JE-2026-00006',
                remainingSurplus: 10,
                openingBalance: 0,
                expectedCash: -10,
                actualCash: 0,
              ),
            ],
          ),
        ),
        returnReversalEntryNumbersProvider.overrideWith(
          (ref, ids) async => ['JE-11', 'JE-12'],
        ),
        returnReversalApproverProvider.overrideWithValue((ctx) async {
          h.approverCalls++;
          return approver;
        }),
        salesReturnReversalServiceProvider.overrideWithValue(
          _FakeService((r) {
            h.requests.add(r);
            return (service ?? (_) async => _result)(r);
          }),
        ),
        authProvider.overrideWith(_Executor.new),
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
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
  return h;
}

Future<void> _select(WidgetTester tester, String number) async {
  await tester.tap(find.text(number));
  await tester.pumpAndSettle();
}

Future<void> _openDialog(WidgetTester tester) async {
  await _select(tester, 'SRET-7');
  await tester.tap(find.byKey(const Key('return_row_reverse')));
  await tester.pumpAndSettle();
}

Finder get _run => find.widgetWithText(ElevatedButton, tr('تنفيذ العكس'));

bool _runEnabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(_run).onPressed != null;

Future<void> _fill(
  WidgetTester tester, {
  String reason = 'خطأ في التسجيل',
  String side = 'خسائر أخطاء تشغيل',
}) async {
  await tester.enterText(find.byKey(const Key('return_reversal_reason')), reason);
  await tester.tap(find.text(tr(side)));
  await tester.pumpAndSettle();
}

Future<void> _execute(WidgetTester tester) async {
  await tester.tap(_run);
  await tester.pumpAndSettle();
  // التأكيد النهائي بنصّ الأثر.
  expect(find.textContaining('لا يُحذف أي قيد ولا يُعدَّل'), findsOneWidget);
  await tester.tap(find.text(tr('تنفيذ العكس')).last);
  await tester.pumpAndSettle();
  // يستنفد مؤقّتَ الإشعار (نجاحٌ أو خطأٌ عامّ) كي لا يبقى معلّقاً.
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  setUpAll(() {
    final raw = File('assets/i18n/en.json').readAsStringSync();
    I18nCatalog.setCatalog({
      for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
        if (e.value is String) e.key: e.value as String,
    });
  });

  group('زرّ «عكس» في صفوف السجلّ', () {
    testWidgets('مرتجع الشكل (أ) المرحَّل: «عكس» بدل «إلغاء المرتجع»', (t) async {
      await _pump(t);
      await _select(t, 'SRET-7');
      expect(find.byKey(const Key('return_row_reverse')), findsOneWidget);
      expect(find.byTooltip(tr('إلغاء المرتجع')), findsNothing);
    });

    testWidgets('مستند المرتجع (الشكل ب) يبقى على مسار الإلغاء القائم', (t) async {
      await _pump(t);
      await _select(t, 'SRET-8');
      expect(find.byKey(const Key('return_row_reverse')), findsNothing);
      expect(find.byTooltip(tr('إلغاء المرتجع')), findsOneWidget);
    });

    testWidgets('لا يظهر الزر إن كان الحدث معكوساً أصلاً', (t) async {
      await _pump(t);
      await _select(t, 'SRET-9');
      expect(find.byKey(const Key('return_row_reverse')), findsNothing);
      expect(find.byKey(const Key('return_row_view')), findsOneWidget);
    });

    testWidgets('بلا sales_return_delete لا يُفتح الحوار (موافقة مسؤول بدلاً منه)',
        (t) async {
      await _pump(t, perms: const ['sales_return_view']);
      await _select(t, 'SRET-7');
      await t.tap(find.byKey(const Key('return_row_reverse')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.byType(ReturnReversalDialog), findsNothing);
      expect(find.text(tr('تصريح المسؤول مطلوب')), findsOneWidget);
    });
  });

  group('حوار العكس', () {
    testWidgets('يعرض السند والفاتورة والمبلغ ويعطّل التنفيذ بلا سبب', (t) async {
      await _pump(t);
      await _openDialog(t);
      expect(find.byType(ReturnReversalDialog), findsOneWidget);
      expect(find.text('SRET-7'), findsWidgets);
      expect(find.text('INV-0201'), findsWidgets);
      expect(_runEnabled(t), isFalse);
    });

    testWidgets('سبب قصير (< 5 أحرف) يُعطّل التنفيذ ويُظهر الخطأ', (t) async {
      await _pump(t);
      await _openDialog(t);
      await _fill(t, reason: 'abcd');
      expect(_runEnabled(t), isFalse);
      expect(find.textContaining('سبب العكس إلزامي'), findsOneWidget);
      await t.enterText(find.byKey(const Key('return_reversal_reason')), 'abcde');
      await t.pumpAndSettle();
      expect(_runEnabled(t), isTrue);
    });

    testWidgets('الخيار (د) يطلب وردية قبل التمكين', (t) async {
      await _pump(t);
      await _openDialog(t);
      await _fill(t, side: 'تسوية مقابل فائض الوردية');
      expect(_runEnabled(t), isFalse);
      await t.tap(find.byKey(const Key('return_reversal_shift')));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('وردية #2').last);
      await t.pumpAndSettle();
      expect(_runEnabled(t), isTrue);
    });

    testWidgets('الاستدعاء يمرّ بسند SRET-N لا بمعرّف الفاتورة', (t) async {
      final h = await _pump(t);
      await _openDialog(t);
      await _fill(t, side: 'تسوية مقابل فائض الوردية');
      await t.tap(find.byKey(const Key('return_reversal_shift')));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('وردية #2').last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('return_reversal_evidence')), 'درج صفر');
      await _execute(t);
      expect(h.requests, hasLength(1));
      final r = h.requests.single;
      expect(r.returnVoucher, 'SRET-7');
      expect(r.originalInvoiceId, 1);
      expect(r.cashSide, ReturnReversalCashSide.shiftSurplus);
      expect(r.shiftId, 2);
      expect(r.executedBy, 5);
      expect(r.approvedBy, 9);
      expect(r.reason, 'خطأ في التسجيل');
      expect(r.evidence, 'درج صفر');
      expect(find.byType(ReturnReversalDialog), findsNothing);
      expect(h.loads, greaterThan(1), reason: 'القائمة تُحدَّث بعد النجاح');
    });

    testWidgets('خسائر أخطاء التشغيل لا تحمل وردية', (t) async {
      final h = await _pump(t);
      await _openDialog(t);
      await _fill(t);
      await _execute(t);
      expect(h.requests.single.cashSide, ReturnReversalCashSide.operatingLoss);
      expect(h.requests.single.shiftId, isNull);
    });

    testWidgets('رفض المسؤول: لا استدعاء للخدمة', (t) async {
      final h = await _pump(t, approver: null);
      await _openDialog(t);
      await _fill(t);
      await _execute(t);
      expect(h.approverCalls, 1);
      expect(h.requests, isEmpty);
      expect(find.byType(ReturnReversalDialog), findsOneWidget);
      expect(find.byKey(const Key('return_reversal_error')), findsOneWidget);
    });

    for (final c in <(String, Exception)>[
      ('المرتجع SRET-7 معكوسٌ سابقاً', const ReturnAlreadyReversedException('المرتجع SRET-7 معكوسٌ سابقاً')),
      ('المبلغ يتجاوز فائض الوردية المتبقّي', const ReturnReversalSurplusExceededException('المبلغ يتجاوز فائض الوردية المتبقّي')),
      ('عكس مرتجع الهاتف غير مدعوم بعد', const ReturnReversalUnsupportedException('عكس مرتجع الهاتف غير مدعوم بعد')),
    ]) {
      testWidgets('خطأ الخدمة «${c.$1}» بنصّه العربي لا خاماً', (t) async {
        await _pump(t, service: (_) async => throw c.$2);
        await _openDialog(t);
        await _fill(t);
        await _execute(t);
        expect(find.text(c.$1), findsOneWidget);
        expect(find.textContaining('Exception'), findsNothing);
        expect(find.textContaining('Instance of'), findsNothing);
        expect(find.byType(ReturnReversalDialog), findsOneWidget);
      });
    }

    testWidgets('خطأ غير متوقَّع يُعرض نصاً عربياً عاماً لا خاماً', (t) async {
      await _pump(t, service: (_) async => throw StateError('boom internal'));
      await _openDialog(t);
      await _fill(t);
      await _execute(t);
      expect(find.textContaining('boom internal'), findsNothing);
      expect(find.textContaining('Bad state'), findsNothing);
    });
  });
}
