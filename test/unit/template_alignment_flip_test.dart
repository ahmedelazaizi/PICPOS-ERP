// عكسُ محاذاة القالب (يمين ⇄ يسار) — التعديلُ الخالصُ + خطوةُ التراجع الواحدة +
// الدورةُ عبر كاتب الحفظ المُصلَح (تُعكس مرّةً واحدة لا عند كلِّ حفظ).
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/template_editor_providers.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/template_alignment_flip.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

const _margins = MarginsMm(top: 10, right: 10, bottom: 10, left: 10);

TemplateElement _el(
  String id,
  String key,
  TextAlignSpec align, {
  ElementKind kind = ElementKind.text,
}) => TemplateElement(
  id: id,
  contentKey: key,
  xMm: 0,
  yMm: 2,
  wMm: 60,
  hMm: 8,
  labelAr: 'تسمية $id',
  fontSize: 12,
  bold: true,
  colorHex: '#112233',
  condition: 'tax > 0',
  align: align,
  kind: kind,
);

TemplateDocument _doc({PaperSpec? paper}) => TemplateDocument(
  paper:
      paper ?? const PaperSpec(widthMm: 210, heightMm: 297, margins: _margins),
  theme: const TemplateTheme(accent: '#2563EB', accentSoft: '#DBEAFE'),
  bands: [
    TemplateBand(
      id: BandId.header,
      heightMm: 30,
      repeatEachPage: true,
      elements: [
        _el('h-start', 'company_name', TextAlignSpec.start),
        _el('h-center', 'company_address', TextAlignSpec.center),
        _el('h-end', 'company_phone', TextAlignSpec.end),
      ],
    ),
    const TemplateBand(id: BandId.details, heightMm: 80, growsWithData: true),
    TemplateBand(
      id: BandId.totals,
      heightMm: 20,
      autoHeight: true,
      visible: false,
      elements: [_el('t-end', 'total', TextAlignSpec.end)],
    ),
  ],
  table: const TableSpec(
    fontSize: 8,
    rowHeightMm: 7,
    bilingualHeaders: true,
    centerHeaders: true,
    outerBorder: true,
    horizontalLines: true,
    lineColorHex: '#123456',
    itemLayout: kItemLayoutStacked,
    columns: [
      TableColumn(key: 'index', labelAr: 'م', align: ColumnAlign.center),
      TableColumn(key: 'name', labelAr: 'الصنف', align: ColumnAlign.start),
      TableColumn(key: 'total', labelAr: 'الإجمالي', align: ColumnAlign.end),
      TableColumn(
        key: 'tax',
        labelAr: 'الضريبة',
        align: ColumnAlign.end,
        visible: false,
      ),
    ],
  ),
);

List<TextAlignSpec> _elementAligns(TemplateDocument d) => [
  for (final b in d.bands)
    for (final e in b.elements) e.align,
];

List<ColumnAlign> _columnAligns(TemplateDocument d) => [
  for (final c in d.table!.columns) c.align,
];

