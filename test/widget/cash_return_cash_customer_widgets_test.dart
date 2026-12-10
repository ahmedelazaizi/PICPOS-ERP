// عرضُ المرتجع النقديّ: اسمُ العميل في شاشة المرتجعات (جدولٌ وتفاصيل)،
// وتسميةُ حركة الخزينة «رد مرتجع نقدي» بدل «أخرى».
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/shared_widgets/return_records_view.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart';

ReturnRecordRow _row({String? partyName}) => ReturnRecordRow(
      key: 'p1',
      status: ReturnRecordStatus.posted,
      number: 'SRET-2',
      date: DateTime(2026, 12, 10),
      originalInvoiceId: 2,
      originalInvoiceNumber: 'SRET-2',
      total: 20.97,
      partyName: partyName,
      returnType: ReturnRecordType.noInvoice,
    );

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ar'),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  group('شاشة المرتجعات: اسم العميل', () {
    testWidgets('الجدول يعرض «عميل نقدي» حين يحمله الصفّ', (tester) async {
      await _pump(
        tester,
        SizedBox(
          height: 500,
          child: ReturnRecordsTable(
            title: 'مرتجعات',
            rows: [_row(partyName: 'عميل نقدي')],
            statusChip: 0,
            onStatusChip: (_) {},
            selectedKey: null,
            onSelect: (_) {},
            partyLabel: 'العميل',
          ),
        ),
      );
      expect(find.text('عميل نقدي'), findsOneWidget);
    });

    testWidgets('المرتجع القديم بلا عميل يبقى «—» (لا يُخترع اسم)', (tester) async {
      await _pump(
        tester,
        SizedBox(
          height: 500,
          child: ReturnRecordsTable(
            title: 'مرتجعات',
            rows: [_row()],
            statusChip: 0,
            onStatusChip: (_) {},
            selectedKey: null,
            onSelect: (_) {},
            partyLabel: 'العميل',
          ),
        ),
      );
      expect(find.text('عميل نقدي'), findsNothing);
      expect(find.text('—'), findsWidgets);
    });

    testWidgets('حقول التفاصيل: العميل «عميل نقدي» أو «—»', (tester) async {
      await _pump(
        tester,
        Column(children: returnRecordFields(_row(partyName: 'عميل نقدي'), partyLabel: 'العميل')),
      );
      expect(find.text('عميل نقدي'), findsOneWidget);
      await _pump(
        tester,
        Column(children: returnRecordFields(_row(), partyLabel: 'العميل')),
      );
      expect(find.text('عميل نقدي'), findsNothing);
    });
  });

  group('حركة الخزينة: رد المرتجع النقدي', () {
    testWidgets('التصنيف `return` يُسمّى «رد مرتجع نقدي» لا «أخرى»', (tester) async {
      late AppLocalizations l;
      await _pump(
        tester,
        Builder(builder: (c) {
          l = AppLocalizations.of(c)!;
          return const SizedBox();
        }),
      );
      expect(treasuryCategoryLabel(l, 'return'), 'رد مرتجع نقدي');
      expect(treasuryCategoryLabel(l, 'return'), isNot(l.other));
      // بقيّة التصنيفات كما كانت.
      expect(treasuryCategoryLabel(l, 'sales'), l.sales);
      expect(treasuryCategoryLabel(l, 'expense'), l.expense);
      expect(treasuryCategoryLabel(l, 'something_else'), l.other);
    });

    test('الجهة المعروضة: التصنيفُ أولاً للردّ، والاسمُ للبقيّة', () {
      String f(String cat, String? name) => treasuryMovementParty(
          category: cat, categoryLabel: 'تصنيف', partyName: name);
      expect(f('return', null), 'تصنيف');
      expect(f('return', 'عميل نقدي'), 'تصنيف — عميل نقدي');
      expect(f('sales', null), 'تصنيف');
      expect(f('sales', 'فلان'), 'فلان');
    });

    testWidgets('صفّ الحركة يعرض «رد مرتجع نقدي»', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 900,
          child: TreasuryMovementRowPicpos(
            isReceipt: false,
            voucherNumber: 'PMT-2',
            time: 'اليوم 10:00',
            party: treasuryMovementParty(
                category: 'return',
                categoryLabel: 'رد مرتجع نقدي',
                partyName: null),
            safeName: 'الصندوق',
            amount: 20.97,
          ),
        ),
      );
      expect(find.text('رد مرتجع نقدي'), findsOneWidget);
      expect(find.text('أخرى'), findsNothing);
    });
  });
}
