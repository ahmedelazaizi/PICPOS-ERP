// منتقي القالب القابل للبحث في حوار «ربط القالب بطابعة» + رجوع شاشة الحسم.
//
// ⚠️ المستودعاتُ زائفةٌ والمزوِّدُ يبقى (كما في `template_resolution_screen_test`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/screen_navigation_provider.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/domain/repositories/printers_repository.dart';
import 'package:picpos_erp/presentation/template_resolution_picpos/screens/template_resolution_picpos_screen.dart';
import 'package:picpos_erp/presentation/template_resolution_picpos/widgets/printer_template_binding_dialog.dart';
import 'package:picpos_erp/presentation/template_resolution_picpos/widgets/searchable_template_picker.dart';
import 'package:picpos_erp/services/printing/paper_compatibility.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate _template(int id, String name, double width) => InvoiceTemplate(
  id: id,
  name: name,
  type: 'a4',
  templateCategory: 'invoice',
  isDefault: false,
  paperSize: width > 100 ? 'A4' : 'thermal',
  paperWidth: width,
  margins: '10,10,10,10',
  defaultFont: 'Cairo',
  defaultFontSize: 10,
  isActive: true,
  layoutVersion: 1,
  createdAt: _t0,
  updatedAt: _t0,
);

class _Templates implements IInvoiceTemplatesRepository {
  _Templates(this.templates);
  final List<InvoiceTemplate> templates;
  final activated = <int>[];

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => templates;

  @override
  Future<List<TemplateBinding>> getAllBindings() async => [];

  @override
  Future<int?> quickSaleTemplateId(String documentType) async => null;

