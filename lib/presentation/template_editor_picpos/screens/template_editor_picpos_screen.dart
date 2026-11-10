import 'package:picpos_erp/core/i18n/tr.dart';
// محرّرُ النماذج — تصميمُ `PicPos Template Editor.dc.html`.
//
// ── ما يحلّه ──────────────────────────────────────────────────────────────
// السطحُ القائمُ يحفظ `xPosition`/`yPosition` والراسمُ **يتجاهلهما**، فيضبط
// المستخدمُ موضعاً ويطبع فيجده في مكانٍ آخر. وهنا يحمل المحرّرُ
// [TemplateDocument] نفسَه الذي يذهب إلى الورق، فما يُحرَّك يُطبع.
//
// ── و«معاينةٌ بالبيانات» ليست راسماً ثانياً ──────────────────────────────
// عقدُ الأزرار: «إن رُسمت براسمٍ ثانٍ عاد عطبُ ‹المعاينة ≠ الورق›. نفسُ
// `PositionedPage`». فوضعُ المعاينة هنا يستدعي `LayoutEngine.paginate` ثمّ
// `planPage` — عينَ ما يستهلكه راسمُ الـPDF — ويعرضه بـ[SheetPreviewView]
// المشتركة مع شاشة الطباعة التجريبيّة.
//
// ⚠️ **ولا استيرادَ لـ`data/database`** — حارسُ `presentation_db_import_guard`.

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/template_editor_providers.dart';
import '../../../data/providers/repository_providers.dart';
import '../../../domain/printing/template_document.dart';
import '../../../domain/printing/template_theme_resolver.dart';
import '../../../services/printing/template_resolver.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../print_test_picpos/widgets/sheet_preview_view.dart';
import '../label/label_editor_view.dart';
import '../widgets/editor_canvas.dart';
import '../widgets/editor_file_menu.dart';
import '../widgets/editor_outline_panel.dart';
import '../widgets/editor_panel_parts.dart';
import '../widgets/editor_properties_panel.dart';
import '../widgets/editor_theme_dialog.dart';

const double _outlineWidth = 300;
const double _propertiesWidth = 376;

/// تحتَه تُطوى اللوحتان وتبقى الورقةُ — الكانفاسُ لا يقلّ عن ٦٠٠ مقروءاً.
const double _threePaneMinWidth = 1360;

/// مقاساتُ الورق في شريط الأدوات — نفسُ التصميم.
const _papers = <({String label, double w, double? h})>[
  (label: 'A4', w: 210, h: 297),
  (label: 'A5', w: 148, h: 210),
  (label: '80mm', w: 80, h: null),
  (label: '58mm', w: 58, h: null),
];

class TemplateEditorPicposScreen extends ConsumerStatefulWidget {
  const TemplateEditorPicposScreen({
    super.key,
    required this.templateId,
    this.labelMode = false,
  });

  final int templateId;

  /// «قماشُ الملصق» لقالبٍ من فئة `barcode` — بدل محرّر النطاقات.
  ///
  /// ⚠️ **يُقرَّر قبل أيِّ قراءة**: محرّرُ النطاقات يهاجر القالبَ عند فتحه
  /// (‏`migrateTemplateLayout`) فيكتب `x_mm` ويرفع `layout_version` — وراسمُ
  /// الملصقات لا يقرأ أيّاً منهما. فالملصقُ لا يمرّ بذلك المسار إطلاقاً.
  final bool labelMode;

  @override
  ConsumerState<TemplateEditorPicposScreen> createState() =>
      _TemplateEditorPicposScreenState();
}

