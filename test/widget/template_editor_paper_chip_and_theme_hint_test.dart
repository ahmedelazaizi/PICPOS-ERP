// Two editor toolbar details.
//
// 1. Paper chips: the library says «80 · 80mm» for a template stored at 80, but
//    the editor document carries the PRINTABLE width (72 = 80 minus the 8 mm
//    hardware margin, `TemplateRenderPipeline.buildPaper`), so no chip lit up.
//    The chip must map the printable width back to the paper size.
// 2. Picking a colour silently switches the editor to the data preview (the
//    wireframe canvas has no colours): the first time per session a toast says
//    so.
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
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_paper_match.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_panel_parts.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate _template(double width, double? height) => InvoiceTemplate(
  id: 1,
  name: 'قالب',
  type: width > 100 ? 'a4' : 'thermal',
  templateCategory: 'invoice',
  isDefault: false,
  paperSize: 'x',
  paperWidth: width,
  paperHeight: height,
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
      wMm: 40,
      hMm: 8,
    );

class _Repo implements IInvoiceTemplatesRepository {
  _Repo(this.width, {this.height, this.themed = false});

  final double width;
  final double? height;
  final bool themed;

  @override
  Future<bool> migrateTemplateLayout(int id) async => false;

  @override
  Future<InvoiceTemplateWithData?> getTemplateWithData(int id) async =>
      InvoiceTemplateWithData(
        template: _template(width, height),
        elements: [
          themed ? _el(1, ink: '@accent', fill: '@accentSoft') : _el(1),
        ],
        tableSettings: null,
      );

  @override
  Future<TemplateSaveResult> saveTemplateLayout({
    required int templateId,
    required TemplateDocument document,
    String? name,
    String? activateForDocumentType,
    int? activateBranchId,
    String? activateLocale,
  }) async => const TemplateSaveResult(elementCount: 1, visibleColumnCount: 0);

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => [
    _template(width, height),
  ];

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

const _chips = ['A4', 'A5', '80mm', '58mm'];

/// The paper chips that are lit.
List<String> _lit(WidgetTester tester) => [
  for (final label in _chips)
    if (tester
        .widget<EditorChip>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(EditorChip),
          ),
        )
        .on)
      label,
];

const _hint = 'انتقل إلى المعاينة بالبيانات لعرض اللون';