  @override
  Future<List<TemplateBinding>> activateBinding({
    required int templateId,
    required String documentType,
    int? branchId,
    int? printerId,
    String? locale,
    double? printerWidthMm,
  }) async {
    activated.add(templateId);
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Printers implements IPrintersRepository {
  _Printers(this.printers);
  final List<Printer> printers;

  @override
  Future<List<Printer>> getPrinters() async => printers;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _printer80 = Printer(
  id: 17,
  name: 'Microsoft Print to PDF',
  printerType: 'thermal',
  purpose: 'pos_receipt',
  isActive: true,
  paperWidthMm: 80,
  createdAt: _t0,
  rowVersion: 0,
);

TemplatePickerEntry _entry(
  int id,
  String name,
  double width, {
  String category = 'invoice',
}) =>
    TemplatePickerEntry(
      id: id,
      name: name,
      type: 'a4',
      category: category,
      paperWidth: width,
      fit: checkPaperFit(templateWidthMm: width, printerWidthMm: 80),
    );

void main() {
  group('filterTemplateEntries — تسويةٌ عربيّة', () {
    final entries = [
      _entry(1, 'فاتورة بيع — عصري بشريط لوني A4', 210),
      _entry(2, 'إيصال حراري مُختصر', 80, category: 'receipt'),
      _entry(3, 'قالب ضيّق', 58, category: 'label'),
    ];

    test('تجاهلُ التشكيل وأشكال الهمزة والتاء المربوطة', () {
      expect(filterTemplateEntries(entries, 'فَاتُورَه').map((e) => e.id), [1]);
      expect(filterTemplateEntries(entries, 'ايصال').map((e) => e.id), [2]);
      expect(filterTemplateEntries(entries, 'إيصال').map((e) => e.id), [2]);
    });

    test('جزءُ نصٍّ في الاسم', () {
      expect(filterTemplateEntries(entries, 'عصري').map((e) => e.id), [1]);
    });

    test('شارةُ الورق: A4 و80mm و58mm', () {
      expect(filterTemplateEntries(entries, 'a4').map((e) => e.id), [1]);
      expect(filterTemplateEntries(entries, '80mm').map((e) => e.id), [2]);
      expect(filterTemplateEntries(entries, '58MM').map((e) => e.id), [3]);
    });

    test('الفئةُ بالعربيّة والكلماتُ المتعدّدة تُجمَع بـ«و»', () {
      expect(filterTemplateEntries(entries, 'فاتوره').map((e) => e.id), [1]);
      expect(filterTemplateEntries(entries, 'عصري a4').map((e) => e.id), [1]);
      expect(filterTemplateEntries(entries, 'عصري 58mm'), isEmpty);
    });

    test('بحثٌ فارغٌ يُرجع الكلّ', () {
      expect(filterTemplateEntries(entries, '  ').length, 3);
    });
  });

  Future<_Templates> openDialog(
    WidgetTester tester,
    List<InvoiceTemplate> templates,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _Templates(templates);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(repo),
          printersRepositoryProvider.overrideWithValue(_Printers([_printer80])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => const PrinterTemplateBindingDialog(
                    documentType: 'sales_invoice',
                    branchId: null,
                    locale: 'ar',
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('binding-template-picker')));
    await tester.pumpAndSettle();
  }

  group('حوار الربط — منتقي قابل للبحث', () {
    final templates = [
      _template(1, 'فاتورة بيع — عصري بشريط لوني A4', 210),
      _template(2, 'فاتورة مبسّطة حراري', 80),
      _template(3, 'فاتورة صغيرة', 58),
    ];

    testWidgets('الكتابةُ تُرشّح القائمةَ حيّاً وحقلُ البحث موجود', (
      tester,
    ) async {
      await openDialog(tester, templates);
      await openPicker(tester);

      expect(find.byKey(const ValueKey('template-picker-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-3')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('template-picker-search')),
        'عَصْرِي',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('template-option-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-2')), findsNothing);
      expect(find.byKey(const ValueKey('template-option-3')), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('template-picker-search')),
        '58mm',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('template-option-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-1')), findsNothing);
    });

    testWidgets('بلا تطابق ⇒ «لا توجد قوالب مطابقة»', (tester) async {
      await openDialog(tester, templates);
      await openPicker(tester);
      await tester.enterText(
        find.byKey(const ValueKey('template-picker-search')),
        'zzzz',
      );
      await tester.pumpAndSettle();
      expect(find.text('لا توجد قوالب مطابقة'), findsOneWidget);
      expect(find.byKey(const ValueKey('template-option-1')), findsNothing);
    });

    testWidgets('قالبٌ أعرضُ من الطابعة قابلٌ للاختيار ويظهر تحذيرُه', (
      tester,
    ) async {
      final repo = await openDialog(tester, templates);
      // الافتراضيُّ متوافق ⇒ لا تحذيرَ بعد.
      expect(find.byKey(const ValueKey('binding-fit-warning')), findsNothing);

      await openPicker(tester);
      // العنصرُ الأعرضُ يحمل تحذيرَه في السطر الفرعيّ.
      expect(find.textContaining('سيُقصّ المطبوع'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('template-option-1')));
      await tester.pumpAndSettle();

      // اختيارٌ فعليٌّ: تحذيرٌ مضمَّنٌ تحت المنتقي + تلميحُ إدارة الطابعات.
      expect(find.byKey(const ValueKey('binding-fit-warning')), findsOneWidget);
      expect(find.textContaining('سيُقصّ المطبوع'), findsOneWidget);
      expect(
        find.text('يمكن تعديل عرض الطابعة من إدارة الطابعات'),
        findsOneWidget,
      );
      expect(find.textContaining('عصري بشريط لوني A4'), findsWidgets);

      // الحفظُ يطلب تأكيداً بسبب القصّ — الرجوعُ لا يحفظ.
      await tester.tap(find.text('حفظ الربط'));
      await tester.pumpAndSettle();
      expect(find.text('قد يُقصّ المطبوع'), findsOneWidget);
      await tester.tap(find.text('رجوع'));
      await tester.pumpAndSettle();
      expect(repo.activated, isEmpty);

      // والتأكيدُ يحفظ.
      await tester.tap(find.text('حفظ الربط'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('binding-confirm-clipping')));
      await tester.pumpAndSettle();
      expect(repo.activated, [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Enter في البحث يختار أوّلَ نتيجة', (tester) async {
      final repo = await openDialog(tester, templates);
      await openPicker(tester);
      await tester.enterText(
        find.byKey(const ValueKey('template-picker-search')),
        'مبسطه',
      );
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      // لا تحذيرَ: 80مم على طابعة 80 — الحفظُ مباشر.
      await tester.tap(find.text('حفظ الربط'));
      await tester.pumpAndSettle();
      expect(repo.activated, [2]);
    });
  });

  group('زرُّ الرجوع في شاشة الحسم', () {
    Widget app({required Widget home, ProviderContainer? container}) {
      final overrides = [
        invoiceTemplatesRepositoryProvider.overrideWithValue(_Templates([])),
        printersRepositoryProvider.overrideWithValue(_Printers([])),
        allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
      ];
      return UncontrolledProviderScope(
        container: container ?? ProviderContainer(overrides: overrides),
        child: MaterialApp(home: home),
      );
    }

    ProviderContainer makeContainer() => ProviderContainer(
      overrides: [
        invoiceTemplatesRepositoryProvider.overrideWithValue(_Templates([])),
        printersRepositoryProvider.overrideWithValue(_Printers([])),
        allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
      ],
    );

    testWidgets('مدفوعةً على راوت: السهمُ يرجع إلى الشاشة السابقة', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = makeContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(
          container: container,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const TemplateResolutionPicposScreen(),
                  ),
                ),
                child: const Text('الإعدادات'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('الإعدادات'));
      await tester.pumpAndSettle();
      expect(find.text('حسم القوالب والطابعات'), findsOneWidget);

      await tester.tap(find.byKey(const Key('picpos_header_back')));
      await tester.pumpAndSettle();
      expect(find.text('حسم القوالب والطابعات'), findsNothing);
      expect(find.text('الإعدادات'), findsOneWidget);
      expect(container.read(screenNavigationProvider), isNull);
    });

    testWidgets('كتابٌ بلا تاريخ: السهمُ ظاهرٌ ويفتح الإعدادات', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = makeContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(
          container: container,
          home: const TemplateResolutionPicposScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final back = find.byKey(const Key('picpos_header_back'));
      expect(back, findsOneWidget);
      await tester.tap(back);
      await tester.pumpAndSettle();
      final req = container.read(screenNavigationProvider);
      expect(req, isNotNull);
      expect(req!.screenIndex, ScreenId.settings.navigationIndex);
    });
  });
}