void main() {
  group('flipDocumentAlignment — تعديلٌ خالص', () {
    test('يبدّل start⇄end للعناصر ويترك center', () {
      final flipped = flipDocumentAlignment(_doc());
      expect(_elementAligns(flipped), [
        TextAlignSpec.end,
        TextAlignSpec.center,
        TextAlignSpec.start,
        TextAlignSpec.start,
      ]);
    });

    test(
      'أعمدةُ الجدول (رأساً وبياناتٍ) تُعكس والوسطُ يبقى، والمخفيُّ أيضاً',
      () {
        final flipped = flipDocumentAlignment(_doc());
        expect(_columnAligns(flipped), [
          ColumnAlign.center,
          ColumnAlign.end,
          ColumnAlign.start,
          ColumnAlign.start,
        ]);
      },
    );

    test('مرّتان = الهويّة', () {
      final original = _doc();
      final twice = flipDocumentAlignment(flipDocumentAlignment(original));
      expect(_elementAligns(twice), _elementAligns(original));
      expect(_columnAligns(twice), _columnAligns(original));
      // وليست الهويّةُ لأنّ الدالّةَ لا تفعل شيئاً:
      expect(
        _elementAligns(flipDocumentAlignment(original)),
        isNot(_elementAligns(original)),
      );
    });

    test('مستندٌ كلُّه وسطٌ لا يتغيّر', () {
      const centered = TemplateDocument(
        paper: PaperSpec(widthMm: 80, heightMm: null, margins: _margins),
        bands: [
          TemplateBand(
            id: BandId.header,
            heightMm: 10,
            elements: [
              TemplateElement(
                id: 'c',
                contentKey: 'k',
                xMm: 0,
                yMm: 0,
                wMm: 10,
                hMm: 5,
                align: TextAlignSpec.center,
              ),
            ],
          ),
        ],
      );
      final flipped = flipDocumentAlignment(centered);
      expect(_elementAligns(flipped), [TextAlignSpec.center]);
      expect(flipped.table, isNull);
    });

    test(
      'لا يمسّ الورقَ ولا الثيمَ ولا أعلامَ النطاق والجدول ولا أنماطَ العنصر',
      () {
        final before = _doc();
        final after = flipDocumentAlignment(before);

        expect(after.paper.widthMm, before.paper.widthMm);
        expect(after.paper.heightMm, before.paper.heightMm);
        expect(after.paper.margins, before.paper.margins);
        expect(after.theme, same(before.theme));

        for (var i = 0; i < before.bands.length; i++) {
          final b = before.bands[i];
          final a = after.bands[i];
          expect(a.id, b.id);
          expect(a.heightMm, b.heightMm);
          expect(a.repeatEachPage, b.repeatEachPage);
          expect(a.growsWithData, b.growsWithData);
          expect(a.autoHeight, b.autoHeight);
          expect(a.visible, b.visible);
          for (var j = 0; j < b.elements.length; j++) {
            final x = b.elements[j];
            final y = a.elements[j];
            expect(
              [y.id, y.contentKey, y.xMm, y.yMm, y.wMm, y.hMm],
              [x.id, x.contentKey, x.xMm, x.yMm, x.wMm, x.hMm],
            );
            expect(
              [y.labelAr, y.fontSize, y.bold, y.colorHex, y.condition, y.kind],
              [x.labelAr, x.fontSize, x.bold, x.colorHex, x.condition, x.kind],
            );
            expect(y.boxStyle, same(x.boxStyle));
          }
        }

        final t0 = before.table!;
        final t1 = after.table!;
        expect(t1.fontSize, t0.fontSize);
        expect(t1.rowHeightMm, t0.rowHeightMm);
        expect(t1.bilingualHeaders, isTrue);
        expect(t1.centerHeaders, isTrue);
        expect(t1.outerBorder, isTrue);
        expect(t1.horizontalLines, isTrue);
        expect(t1.lineColorHex, '#123456');
        expect(t1.itemLayout, kItemLayoutStacked);
        for (var i = 0; i < t0.columns.length; i++) {
          final c0 = t0.columns[i];
          final c1 = t1.columns[i];
          expect(
            [c1.key, c1.labelAr, c1.flex, c1.decimals, c1.visible, c1.wrap],
            [c0.key, c0.labelAr, c0.flex, c0.decimals, c0.visible, c0.wrap],
          );
        }
      },
    );
  });

  group('المحرّر — خطوةُ تراجعٍ واحدة ومستندٌ غيرُ محفوظ', () {
    late ProviderContainer container;

    setUp(() async {
      final doc = _doc();
      container = ProviderContainer(
        overrides: [
          editorInitialStateProvider.overrideWith(
            (ref) async => EditorState(
              templateId: 7,
              name: 'قالب',
              document: doc,
              saved: doc,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(editorInitialStateProvider.future);
      container.read(templateEditorProvider);
    });

    test(
      'flipAlignment يعكس ويُعلِّم المستندَ غيرَ محفوظ، وتراجعٌ واحدٌ يعيده',
      () {
        final notifier = container.read(templateEditorProvider.notifier);
        final original = _elementAligns(
          container.read(templateEditorProvider)!.document,
        );
        expect(container.read(templateEditorProvider)!.isDirty, isFalse);

        notifier.flipAlignment();
        final s = container.read(templateEditorProvider)!;
        expect(_elementAligns(s.document), isNot(original));
        expect(s.isDirty, isTrue);

        notifier.undo();
        final undone = container.read(templateEditorProvider)!;
        expect(_elementAligns(undone.document), original);
        expect(
          undone.isDirty,
          isFalse,
          reason: 'خطوةُ تراجعٍ واحدةٌ تكفي — لا عنصراً عنصراً',
        );

        notifier.undo(); // لا شيء آخر في السجلّ
        expect(
          _elementAligns(container.read(templateEditorProvider)!.document),
          original,
        );
      },
    );

    test('redo يعيد العكسَ، وعكسان متتاليان = خطوتان تُرجعان الأصل', () {
      final notifier = container.read(templateEditorProvider.notifier);
      final original = _elementAligns(
        container.read(templateEditorProvider)!.document,
      );
      notifier.flipAlignment();
      final flipped = _elementAligns(
        container.read(templateEditorProvider)!.document,
      );
      notifier.undo();
      notifier.redo();
      expect(
        _elementAligns(container.read(templateEditorProvider)!.document),
        flipped,
      );

      notifier.flipAlignment();
      expect(
        _elementAligns(container.read(templateEditorProvider)!.document),
        original,
      );
      // رجوعُ المستند إلى ما حُفظ بالمحتوى ⇒ ليس «غير محفوظ».
      expect(container.read(templateEditorProvider)!.isDirty, isFalse);
    });
  });

  group('الدورة عبر كاتب الحفظ — تُعكس مرّةً واحدة بالضبط', () {
    late AppDatabase db;
    late int id;

    setUp(() async {
      db = AppDatabase.forTesting();
      id = await db.createTemplate(
        name: 'قالب اختبار',
        type: 'a4',
        templateCategory: 'invoice',
      );
    });
    tearDown(() => db.close());

    Future<TemplateDocument> readBack() async {
      final data = await db.getTemplateWithData(id);
      return TemplateRenderPipeline.buildDocument(
        template: data!.template,
        orderedElements: TemplatedInvoiceService.orderElementsForPrint(
          data.elements,
        ),
        tableSettings: data.tableSettings,
      );
    }

    test(
      'حفظُ مستندٍ ثم قراءتُه يحفظ المحاذاة، وبعد العكس تنعكس مرّةً',
      () async {
        final original = _doc();
        await saveTemplateLayout(db, templateId: id, document: original);
        final first = await readBack();
        expect(
          _elementAligns(first),
          _elementAligns(original),
          reason: 'الكاتبُ المُصلَح لا يقلب عند الحفظ',
        );
        expect(_columnAligns(first), _columnAligns(original));

        await saveTemplateLayout(
          db,
          templateId: id,
          document: flipDocumentAlignment(first),
        );
        final flipped = await readBack();
        expect(
          _elementAligns(flipped),
          _elementAligns(flipDocumentAlignment(original)),
        );
        expect(
          _columnAligns(flipped),
          _columnAligns(flipDocumentAlignment(original)),
        );
        expect(_elementAligns(flipped), isNot(_elementAligns(original)));

        // إعادةُ الحفظ دون عكس لا تقلب ثانيةً (العطبُ القديم).
        await saveTemplateLayout(db, templateId: id, document: flipped);
        await saveTemplateLayout(
          db,
          templateId: id,
          document: await readBack(),
        );
        final stable = await readBack();
        expect(_elementAligns(stable), _elementAligns(flipped));
        expect(_columnAligns(stable), _columnAligns(flipped));
      },
    );

    test(
      'ثلاثُ دوراتِ حفظٍ/قراءة: الحراريُّ ٨٠مم يبقى ٨٠ (الصالحُ ٧٢) والعكسُ مرّة',
      () async {
        await db.updateTemplate(
          id,
          const InvoiceTemplatesCompanion(paperWidth: Value(80)),
        );
        // ما يقرؤه المحرّر لقالبٍ حراريٍّ ٨٠مم: العرضُ الصالحُ للطباعة ٧٢.
        const thermal = PaperSpec(
          widthMm: 72,
          heightMm: null,
          margins: _margins,
        );
        final base = _doc(paper: thermal);
        var doc = flipDocumentAlignment(base);
        for (var i = 0; i < 3; i++) {
          await saveTemplateLayout(db, templateId: id, document: doc);
          doc = await readBack();
          expect(doc.paper.widthMm, 72, reason: 'الدورة ${i + 1}');
          expect(
            (await db.getTemplateById(id))!.paperWidth,
            80,
            reason: 'العمودُ المخزَّن نقص عند الحفظ — العطبُ القديم',
          );
        }
        expect(
          _elementAligns(doc),
          _elementAligns(flipDocumentAlignment(base)),
        );
      },
    );
  });
}