class _TemplateEditorPicposScreenState
    extends ConsumerState<TemplateEditorPicposScreen> {
  bool _announcedMigration = false;

  @override
  void initState() {
    super.initState();
    if (widget.labelMode) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(editorTemplateIdProvider.notifier).set(widget.templateId);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.labelMode) return LabelEditorView(templateId: widget.templateId);

    // يُبقي المزوِّدَ الأساسَ حيّاً كي تُبذَر الحالةُ عند وصوله.
    final initial = ref.watch(editorInitialStateProvider);
    final state = ref.watch(templateEditorProvider);
    final editor = ref.read(templateEditorProvider.notifier);

    if (initial.isLoading && state == null) {
      return PicPosScreenScaffold(
        title: tr('محرّر النماذج'),
        icon: PhosphorIconsBold.layout,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (state == null) {
      return PicPosScreenScaffold(
        title: tr('محرّر النماذج'),
        icon: PhosphorIconsBold.layout,
        body: PicPosEmptyState(
          icon: PhosphorIconsBold.warning,
          title: tr('تعذّر فتحُ القالب'),
          hint: initial.hasError
              ? '${initial.error}'
              : tr('القالبُ غيرُ موجود'),
        ),
      );
    }

    // الهجرةُ تُخبَر مرّةً: القالبُ اكتسب إحداثيّاتٍ ولم يتغيّر مطبوعُه.
    if (state.migratedOnOpen && !_announcedMigration) {
      _announcedMigration = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppToast.show(
          context,
          tr(
            'هوجر القالبُ إلى النطاقات — صار قابلاً للتحريك، ومطبوعُه كما كان',
          ),
          type: ToastType.info,
        );
      });
    }

    return PopScope(
      canPop: !state.isDirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && state.isDirty && mounted) {
          final navigator = Navigator.of(context);
          final leave = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(tr('تعديلات غير محفوظة')),
              content: Text(tr('هل تريد مغادرة المحرر دون حفظ التغييرات؟')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(tr('متابعة التحرير')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(tr('مغادرة دون حفظ')),
                ),
              ],
            ),
          );
          if (leave == true && navigator.mounted) navigator.pop();
        }
      },
      child: PicPosScreenScaffold(
        title: state.name,
        subtitle: _metaOf(state),
        icon: PhosphorIconsBold.layout,
        headerActions: [
          if (state.isDirty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: _Badge(
                label: tr('تعديلات غير محفوظة'),
                tone: AppColors.warning,
              ),
            ),
          Tooltip(
            message: tr('حفظ (Ctrl+S)'),
            child: OutlinedButton.icon(
              onPressed: _saveCurrent,
              icon: const Icon(PhosphorIconsBold.floppyDisk, size: 16),
              label: Text(tr('حفظ')),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => _saveAndActivate(editor, state),
            icon: const Icon(PhosphorIconsBold.checkCircle, size: 16),
            label: Text(tr('حفظ وتفعيل كافتراضي')),
          ),
        ],
        subHeader: _Toolbar(
          state: state,
          editor: editor,
          onSave: _saveCurrent,
        ),
        body: Focus(
          autofocus: true,
          onKeyEvent: (node, event) => _onEditorKey(event, editor, state),
          child: LayoutBuilder(
            builder: (context, box) {
              final canvas = state.previewMode
                  ? const _PreviewPane()
                  : _CanvasPane(state: state, editor: editor);

              if (box.maxWidth < _threePaneMinWidth) {
                return Column(
                  children: [
                    PicPosContentCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (sheetContext) => SizedBox(
                                  height:
                                      MediaQuery.sizeOf(sheetContext).height *
                                      .78,
                                  child: EditorOutlinePanel(
                                    document: state.document,
                                    selectedBand: state.selection.bandId,
                                    selectedElement: state.selection.elementId,
                                    onSelectBand: (b) =>
                                        editor.select(EditorSelection.band(b)),
                                    onSelectElement: (b, id) => editor.select(
                                      EditorSelection.element(b, id),
                                    ),
                                    onToggleVisible: (b, id, v) =>
                                        editor.edit(b, id, visible: v),
                                    onAddField: (key, label, kind) =>
                                        editor.addField(
                                          key,
                                          labelAr: label,
                                          kind: kind,
                                        ),
                                    onSelectTable: () => editor.select(
                                      const EditorSelection.table(),
                                    ),
                                    tableSelected:
                                        state.selection.kind ==
                                        EditorSelectionKind.table,
                                  ),
                                ),
                              ),
                              icon: const Icon(PhosphorIconsBold.listBullets),
                              label: Text(tr('البنية والحقول')),
                            ),
                          ),
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (sheetContext) => SizedBox(
                                  height:
                                      MediaQuery.sizeOf(sheetContext).height *
                                      .78,
                                  child: _smallProperties(state, editor),
                                ),
                              ),
                              icon: const Icon(
                                PhosphorIconsBold.slidersHorizontal,
                              ),
                              label: Text(tr('الخصائص')),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: PicPosContentCard(child: canvas)),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: _outlineWidth,
                    child: PicPosContentCard(
                      child: EditorOutlinePanel(
                        document: state.document,
                        selectedBand: state.selection.bandId,
                        selectedElement: state.selection.elementId,
                        onSelectBand: (b) =>
                            editor.select(EditorSelection.band(b)),
                        onSelectElement: (b, id) =>
                            editor.select(EditorSelection.element(b, id)),
                        onToggleVisible: (b, id, v) =>
                            editor.edit(b, id, visible: v),
                        onAddField: (key, label, kind) =>
                            editor.addField(key, labelAr: label, kind: kind),
                        onSelectTable: () =>
                            editor.select(const EditorSelection.table()),
                        tableSelected:
                            state.selection.kind == EditorSelectionKind.table,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: PicPosContentCard(child: canvas)),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: _propertiesWidth,
                    child: PicPosContentCard(
                      child: EditorPropertiesPanel(
                        onEditBox: (style) => editor.box(
                          state.selection.bandId!,
                          state.selection.elementId!,
                          style,
                        ),
                        onEditTableStyle: editor.tableStyle,
                        document: state.document,
                        element: state.selectedElement,
                        band: state.selectedBand,
                        showTable:
                            state.selection.kind == EditorSelectionKind.table,
                        onEditElement:
                            ({
                              String? labelAr,
                              String? labelEn,
                              double? fontSize,
                              bool? bold,
                              bool? visible,
                              TextAlignSpec? align,
                              String? colorHex,
                              String? condition,
                            }) => editor.edit(
                              state.selection.bandId!,
                              state.selection.elementId!,
                              labelAr: labelAr,
                              labelEn: labelEn,
                              fontSize: fontSize,
                              bold: bold,
                              visible: visible,
                              align: align,
                              colorHex: colorHex,
                              condition: condition,
                            ),
                        onMoveElement: (x, y) => editor.move(
                          state.selection.bandId!,
                          state.selection.elementId!,
                          x,
                          y,
                        ),
                        onResizeElement: (w, h) => editor.resize(
                          state.selection.bandId!,
                          state.selection.elementId!,
                          state.selectedElement!.xMm,
                          state.selectedElement!.yMm,
                          w,
                          h,
                        ),
                        onRemoveElement: () => editor.remove(
                          state.selection.bandId!,
                          state.selection.elementId!,
                        ),
                        onEditBand:
                            ({
                              double? heightMm,
                              bool? repeatEachPage,
                              bool? autoHeight,
                              bool? visible,
                            }) => editor.band(
                              state.selection.bandId!,
                              heightMm: heightMm,
                              repeatEachPage: repeatEachPage,
                              autoHeight: autoHeight,
                              visible: visible,
                            ),
                        onToggleColumn: editor.columnToggle,
                        onMoveColumn: editor.columnMove,
                        onEditColumn:
                            (
                              key, {
                              String? labelAr,
                              String? labelEn,
                              double? flex,
                              int? decimals,
                            }) => editor.columnEdit(
                              key,
                              labelAr: labelAr,
                              labelEn: labelEn,
                              flex: flex,
                              decimals: decimals,
                            ),
                        onEditTable:
                            ({
                              double? fontSize,
                              double? headerFontSize,
                              bool? bilingualHeaders,
                              bool? repeatHeader,
                              bool? keepRowTogether,
                              double? rowHeightMm,
                              bool? outerBorder,
                              bool? horizontalLines,
                              bool? verticalLines,
                              double? lineWidth,
                              String? lineColorHex,
                              String? headerBackgroundHex,
                              double? cellPaddingMm,
                            }) => editor.table(
                              fontSize: fontSize,
                              headerFontSize: headerFontSize,
                              bilingualHeaders: bilingualHeaders,
                              repeatHeader: repeatHeader,
                              keepRowTogether: keepRowTogether,
                              rowHeightMm: rowHeightMm,
                              outerBorder: outerBorder,
                              horizontalLines: horizontalLines,
                              verticalLines: verticalLines,
                              lineWidth: lineWidth,
                              lineColorHex: lineColorHex,
                              headerBackgroundHex: headerBackgroundHex,
                              cellPaddingMm: cellPaddingMm,
                            ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// «حفظ» بلا تفعيل — يشاركه زرُّ الرأس وCtrl+S وقائمةُ «ملف».
  Future<void> _saveCurrent() =>
      _save(ref.read(templateEditorProvider.notifier), activate: false);

  KeyEventResult _onEditorKey(
    KeyEvent event,
    TemplateEditorNotifier editor,
    EditorState state,
  ) {
    // Ctrl+S يعمل حتى والمؤشّرُ في حقلِ نصّ (الفحصُ التالي يتجاهل الحقول).
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyS &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      _saveCurrent();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      if (key == LogicalKeyboardKey.keyZ) {
        editor.undo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        editor.redo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC) {
        editor.copySelected();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        editor.pasteCopied();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD) {
        editor.duplicateSelected();
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.delete) {
      editor.deleteSelected();
      return KeyEventResult.handled;
    }
    final physicalX = key == LogicalKeyboardKey.arrowLeft
        ? -1.0
        : key == LogicalKeyboardKey.arrowRight
        ? 1.0
        : 0.0;
    final y = key == LogicalKeyboardKey.arrowUp
        ? -1.0
        : key == LogicalKeyboardKey.arrowDown
        ? 1.0
        : 0.0;
    if (physicalX == 0 && y == 0) return KeyEventResult.ignored;
    final pixels = keyboard.isShiftPressed ? 10.0 : 1.0;
    final logicalX = Directionality.of(context) == TextDirection.rtl
        ? -physicalX
        : physicalX;
    final mmPerPixel = 1 / (editorPixelsPerMm * state.zoom);
    final moved = editor.nudgeSelected(
      logicalX * pixels * mmPerPixel,
      y * pixels * mmPerPixel,
    );
    return moved ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  Widget _smallProperties(
    EditorState state,
    TemplateEditorNotifier editor,
  ) => EditorPropertiesPanel(
    onEditBox: (style) =>
        editor.box(state.selection.bandId!, state.selection.elementId!, style),
    onEditTableStyle: editor.tableStyle,
    document: state.document,
    element: state.selectedElement,
    band: state.selectedBand,
    showTable: state.selection.kind == EditorSelectionKind.table,
    onEditElement:
        ({
          labelAr,
          labelEn,
          fontSize,
          bold,
          visible,
          align,
          colorHex,
          condition,
        }) => editor.edit(
          state.selection.bandId!,
          state.selection.elementId!,
          labelAr: labelAr,
          labelEn: labelEn,
          fontSize: fontSize,
          bold: bold,
          visible: visible,
          align: align,
          colorHex: colorHex,
          condition: condition,
        ),
    onMoveElement: (x, y) =>
        editor.move(state.selection.bandId!, state.selection.elementId!, x, y),
    onResizeElement: (w, h) => editor.resize(
      state.selection.bandId!,
      state.selection.elementId!,
      state.selectedElement!.xMm,
      state.selectedElement!.yMm,
      w,
      h,
    ),
    onRemoveElement: () =>
        editor.remove(state.selection.bandId!, state.selection.elementId!),
    onEditBand: ({heightMm, repeatEachPage, autoHeight, visible}) =>
        editor.band(
          state.selection.bandId!,
          heightMm: heightMm,
          repeatEachPage: repeatEachPage,
          autoHeight: autoHeight,
          visible: visible,
        ),
    onToggleColumn: editor.columnToggle,
    onMoveColumn: editor.columnMove,
    onEditColumn: (key, {labelAr, labelEn, flex, decimals}) =>
        editor.columnEdit(
          key,
          labelAr: labelAr,
          labelEn: labelEn,
          flex: flex,
          decimals: decimals,
        ),
    onEditTable:
        ({
          fontSize,
          headerFontSize,
          bilingualHeaders,
          repeatHeader,
          keepRowTogether,
          rowHeightMm,
          outerBorder,
          horizontalLines,
          verticalLines,
          lineWidth,
          lineColorHex,
          headerBackgroundHex,
          cellPaddingMm,
        }) => editor.table(
          fontSize: fontSize,
          headerFontSize: headerFontSize,
          bilingualHeaders: bilingualHeaders,
          repeatHeader: repeatHeader,
          keepRowTogether: keepRowTogether,
          rowHeightMm: rowHeightMm,
          outerBorder: outerBorder,
          horizontalLines: horizontalLines,
          verticalLines: verticalLines,
          lineWidth: lineWidth,
          lineColorHex: lineColorHex,
          headerBackgroundHex: headerBackgroundHex,
          cellPaddingMm: cellPaddingMm,
        ),
  );

  String _metaOf(EditorState s) {
    final elements = s.document.bands.fold<int>(
      0,
      (a, b) => a + b.elements.length,
    );
    final cols = s.document.table?.visibleColumns.length ?? 0;
    final paper = s.document.paper;
    return tr('{p0}مم · {elements} عنصراً · {cols} عمود', {
      'p0': paper.widthMm.toStringAsFixed(0),
      'elements': elements,
      'cols': cols,
    });
  }

  Future<void> _save(
    TemplateEditorNotifier editor, {
    required bool activate,
    String? documentType,
  }) async {
    try {
      final r = await editor.save(
        activateForDocumentType: activate ? documentType : null,
      );
      if (!mounted || r == null) return;

      final lines = <String>[
        tr('كُتب {p0} عنصراً و{p1} عموداً', {
          'p0': r.elementCount,
          'p1': r.visibleColumnCount,
        }),
        if (r.activated)
          tr('وأُنشئت الرابطة — الطباعةُ التالية تقرأ هذه النسخة'),
        // ⚠️ الإلغاءُ **يُقال**: صامتاً يجعل المستخدمَ يظنّ قالبين مفعّلَين.
        if (r.cancelledDocumentTypes.isNotEmpty)
          tr('وأُلغيت رابطةُ: {p0}', {
            'p0': r.cancelledDocumentTypes.join(tr('، ')),
          }),
      ];
      AppToast.show(context, lines.join(' · '), type: ToastType.success);
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          tr('تعذّر الحفظ: {e}', {'e': e}),
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _saveAndActivate(
    TemplateEditorNotifier editor,
    EditorState state,
  ) async {
    final bindings = await ref
        .read(invoiceTemplatesRepositoryProvider)
        .getAllBindings();
    if (!mounted) return;
    final type = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SimpleDialog(
          title: Text(tr('تفعيل كافتراضي لأيِّ مستند؟')),
          children: [
            for (final binding in bindings)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 2,
                ),
                child: Text(
                  tr(
                    'القالب النشط الآن: #{p0} · المستند {p4} · فرع {p1} · طابعة {p2} · لغة {p3}',
                    {
                      'p0': binding.templateId,
                      'p1': binding.branchId ?? '*',
                      'p2': binding.printerId ?? '*',
                      'p3': binding.locale ?? '*',
                      'p4': binding.documentType,
                    },
                  ),
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
            for (final t in TemplateResolver.documentTypes)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, t),
                child: Row(
                  children: [
                    Expanded(child: Text(_documentLabel(t))),
                    if (!TemplateResolver.wiredDocumentTypes.contains(t))
                      Text(
                        tr('بانتظار التوصيل'),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.warning,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (type == null) return;
    await _save(editor, activate: true, documentType: type);
  }
}

String _documentLabel(String type) =>
    {
      'sales_invoice': tr('فاتورة مبيعات'),
      'sales_return': tr('مرتجع مبيعات'),
      'purchase_invoice': tr('فاتورة مشتريات'),
      'purchase_return': tr('مرتجع مشتريات'),
      'sales_receipt': tr('إيصال بيع'),
      'quotation': tr('عرض سعر'),
      'kitchen_order': tr('طلب مطبخ'),
      'shift_closing': tr('إقفال وردية'),
      'party_statement': tr('كشف حساب'),
      'report': tr('تقرير'),
    }[type] ??
    type;

// ═══════════════════════════════════════════════════════════════════════════

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.state,
    required this.editor,
    required this.onSave,
  });

  final EditorState state;
  final TemplateEditorNotifier editor;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          EditorFileGroup(dirty: state.isDirty, onSave: onSave),
          const SizedBox(width: 6),
          for (final p in _papers)
            _Chip(
              label: p.label,
              on: state.document.paper.widthMm == p.w,
              onTap: () => editor.paper(widthMm: p.w, heightMm: p.h),
            ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.arrowUUpLeft,
            label: tr('تراجع'),
            on: false,
            onTap: editor.undo,
          ),
          _Chip(
            icon: PhosphorIconsBold.arrowUUpRight,
            label: tr('إعادة'),
            on: false,
            onTap: editor.redo,
          ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.minus,
            on: false,
            onTap: () => editor.setZoom(state.zoom - 0.25),
          ),
          Text(
            tr('{p0}٪', {'p0': (state.zoom * 100).round()}),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
          _Chip(
            icon: PhosphorIconsBold.plus,
            on: false,
            onTap: () => editor.setZoom(state.zoom + 0.25),
          ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.gridNine,
            label: tr('محاذاة للشبكة'),
            on: state.snapToGrid,
            onTap: editor.toggleSnap,
          ),
          if (state.document.isThemable) const EditorThemeButton(),
          _Chip(
            icon: state.previewMode
                ? PhosphorIconsBold.pencilSimple
                : PhosphorIconsBold.eye,
            label: state.previewMode
                ? tr('عودة للتحرير')
                : tr('معاينة بالبيانات'),
            on: state.previewMode,
            onTap: editor.togglePreview,
          ),
        ],
      ),
    );
  }
}

typedef _Chip = EditorChip;
typedef _Badge = EditorBadge;

class _CanvasPane extends ConsumerStatefulWidget {
  const _CanvasPane({required this.state, required this.editor});

  final EditorState state;
  final TemplateEditorNotifier editor;

  @override
  ConsumerState<_CanvasPane> createState() => _CanvasPaneState();
}

class _CanvasPaneState extends ConsumerState<_CanvasPane> {
  static const _hintPreferenceKey = 'template_editor_pointer_hint_dismissed';
  bool _hintDismissed = false;

  @override
  void initState() {
    super.initState();
    _restoreHintPreference();
  }

  Future<void> _restoreHintPreference() async {
    final preferences = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _hintDismissed = preferences.getBool(_hintPreferenceKey) ?? false,
      );
    }
  }

  Future<void> _dismissHint() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_hintPreferenceKey, true);
    if (mounted) setState(() => _hintDismissed = true);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final editor = widget.editor;
    return Column(
      children: [
        if (!_hintDismissed)
          Material(
            color: const Color(0xFFEAF2FF),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr(
                      'اسحب العنصر أو رأس العمود للتعديل. Alt للحركة الحرة وShift للحفاظ على تناسب الحجم.',
                    ),
                    key: const ValueKey('template-editor-pointer-hint'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('dismiss-template-editor-pointer-hint'),
                  tooltip: tr('إخفاء التلميح'),
                  onPressed: _dismissHint,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        Expanded(
          child: DragTarget<String>(
            onAcceptWithDetails: (details) =>
                editor.addField(details.data, labelAr: details.data),
            builder: (context, candidates, rejected) => Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent &&
                    HardwareKeyboard.instance.isControlPressed) {
                  editor.setZoom(
                    state.zoom + (event.scrollDelta.dy < 0 ? 0.1 : -0.1),
                  );
                }
              },
              child: Container(
                color: context.picposIsDark
                    ? const Color(0xFF060C16)
                    : const Color(0xFFE2E8F2),
                child: EditorCanvas(
                  document: state.document,
                  values: ref.watch(editorSampleValuesProvider),
                  rows: ref.watch(editorSampleRowsProvider),
                  zoom: state.zoom,
                  showGrid: state.snapToGrid,
                  selectedBand: state.selection.bandId,
                  selectedElement: state.selection.elementId,
                  onSelectBand: (band) =>
                      editor.select(EditorSelection.band(band)),
                  onSelectElement: (band, id) =>
                      editor.select(EditorSelection.element(band, id)),
                  onSelectTable: () =>
                      editor.select(const EditorSelection.table()),
                  onMove: editor.move,
                  onResize: (band, id, x, y, width, height, {snap = true}) =>
                      editor.resize(band, id, x, y, width, height, snap: snap),
                  onResizeColumn: editor.columnResizeBoundary,
                  onEditTable: editor.table,
                  onColumnToggle: editor.columnToggle,
                  onColumnMove: editor.columnMove,
                  onColumnEdit: editor.columnEdit,
                  onAddColumn: editor.columnAdd,
                  onRemoveColumn: editor.columnRemove,
                  onInteractiveEditStart: editor.beginInteractiveEdit,
                  onInteractiveEditEnd: editor.commitInteractiveEdit,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// وضعُ المعاينة — **بالمحرّك نفسِه**، لا راسمَ ثانٍ.
class _PreviewPane extends ConsumerWidget {
  const _PreviewPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = ref.watch(editorPreviewPagesProvider);

    if (pages.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.warningOctagon,
        title: tr('لم تنتج الورقةُ صفحةً'),
        hint: tr('القالبُ بلا عناصرَ ظاهرة، أو الحسابُ انهار'),
      );
    }

    return Container(
      color: context.picposIsDark
          ? const Color(0xFF060C16)
          : const Color(0xFFE2E8F2),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final p in pages) ...[
                SheetPreviewView(
                  widthMm: p.widthMm,
                  heightMm: p.heightMm,
                  ops: p.ops,
                  caption: tr('صفحة {p0} من {p1}', {
                    'p0': p.number,
                    'p1': p.count,
                  }),
                ),
                const SizedBox(width: 20),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