Future<void> _pick(WidgetTester tester, String hex) async {
  await tester.tap(find.byKey(Key('theme-swatch-$hex')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('paper chips', () {
    testWidgets('80mm template: the document is 72 wide and the 80mm chip lights', (
      tester,
    ) async {
      final c = await _open(tester, _Repo(80));
      expect(c.read(templateEditorProvider)!.document.paper.widthMm, 72);
      expect(_lit(tester), ['80mm']);
      await _teardown(tester);
    });

    testWidgets('58mm template lights only the 58mm chip', (tester) async {
      final c = await _open(tester, _Repo(58));
      expect(c.read(templateEditorProvider)!.document.paper.widthMm, 50);
      expect(_lit(tester), ['58mm']);
      await _teardown(tester);
    });

    testWidgets('A4 and A5 are unchanged', (tester) async {
      await _open(tester, _Repo(210, height: 297));
      expect(_lit(tester), ['A4']);
      await _teardown(tester);

      await _open(tester, _Repo(148, height: 210));
      expect(_lit(tester), ['A5']);
      await _teardown(tester);
    });

    testWidgets('an unknown width lights no chip', (tester) async {
      // 70 stored -> 62 printable: neither a paper size nor a printable one.
      await _open(tester, _Repo(70));
      expect(_lit(tester), isEmpty);
      await _teardown(tester);
    });

    testWidgets('clicking a chip lights it (the document then holds its width)', (
      tester,
    ) async {
      final c = await _open(tester, _Repo(210, height: 297));
      await tester.tap(find.text('80mm'));
      await tester.pumpAndSettle();
      expect(c.read(templateEditorProvider)!.document.paper.widthMm, 80);
      expect(_lit(tester), ['80mm']);
      await tester.tap(find.text('58mm'));
      await tester.pumpAndSettle();
      expect(_lit(tester), ['58mm']);
      await _teardown(tester);
    });

    test('the mapping agrees with the real paper builder', () {
      for (final stored in [58.0, 80.0, 210.0, 148.0]) {
        final doc = TemplateRenderPipeline.buildPaper(
          _template(stored, stored > 100 ? 297 : null),
        ).widthMm;
        final lit = [
          for (final chip in [210.0, 148.0, 80.0, 58.0])
            if (paperChipOn(documentWidthMm: doc, chipWidthMm: chip)) chip,
        ];
        expect(lit, [stored], reason: 'stored $stored -> document $doc');
      }
      expect(
        paperChipOn(
          documentWidthMm: TemplateRenderPipeline.buildPaper(
            _template(70, null),
          ).widthMm,
          chipWidthMm: 80,
        ),
        isFalse,
      );
    });
  });

  group('colour picking announces the switch to the preview', () {
    final button = find.text('لون القالب');

    testWidgets('the first pick of the session shows the hint, once', (
      tester,
    ) async {
      final c = await _open(tester, _Repo(210, height: 297, themed: true));
      expect(find.text(_hint), findsNothing);

      await tester.tap(button);
      await tester.pumpAndSettle();
      await _pick(tester, '#1E3A5F');

      // Behaviour is unchanged: the colour applied and the editor previews.
      final state = c.read(templateEditorProvider)!;
      expect(state.document.theme!.accent, '#1E3A5F');
      expect(state.previewMode, isTrue);
      expect(find.text(_hint), findsOneWidget);

      // A second pick (even while the first toast is still up) adds nothing.
      await _pick(tester, '#9F1239');
      expect(find.text(_hint), findsOneWidget);

      // After the toast is gone, a third pick still shows nothing.
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text(_hint), findsNothing);
      await _pick(tester, '#15803D');
      expect(find.text(_hint), findsNothing);
      expect(
        c.read(templateEditorProvider)!.document.theme!.accent,
        '#15803D',
      );

      await tester.tap(find.byKey(const Key('theme-close')));
      await tester.pumpAndSettle();
      await _teardown(tester);
    });

    testWidgets('no hint when the editor is already previewing', (
      tester,
    ) async {
      final c = await _open(tester, _Repo(210, height: 297, themed: true));
      c.read(templateEditorProvider.notifier).togglePreview();
      await tester.pumpAndSettle();
      expect(c.read(templateEditorProvider)!.previewMode, isTrue);

      await tester.tap(button);
      await tester.pumpAndSettle();
      await _pick(tester, '#1E3A5F');

      expect(find.text(_hint), findsNothing);
      expect(c.read(templateEditorProvider)!.previewMode, isTrue);
      await tester.tap(find.byKey(const Key('theme-close')));
      await tester.pumpAndSettle();
      await _teardown(tester);
    });

    testWidgets('a new session shows the hint again', (tester) async {
      await _open(tester, _Repo(210, height: 297, themed: true));
      await tester.tap(button);
      await tester.pumpAndSettle();
      await _pick(tester, '#1E3A5F');
      expect(find.text(_hint), findsOneWidget);
      await tester.tap(find.byKey(const Key('theme-close')));
      await tester.pumpAndSettle();
      await _teardown(tester);

      await _open(tester, _Repo(210, height: 297, themed: true));
      await tester.tap(button);
      await tester.pumpAndSettle();
      await _pick(tester, '#1E3A5F');
      expect(find.text(_hint), findsOneWidget);
      await tester.tap(find.byKey(const Key('theme-close')));
      await tester.pumpAndSettle();
      await _teardown(tester);
    });
  });
}
