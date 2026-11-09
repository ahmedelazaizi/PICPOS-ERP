// «لون القالب» in the editor: the button exists only for a template that carries
// theme roles, swatches recolour the document, a whole picking session is ONE
// undo step, the theme is part of what is saved, and thermal paper offers the
// grayscale option.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_editor_providers.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_save_result.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/screens/template_editor_picpos_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate _template(double width) => InvoiceTemplate(
  id: 1,
  name: 'قالب',
  type: width > 100 ? 'a4' : 'thermal',
  templateCategory: 'invoice',
  isDefault: false,
  paperSize: width > 100 ? 'A4' : '80mm',
  paperWidth: width,
  paperHeight: width > 100 ? 297 : null,
  margins: '10,10,10,10',
  defaultFont: 'Cairo',
  defaultFontSize: 10,
  isActive: true,
  layoutVersion: 2,
  createdAt: _t0,
  updatedAt: _t0,
);

InvoiceTemplateElement _el(int id, {String ink = '#000000', String? fill}) =>
    InvoiceTemplateElement(
      id: id,
      templateId: 1,
      elementType: 'variable',
      content: 'company_name',
      labelAr: 'اسم الشركة',
      rowIndex: 0,
      sortOrder: id,
      flexWidth: 1,
      xPosition: 0,
      yPosition: 0,
      width: 0,
      height: 0,
      textAlign: 'right',
      fontSize: 10,
      isBold: false,
      isItalic: false,
      fontColor: ink,
      backgroundColor: fill,
      borderWidth: 0,
      isVisible: true,
      section: 'header',
      bandId: 'header',
      xMm: 0,
      yMm: 2,
      wMm: 80,
      hMm: 8,
    );

class _Repo implements IInvoiceTemplatesRepository {
  _Repo(this.elements, this.width);

  final List<InvoiceTemplateElement> elements;
  final double width;
  TemplateDocument? saved;

  @override
  Future<bool> migrateTemplateLayout(int id) async => false;

  @override
  Future<InvoiceTemplateWithData?> getTemplateWithData(int id) async =>
      InvoiceTemplateWithData(
        template: _template(width),
        elements: elements,
        tableSettings: const InvoiceTableSetting(
          id: 1,
          templateId: 1,
          xPosition: 0,
          yPosition: 200,
          width: 500,
          fontSize: 9,
          showIndex: true,
          showProductCode: false,
          showProductName: true,
          showQuantity: true,
          showUnitPrice: true,
          showDiscount: false,
          showTax: false,
          showTotal: true,
          showUnit: false,
          showBarcode: false,
          showNotes: false,
          headerBgColor: '#333333',
          headerTextColor: '#FFFFFF',
          headerFontSize: 9,
          rowBgColor: '#FFFFFF',
          rowHeight: 6,
          tableKind: 'items',
        ),
      );

  @override
  Future<TemplateSaveResult> saveTemplateLayout({
    required int templateId,
    required TemplateDocument document,
    String? name,
    String? activateForDocumentType,
    int? activateBranchId,
    String? activateLocale,
  }) async {
    saved = document;
    return const TemplateSaveResult(elementCount: 1, visibleColumnCount: 1);
  }

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => [_template(width)];

  @override
  Future<List<TemplateBinding>> getAllBindings() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _open(WidgetTester tester, _Repo repo) async {
  tester.view.physicalSize = const Size(1500, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [invoiceTemplatesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: TemplateEditorPicposScreen(templateId: 1),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(TemplateEditorPicposScreen)),
  );
}

Future<void> _teardown(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

final _button = find.text('لون القالب');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final tagged = [
    _el(1, ink: '@accent', fill: '@accentSoft'),
    _el(2, ink: '#111827'),
  ];

  testWidgets('a template without theme roles has no colour button', (
    tester,
  ) async {
    await _open(tester, _Repo([_el(1), _el(2)], 210));
    expect(_button, findsNothing);
    await _teardown(tester);
  });

  testWidgets('a swatch recolours the document and previews it live', (
    tester,
  ) async {
    final c = await _open(tester, _Repo(tagged, 210));
    expect(c.read(templateEditorProvider)!.document.theme, isNull);

    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-swatch-#1E3A5F')));
    await tester.pumpAndSettle();

    final state = c.read(templateEditorProvider)!;
    expect(state.document.theme!.accent, '#1E3A5F');
    expect(state.isDirty, isTrue);
    // The edit canvas is wireframe, so the preview mode shows the colour.
    expect(state.previewMode, isTrue);
    await tester.tap(find.byKey(const Key('theme-close')));
    await tester.pumpAndSettle();
    await _teardown(tester);
  });

  testWidgets('swatches then a custom hex are one undo step', (tester) async {
    final c = await _open(tester, _Repo(tagged, 210));
    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-swatch-#1E3A5F')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-swatch-#9F1239')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('theme-hex-field')), '#C2410C');
    await tester.tap(find.byKey(const Key('theme-hex-apply')));
    await tester.pumpAndSettle();
    expect(c.read(templateEditorProvider)!.document.theme!.accent, '#C2410C');
    await tester.tap(find.byKey(const Key('theme-close')));
    await tester.pumpAndSettle();

    c.read(templateEditorProvider.notifier).undo();
    await tester.pumpAndSettle();

    final undone = c.read(templateEditorProvider)!;
    expect(undone.document.theme, isNull);
    expect(undone.isDirty, isFalse);
    c.read(templateEditorProvider.notifier).redo();
    expect(c.read(templateEditorProvider)!.document.theme!.accent, '#C2410C');
    await _teardown(tester);
  });

  testWidgets('an invalid hex changes nothing', (tester) async {
    final c = await _open(tester, _Repo(tagged, 210));
    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('theme-hex-field')), 'zzz');
    await tester.tap(find.byKey(const Key('theme-hex-apply')));
    await tester.pumpAndSettle();

    expect(c.read(templateEditorProvider)!.document.theme, isNull);
    expect(find.textContaining('لون غير صالح'), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-close')));
    await tester.pumpAndSettle();
    await _teardown(tester);
  });

  testWidgets('the theme is part of what is saved', (tester) async {
    final repo = _Repo(tagged, 210);
    final c = await _open(tester, repo);
    await tester.tap(_button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-swatch-#15803D')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-close')));
    await tester.pumpAndSettle();

    await c.read(templateEditorProvider.notifier).save();

    expect(repo.saved!.theme!.accent, '#15803D');
    expect(c.read(templateEditorProvider)!.isDirty, isFalse);
    await _teardown(tester);
  });

  testWidgets('thermal paper shows the note and a one-tap grayscale', (
    tester,
  ) async {
    final c = await _open(tester, _Repo(tagged, 80));
    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-thermal-note')), findsOneWidget);

    await tester.tap(find.byKey(const Key('theme-grayscale')));
    await tester.pumpAndSettle();

    final theme = c.read(templateEditorProvider)!.document.theme!;
    expect(theme.grayscale, isTrue);
    expect(theme.resolve('@accent'), '#000000');
    expect(theme.resolve('@accent', fill: true), '#E5E7EB');
    await tester.tap(find.byKey(const Key('theme-close')));
    await tester.pumpAndSettle();
    await _teardown(tester);
  });
}
