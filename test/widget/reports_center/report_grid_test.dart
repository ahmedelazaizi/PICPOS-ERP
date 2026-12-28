import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_grid.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_slots.dart';

import '../../helpers/real_cairo_font.dart';
import '../../helpers/reports_center_fixture.dart';

void main() {
  setUpAll(loadRealCairoFont);

  late FakeReportEngine engine;
  late ReportsCenterController controller;
  late List<ReportDocumentRef> opened;

  Future<void> open(
    WidgetTester tester, {
    MemoryLayoutStore? layouts,
    Size size = const Size(1366, 768),
  }) async {
    opened = [];
    controller = reportsController(engine: engine, layouts: layouts)
      ..open('sales_main');
    addTearDown(controller.dispose);
    await pumpReportsCenter(tester, controller,
        size: size, slots: ReportsCenterSlots(onOpenDocument: opened.add));
    await tester.tap(find.byKey(const Key('report_run')));
    await tester.pumpAndSettle();
  }

  setUp(() => engine = FakeReportEngine());

  Finder header(String id) => find.byKey(ValueKey('report_grid_header_$id'));

  /// أرقام المستندات كما تظهر من أعلى إلى أسفل.
  List<String> documents(WidgetTester tester) {
    final cells = find.textContaining(RegExp(r'^1\d{5}$')).evaluate().toList()
      ..sort((a, b) => tester
          .getTopLeft(find.byWidget(a.widget))
          .dy
          .compareTo(tester.getTopLeft(find.byWidget(b.widget)).dy));
    return [for (final c in cells) (c.widget as Text).data!];
  }

  Future<void> press(WidgetTester tester, List<LogicalKeyboardKey> keys,
      {LogicalKeyboardKey? holding}) async {
    if (holding != null) await tester.sendKeyDownEvent(holding);
    for (final key in keys) {
      await tester.sendKeyEvent(key);
    }
    if (holding != null) await tester.sendKeyUpEvent(holding);
    await tester.pumpAndSettle();
  }

  testWidgets('فرز فرع ثم إجمالي تنازلياً بالنقر مع Ctrl', (tester) async {
    await open(tester);
    await tester.tap(header('branch'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(header('sales_total'));
    await tester.pumpAndSettle();
    await tester.tap(header('sales_total'));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(documents(tester), [
      '100453', '100457', '100451', // إربد
      '100456', '100458', '100452', // الرئيسي
      '100454', '100455', // الزرقاء
    ]);
    expect(find.descendant(of: header('branch'), matching: find.text('1')),
        findsOneWidget);
    expect(find.descendant(of: header('sales_total'), matching: find.text('2')),
        findsOneWidget);
  });

  testWidgets('ثلاث مجموعات فروع بمجاميعها، والعام 9,271.550',
      (tester) async {
    await open(tester);
    controller.setGroupBy('branch');
    await tester.pumpAndSettle();
    expect(find.text('إربد (3)'), findsOneWidget);
    expect(find.text('الرئيسي (3)'), findsOneWidget);
    expect(find.text('الزرقاء (2)'), findsOneWidget);
    // المدفوع يساوي الإجمالي في العينة، فكل مجموع يظهر في عموديه.
    for (final total in ['3,172.550', '4,483.300', '1,615.700']) {
      expect(find.text(total), findsNWidgets(2), reason: total);
    }
    expect(find.text('الإجمالي العام'), findsOneWidget);
    expect(find.text('9,271.550 JOD'), findsOneWidget, reason: 'المؤشر');
    expect(find.text('9,271.550'), findsNWidgets(2),
        reason: 'الإجمالي والمدفوع في السطر العام');
  });

  testWidgets('الإخفاء والتثبيت من نافذة الأعمدة يبقيان بعد إعادة الفتح',
      (tester) async {
    final layouts = MemoryLayoutStore();
    await open(tester, layouts: layouts);
    await tester.tap(find.byKey(const Key('report_columns')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('report_column_payment_method')),
        matching: find.byType(Checkbox)));
    await tester.tap(find.byKey(const ValueKey('report_column_pin_customer')));
    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();

    void check() {
      expect(header('payment_method'), findsNothing);
      // المثبَّت أول السطر، أي أقصى اليمين.
      expect(tester.getTopRight(header('customer')).dx,
          greaterThan(tester.getTopRight(header('document')).dx));
    }

    check();
    await tester.pumpWidget(const SizedBox());
    await open(tester, layouts: layouts);
    check();
  });

  testWidgets('الرأس والإجمالي ثابتان، والمثبَّت لا يتحرك مع التمرير الأفقي',
      (tester) async {
    engine.respond = (r) async => mockupResult(r, rows: [
          for (var i = 0; i < 50; i++)
            {...mockupInvoices[i % 8], 'document': '${200000 + i}'},
        ]);
    final layouts = MemoryLayoutStore();
    await open(tester, layouts: layouts, size: const Size(1024, 768));
    controller.setLayout(
        controller.current!.layout.withPinned('document', pinned: true));
    await tester.pumpAndSettle();
    final pinnedAt = tester.getTopLeft(header('document'));
    final movingAt = tester.getTopLeft(header('customer'));
    final totalAt = tester.getTopLeft(find.text('الإجمالي العام'));

    await tester.drag(header('customer'), const Offset(200, 0),
        kind: PointerDeviceKind.touch);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header('document')), pinnedAt);
    expect(tester.getTopLeft(header('customer')).dx, greaterThan(movingAt.dx));

    expect(find.text('200049'), findsOneWidget);
    // السحب من العمود المثبَّت يحرّك بقية الأعمدة معه.
    await tester.drag(find.text('200048'), const Offset(0, -300),
        kind: PointerDeviceKind.touch);
    await tester.pumpAndSettle();
    expect(find.text('200049'), findsNothing);
    expect(tester.getTopLeft(header('document')).dy, pinnedAt.dy);
    expect(tester.getTopLeft(find.text('الإجمالي العام')), totalAt);
    // العمود المثبَّت والبقية على السطر نفسه.
    final customers = find.text('مؤسسة الخليج');
    expect(
      [
        for (var i = 0; i < customers.evaluate().length; i++)
          tester.getCenter(customers.at(i)).dy,
      ],
      contains(tester.getCenter(find.text('200017')).dy),
    );
  });

  testWidgets('لوحة المفاتيح: فتح مستند، وفرز من الرأس، وصفحة تالية',
      (tester) async {
    engine.respond = (r) async => mockupResult(r, rowCount: 1250, rows: [
          for (var i = 0; i < 50; i++)
            {...mockupInvoices[i % 8], 'document': '${200000 + i}'},
        ]);
    await open(tester, size: const Size(1024, 768));
    controller.toggleSort('document');
    await tester.pumpAndSettle();
    await tester.tap(find.text('200000'));
    await tester.pumpAndSettle();
    expect(opened.single.row['document'], '200000');
    opened.clear();

    // السهم الأيسر يتقدم في العربية، والأيمن يرجع.
    await press(tester, [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.enter,
    ]);
    expect(opened, isEmpty, reason: 'خلية التاريخ لا تفتح مستنداً');
    await press(
        tester, [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.enter]);
    expect(opened.single.row['document'], '200001');

    // آخر صف خارج العرض: يُتمرَّر إليه.
    expect(find.text('200049'), findsNothing);
    await press(tester, [LogicalKeyboardKey.end],
        holding: LogicalKeyboardKey.controlLeft);
    await press(tester, [LogicalKeyboardKey.home, LogicalKeyboardKey.enter]);
    expect(find.text('200049'), findsOneWidget);
    expect(opened.last.row['document'], '200049');

    await press(tester, [LogicalKeyboardKey.pageUp]);
    await press(tester, [LogicalKeyboardKey.home],
        holding: LogicalKeyboardKey.controlLeft);
    // إلى الرأس ثم آخر عمود: Enter يفرز به.
    await press(tester, [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.end,
      LogicalKeyboardKey.enter,
    ]);
    expect(engine.requests.last.sort!.single.id, 'sales_remaining');
    expect(tester.getRect(header('sales_remaining')).left,
        greaterThanOrEqualTo(0));

    await press(tester, [LogicalKeyboardKey.pageDown],
        holding: LogicalKeyboardKey.controlLeft);
    expect(engine.requests.last.page, 2);
  });

  testWidgets('رقم المستند نص حين لا فاتح له', (tester) async {
    controller = reportsController(engine: engine)..open('sales_main');
    addTearDown(controller.dispose);
    await pumpReportsCenter(tester, controller);
    await tester.tap(find.byKey(const Key('report_run')));
    await tester.pumpAndSettle();
    Color? ink(String text) =>
        tester.widget<Text>(find.text(text)).style!.color;
    expect(ink('100458'), ink('شركة النور'));
  });

  testWidgets('البحث يُنفَّذ بـEnter على كامل النتائج من الصفحة الأولى',
      (tester) async {
    engine.respond = (r) async => mockupResult(r, rowCount: 1250);
    await open(tester);
    controller.goToPage(3);
    await tester.pumpAndSettle();
    final before = engine.requests.length;
    await tester.enterText(find.byKey(const Key('report_search')), 'نور');
    await tester.pumpAndSettle();
    expect(engine.requests, hasLength(before));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(engine.requests.last.search, 'نور');
    expect(engine.requests.last.page, 1);
  });
}
